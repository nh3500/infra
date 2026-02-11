package userfaultfd

import (
	"context"
	"errors"
	"fmt"
	"sync"
	"syscall"
	"unsafe"

	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/trace"
	"go.uber.org/zap"
	"golang.org/x/sync/errgroup"
	"golang.org/x/sys/unix"

	"github.com/e2b-dev/infra/packages/orchestrator/internal/sandbox/block"
	"github.com/e2b-dev/infra/packages/orchestrator/internal/sandbox/uffd/fdexit"
	"github.com/e2b-dev/infra/packages/orchestrator/internal/sandbox/uffd/memory"
	"github.com/e2b-dev/infra/packages/shared/pkg/logger"
)

var tracer = otel.Tracer("github.com/e2b-dev/infra/packages/orchestrator/internal/sandbox/uffd/userfaultfd")

const maxRequestsInProgress = 4096

var ErrUnexpectedEventType = errors.New("unexpected event type")

// hasEvent checks if a specific poll event flag is set in revents.
func hasEvent(revents, event int16) bool {
	return revents&event != 0
}

type Userfaultfd struct {
	fd Fd

	src block.Slicer
	ma  *memory.Mapping

	// We don't skip the already mapped pages, because if the memory is swappable the page *might* under some conditions be mapped out.
	// For hugepages this should not be a problem, but might theoretically happen to normal pages with swap
	missingRequests *block.Tracker
	// We use the settleRequests to guard the missingRequests so we can access a consistent state of the missingRequests after the requests are finished.
	settleRequests sync.RWMutex

	prefetchTracker *block.PrefetchTracker

	wg errgroup.Group

	logger logger.Logger
}

// NewUserfaultfdFromFd creates a new userfaultfd instance with optional configuration.
func NewUserfaultfdFromFd(fd uintptr, src block.Slicer, m *memory.Mapping, logger logger.Logger) (*Userfaultfd, error) {
	blockSize := src.BlockSize()

	for _, region := range m.Regions {
		if region.PageSize != uintptr(blockSize) {
			return nil, fmt.Errorf("block size mismatch: %d != %d for region %d", region.PageSize, blockSize, region.BaseHostVirtAddr)
		}
	}

	u := &Userfaultfd{
		fd:              Fd(fd),
		src:             src,
		missingRequests: block.NewTracker(blockSize),
		prefetchTracker: block.NewPrefetchTracker(blockSize),
		ma:              m,
		logger:          logger,
	}

	// By default this was unlimited.
	// Now that we don't skip previously faulted pages we add at least some boundaries to the concurrency.
	// Also, in some brief tests, adding a limit actually improved the handling at high concurrency.
	u.wg.SetLimit(maxRequestsInProgress)

	return u, nil
}

func (u *Userfaultfd) Close() error {
	return u.fd.close()
}

// Read from UFFD file descriptor all available events
//
// It will read out of the file descriptor until no more bytes are available
// (indicating that no new events are available), and returns them
// in two separate buffers, depending on the kind of event.
// At the moment we handle two types of events: UFFD_EVENT_PAGEFAULT and
// UFFD_EVENT_REMOVE
func (u *Userfaultfd) ReadAvailableEvents(
	ctx context.Context,
) ([]UffdPagefault, []UffdRemove, error) {
	buf := make([]byte, unsafe.Sizeof(UffdMsg{}))
	var pagefaultEvents []UffdPagefault
	var removeEvents []UffdRemove

	for {
		ret, err := syscall.Read(int(u.fd), buf)
		if err == syscall.EINTR {
			u.logger.Debug(ctx, "uffd: interrupted read. Reading again")

			continue
		} else if err == syscall.EAGAIN {
			// An EAGAIN here means that there isn't anything more to read; we're done.
			break
		}

		// `Read` returned with 0 bytes actually read. No more events to read
		// and the writing end has been closed. This should never happen, unless
		// something (us or Firecracker) closes the file descriptor
		// TODO: Ignore it for now, but maybe we should return an error(?)
		if ret == 0 {
			break
		}

		msg := *(*UffdMsg)(unsafe.Pointer(&buf[0]))

		msgEvent := getMsgEvent(&msg)
		switch msgEvent {
		case UFFD_EVENT_PAGEFAULT:
			arg := getMsgArg(&msg)
			pagefault := *((*UffdPagefault)(unsafe.Pointer(&arg[0])))
			pagefaultEvents = append(pagefaultEvents, pagefault)
		case UFFD_EVENT_REMOVE:
			arg := getMsgArg(&msg)
			remove := *((*UffdRemove)(unsafe.Pointer(&arg[0])))
			removeEvents = append(removeEvents, remove)
		default:
			return nil, nil, ErrUnexpectedEventType
		}
	}

	return pagefaultEvents, removeEvents, nil
}

