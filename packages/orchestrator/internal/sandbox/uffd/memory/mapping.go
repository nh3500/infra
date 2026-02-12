package memory

import (
	"fmt"

	"github.com/e2b-dev/infra/packages/orchestrator/internal/sandbox/block"
	"github.com/e2b-dev/infra/packages/shared/pkg/fc/models"
)

type AddressNotFoundError struct {
	hostVirtAddr uintptr
}

func (e AddressNotFoundError) Error() string {
	return fmt.Sprintf("host virtual address %d not found in any mapping", e.hostVirtAddr)
}

type AddressNotPageAlignedError struct {
	hostVirtAddr uintptr
	pageSize     uintptr
}

func (e AddressNotPageAlignedError) Error() string {
	return fmt.Sprintf("host virtual address %d not aligned in regions page size %d", e.hostVirtAddr, e.pageSize)
}

type OffsetNotFoundError struct {
	offset int64
}

func (e OffsetNotFoundError) Error() string {
	return fmt.Sprintf("offset %d not found in any mapping", e.offset)
}

type Mapping struct {
	Regions []Region
}

func NewMapping(regions []Region) *Mapping {
	return &Mapping{Regions: regions}
}

func NewMappingFromFc(regions []*models.GuestMemoryRegionMapping) (*Mapping, error) {
	r := make([]Region, len(regions))

	for i, infoRegion := range regions {
		if infoRegion.BaseHostVirtAddr == nil || infoRegion.Size == nil || infoRegion.Offset == nil || infoRegion.PageSize == nil {
			return nil, fmt.Errorf("missing required fields for memory region %d", i)
		}

		nrPages := *infoRegion.Size / *infoRegion.PageSize
		PageState := make([]PageState, nrPages)

		r[i] = Region{
			BaseHostVirtAddr: uintptr(*infoRegion.BaseHostVirtAddr),
			Size:             uintptr(*infoRegion.Size),
			Offset:           uintptr(*infoRegion.Offset),
			PageSize:         uintptr(*infoRegion.PageSize),
			PageState:        PageState,
		}
	}

	return NewMapping(r), nil
}

// GetOffset returns the relative offset and the pagesize of the mapped range for a given address.
func (m *Mapping) GetOffset(hostVirtAddr uintptr) (int64, uintptr, error) {
	for _, r := range m.Regions {
		if hostVirtAddr >= r.BaseHostVirtAddr && hostVirtAddr < r.endHostVirtAddr() {
			return r.shiftedOffset(hostVirtAddr), r.PageSize, nil
		}
	}

	return 0, 0, AddressNotFoundError{hostVirtAddr: hostVirtAddr}
}

// GetHostVirtRanges returns the host virtual addresses and sizes (ranges) that cover exactly the given [offset, offset+length) range in the host virtual address space.
func (m *Mapping) GetHostVirtRanges(off int64, size int64) (hostVirtRanges []block.Range, err error) {
	for n := int64(0); n < size; {
		currentOff := off + n

		region, err := m.getHostVirtRegion(currentOff)
		if err != nil {
			return nil, err
		}

		start := region.shiftedHostVirtAddr(currentOff)
		remainingSize := min(int64(region.endHostVirtAddr()-start), size-n)

		r := block.NewRange(int64(start), remainingSize)

		hostVirtRanges = append(hostVirtRanges, r)

		n += r.Size
	}

	return hostVirtRanges, nil
}

// getHostVirtRegion returns the region that contains the given offset.
func (m *Mapping) getHostVirtRegion(off int64) (*Region, error) {
	for _, r := range m.Regions {
		if off >= int64(r.Offset) && off < r.endOffset() {
			return &r, nil
		}
	}

	return nil, OffsetNotFoundError{offset: off}
}

// GetHostVirtAddr returns the host virtual address and page size for the given offset.
func (m *Mapping) GetHostVirtAddr(off int64) (uintptr, uintptr, error) {
	region, err := m.getHostVirtRegion(off)
	if err != nil {
		return 0, 0, err
	}

	return region.shiftedHostVirtAddr(off), region.PageSize, nil
}

// GetPageState returns the state of the page with the given start address.
func (m *Mapping) GetPageState(hostVirtAddr uintptr) (PageState, error) {
	for _, r := range m.Regions {
		if r.addrInRegion(hostVirtAddr) {
			if hostVirtAddr%r.PageSize != 0 {
				return "", AddressNotPageAlignedError{hostVirtAddr: hostVirtAddr, pageSize: r.PageSize}
			}

			return r.pageState(hostVirtAddr), nil
		}
	}

	return "", AddressNotFoundError{hostVirtAddr: hostVirtAddr}
}

// SetPageState sets a new state for a range of pages.
func (m *Mapping) SetPageState(startHostVirtAddr uintptr, endHostVirtAddr uintptr, pageState PageState) error {
	for i := range m.Regions {
		if m.Regions[i].addrInRegion(startHostVirtAddr) {
			// The entirety of the range needs to be in the same region. In other words: we can't have here a region
			// [startHostVirtAddr, endHostVirtAddr) that spans across more than one guest memory regions
			if !m.Regions[i].addrInRegion(endHostVirtAddr - 1) {
				return AddressNotFoundError{hostVirtAddr: endHostVirtAddr}
			}

			// Both start and end addresses need to be page aligned.
			pageSize := m.Regions[i].PageSize
			if startHostVirtAddr%pageSize != 0 {
				return AddressNotPageAlignedError{hostVirtAddr: startHostVirtAddr, pageSize: pageSize}
			}

			if endHostVirtAddr%pageSize != 0 {
				return AddressNotPageAlignedError{hostVirtAddr: endHostVirtAddr, pageSize: pageSize}
			}

			for addr := startHostVirtAddr; addr < endHostVirtAddr; addr += pageSize {
				m.Regions[i].setPageState(addr, pageState)
			}

			return nil
		}
	}

	return AddressNotFoundError{hostVirtAddr: startHostVirtAddr}
}