func (u *Userfaultfd) Serve(
	ctx context.Context,
	fdExit *fdexit.FdExit,
) error {
	pollFds := []unix.PollFd{
		{Fd: int32(u.fd), Events: unix.POLLIN},
		{Fd: fdExit.Reader(), Events: unix.POLLIN},
	}

	eagainCounter := newCounterReporter(u.logger, "uffd: eagain during fd read (accumulated)")
	defer eagainCounter.Close(ctx)

	noDataCounter := newCounterReporter(u.logger, "uffd: no data in fd (accumulated)")
	defer noDataCounter.Close(ctx)

	exitFdErrorCounter := newCounterReporter(u.logger, "uffd: exit fd poll errors (accumulated)")
	defer exitFdErrorCounter.Close(ctx)

	uffdErrorCounter := newCounterReporter(u.logger, "uffd: uffd fd poll errors (accumulated)")
	defer uffdErrorCounter.Close(ctx)

	pollErrorEvents := map[int16]string{
		unix.POLLHUP:  "POLLHUP",
		unix.POLLERR:  "POLLERR",
		unix.POLLNVAL: "POLLNVAL",
	}

	// When a remove event arrives in the UFFD file descriptor, trying to copy() or zero() a page
	// will return a -EAGAIN. We need to read the remove event from the file descriptor and handle
	// it before we are able to serve any new pagefaults.
	// When that happens we add the failed events here, so that we retry in the next iteration after
	// we have read the remove event from the queue.
	deferredPfEvents := make([]UffdPagefault, 0)

	for {
		if _, err := unix.Poll(
			pollFds,
			-1,
		); err != nil {
			if err == unix.EINTR {
				u.logger.Debug(ctx, "uffd: interrupted polling, going back to polling")

				continue
			}

			if err == unix.EAGAIN {
				u.logger.Debug(ctx, "uffd: eagain during polling, going back to polling")

				continue
			}

			u.logger.Error(ctx, "UFFD serve polling error", zap.Error(err))

			return fmt.Errorf("failed polling: %w", err)
		}

		exitFd := pollFds[1]
		if hasEvent(exitFd.Revents, unix.POLLIN) {
			errMsg := u.wg.Wait()
			if errMsg != nil {
				u.logger.Warn(ctx, "UFFD fd exit error while waiting for goroutines to finish", zap.Error(errMsg))

				return fmt.Errorf("failed to handle uffd: %w", errMsg)
			}

			return nil
		}

		// Track exit fd error events
		for event, name := range pollErrorEvents {
			if hasEvent(exitFd.Revents, event) {
				exitFdErrorCounter.Increase(name)
			}
		}

		uffdFd := pollFds[0]

		// Track uffd error events
		for event, name := range pollErrorEvents {
			if hasEvent(uffdFd.Revents, event) {
				uffdErrorCounter.Increase(name)
			}
		}

		if !hasEvent(uffdFd.Revents, unix.POLLIN) {
			// Uffd is not ready for reading as there is nothing to read on the fd.
			// https://github.com/firecracker-microvm/firecracker/issues/5056
			// https://elixir.bootlin.com/linux/v6.8.12/source/fs/userfaultfd.c#L1149
			// TODO: Check for all the errors
			// - https://docs.kernel.org/admin-guide/mm/userfaultfd.html
			// - https://elixir.bootlin.com/linux/v6.8.12/source/fs/userfaultfd.c
			// - https://man7.org/linux/man-pages/man2/userfaultfd.2.html
			// It might be possible to just check for data != 0 in the syscall.Read loop
			// but I don't feel confident about doing that.
			noDataCounter.Increase("POLLIN")

			continue
		}

		pfEvents, removeEvents, err := u.ReadAvailableEvents(ctx)
		if err != nil {
			u.logger.Error(ctx, "uffd: read error", zap.Error(err))

			return fmt.Errorf("failed to read: %w", err)
		}

		// First serve any deferred events from the previous iteration
		pfEvents = append(deferredPfEvents, pfEvents...)
		deferredPfEvents = deferredPfEvents[:0]

		// No events were found which is weird since, if we are here,
		// poll() returned with an event indicating that UFFD had something
		// for us to read. Log an error and continue
		if len(pfEvents) == 0 && len(removeEvents) == 0 {
			eagainCounter.Increase("EAGAIN")

			continue
		}

		// We successfully read all available UFFD events.
		noDataCounter.Log(ctx)
		eagainCounter.Log(ctx)

		for _, removeEvent := range removeEvents {
			start := uintptr(removeEvent.start)
			end := uintptr(removeEvent.end)

			// At the moment, we simply mark the pages as removed. This information
			// is later used to determine how we should handle page faults.
			if err := u.ma.SetPageState(start, end, memory.Removed); err != nil {
				return fmt.Errorf("failed to set page sate: %w", err)
			}
		}

		for _, pfEvent := range pfEvents {
			// We don't handle minor page faults
			if pfEvent.flags&UFFD_PAGEFAULT_FLAG_MINOR != 0 {
				return fmt.Errorf("unexpected MINOR pagefault event, closing UFFD")
			}

			// We don't handle write-protection page faults, we're using asynchronous write protection
			if pfEvent.flags&UFFD_PAGEFAULT_FLAG_WP != 0 {
				return fmt.Errorf("unexpected WP pagefault event, closing UFFD")
			}

			addr := getPagefaultAddress(&pfEvent)
			var accessType block.AccessType
			if pfEvent.flags&UFFD_PAGEFAULT_FLAG_WRITE == 0 {
				accessType = block.Read
			} else {
				accessType = block.Write
			}

			offset, pagesize, err := u.ma.GetOffset(addr)
			if err != nil {
				u.logger.Error(ctx, "UFFD serve got mapping error", zap.Error(err))

				return fmt.Errorf("failed to map: %w", err)
			}

			state, err := u.ma.GetPageState(addr)
			if err != nil {
				u.logger.Error(ctx, "UFFD serve got mapping error", zap.Error(err))

				return fmt.Errorf("failed to map: %w", err)
			}

			var handled bool
			switch state {
			case memory.Faulted:
				continue
			case memory.Removed:
				handled, err = u.zeroPage(addr, pagesize)
			case memory.Unfaulted:
				handled, err = u.faultPage(ctx, addr, offset, pagesize, u.src, fdExit.SignalExit, accessType)
			default:
				return fmt.Errorf("unexpected memory.PageState: %#v", state)
			}

			if err != nil {
				return fmt.Errorf("failed to handle page fault: %w", err)
			}

			if handled {
				if err := u.ma.SetPageState(addr, addr+pagesize, memory.Faulted); err != nil {
					return fmt.Errorf("failted to set state for page: %w", err)
				}
			} else {
				deferredPfEvents = append(deferredPfEvents, pfEvent)
			}
		}
	}
}

func (u *Userfaultfd) Dirty() *block.Tracker {
	// This will be at worst cancelled when the uffd is closed.
	u.settleRequests.Lock()
	// The locking here would work even without using defer (just lock-then-unlock the mutex), but at this point let's make it lock to the clone,
	// so it is consistent even if there is a another uffd call after.
	defer u.settleRequests.Unlock()

	return u.missingRequests.Clone()
}

func (u *Userfaultfd) PrefetchData() block.PrefetchData {
	// This will be at worst cancelled when the uffd is closed.
	u.settleRequests.Lock()
	// The locking here would work even without using defer (just lock-then-unlock the mutex), but at this point let's make it lock to the clone,
	// so it is consistent even if there is a another uffd call after.
	defer u.settleRequests.Unlock()

	return u.prefetchTracker.PrefetchData()
}

// Prefault proactively copies a page to guest memory at the given offset.
// This is used to speed up sandbox starts by prefetching pages that are known to be needed.
// Returns nil on success, or if the page is already mapped (EEXIST is handled gracefully).
func (u *Userfaultfd) Prefault(ctx context.Context, offset int64, data []byte) error {
	ctx, span := tracer.Start(ctx, "prefault page")
	defer span.End()

	// Get host virtual address and page size for this offset
	addr, pagesize, err := u.ma.GetHostVirtAddr(offset)
	if err != nil {
		return fmt.Errorf("failed to get host virtual address: %w", err)
	}

	if len(data) != int(pagesize) {
		return fmt.Errorf("data length (%d) is less than pagesize (%d)", len(data), pagesize)
	}

	handled, err := u.faultPage(ctx, addr, offset, pagesize, directDataSource{data, int64(pagesize)}, nil, block.Prefetch)

	if err == nil {
		return err
	}

	if !handled {
		return fmt.Errorf("unexpected EAGAIN during prefault")
	}

	return nil
}

// directDataSource wraps a byte slice to implement block.Slicer for prefaulting.
type directDataSource struct {
	data     []byte
	pagesize int64
}

func (d directDataSource) Slice(_ context.Context, _, _ int64) ([]byte, error) {
	return d.data, nil
}

func (d directDataSource) BlockSize() int64 {
	return d.pagesize
}

func (u *Userfaultfd) zeroPage(
	addr uintptr,
	pagesize uintptr,
) (bool, error) {
	var err error

	if pagesize == 4096 {
		// 4K pages we can (and should) handle by providing a zero page. This
		// is the fast path
		err = u.fd.zero(addr, pagesize, 0)
	} else {
		zeroHugePage := make([]byte, pagesize)
		// Huge pages, on the other hand, don't work fine with uffdio_zeropage. In these
		// cases, we should explicitly copy page size number of zero bytes using uffdio_copy.
		err = u.fd.copy(addr, pagesize, zeroHugePage, 0)
	}

	// Page is already mapped
	// This should not happen, since we're tracking the state of every page
	// and if we have handled some page, we shouldn't try to page fault it again.
	//
	// Moreover, the man page (man 2 uffdio_copy) doesn't mention EEXIST as a
	// potential error code to return, however it definitely happens.
	// Ignoring it seems to be fine, but we should look into it better.
	if errors.Is(err, unix.EEXIST) {
		return true, nil
	}

	if errors.Is(err, unix.EAGAIN) {
		// This happens when a remove event arrives in the UFFD file descriptor while
		// we are trying to copy()/zero() a page. We need to retry.
		return false, nil
	}

	if err == nil {
		return true, nil
	}

	return false, err
}

func (u *Userfaultfd) faultPage(
	ctx context.Context,
	addr uintptr,
	offset int64,
	pagesize uintptr,
	source block.Slicer,
	onFailure func() error,
	accessType block.AccessType,
) (bool, error) {
	span := trace.SpanFromContext(ctx)

	// The RLock must be called inside the goroutine to ensure RUnlock runs via defer,
	// even if the errgroup is cancelled or the goroutine returns early.
	// This check protects us against race condition between marking the request as missing and accessing the missingRequests tracker.
	// The Firecracker pause should return only after the requested memory is faulted in, so we don't need to guard the pagefault from the moment it is created.
	u.settleRequests.RLock()
	defer u.settleRequests.RUnlock()

	defer func() {
		if r := recover(); r != nil {
			u.logger.Error(ctx, "UFFD serve panic", zap.Any("pagesize", pagesize), zap.Any("panic", r))
		}
	}()

	b, dataErr := source.Slice(ctx, offset, int64(pagesize))
	if dataErr != nil {
		var signalErr error
		if onFailure != nil {
			signalErr = onFailure()
		}

		joinedErr := errors.Join(dataErr, signalErr)

		span.RecordError(joinedErr)
		u.logger.Error(ctx, "UFFD serve data fetch error", zap.Error(joinedErr))

		return false, fmt.Errorf("failed to read from source: %w", joinedErr)
	}

	var copyMode CULong

	copyErr := u.fd.copy(addr, pagesize, b, copyMode)

	// Page is already mapped
	// This should not happen, since we're tracking the state of every page
	// and if we have handled some page, we shouldn't try to page fault it again.
	//
	// Moreover, the man page (man 2 uffdio_copy) doesn't mention EEXIST as a
	// potential error code to return, however it definitely happens.
	// Ignoring it seems to be fine, but we should look into it better.
	if errors.Is(copyErr, unix.EEXIST) {
		span.SetAttributes(attribute.Bool("uffd.already_mapped", true))

		return true, nil
	}

	if errors.Is(copyErr, unix.EAGAIN) {
		u.logger.Debug(ctx, "UFFD copy page EAGAIN. Ignoring", zap.Uintptr("addr", addr))

		return false, nil
	}

	if copyErr != nil {
		var signalErr error
		if onFailure != nil {
			signalErr = onFailure()
		}

		joinedErr := errors.Join(copyErr, signalErr)

		span.RecordError(joinedErr)
		u.logger.Error(ctx, "UFFD serve uffdio copy error", zap.Error(joinedErr))

		return false, fmt.Errorf("failed uffdio copy %w", joinedErr)
	}

	// Add the offset to the missing requests tracker with metadata.
	u.missingRequests.Add(offset)
	u.prefetchTracker.Add(offset, accessType)

	return true, nil
}
