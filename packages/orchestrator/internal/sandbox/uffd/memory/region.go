package memory

// PageState describes the states that guest memory page can be in
type PageState string

const (
	// Page has not been faulted in yet
	Unfaulted PageState = "unfaulted"
	// Page has been faulted in
	Faulted PageState = "faulted"
	// Page has been removed
	Removed PageState = "removed"
)

// Region is a mapping of a region of memory of the guest to a region of memory on the host.
// The serialization is based on the Firecracker UFFD protocol communication.
// https://github.com/firecracker-microvm/firecracker/blob/ceeca6a14284537ae0b2a192cd2ffef10d3a81e2/src/vmm/src/persist.rs#L96
type Region struct {
	BaseHostVirtAddr uintptr `json:"base_host_virt_addr"`
	Size             uintptr `json:"size"`
	Offset           uintptr `json:"offset"`
	// This field is deprecated in the newer version of the Firecracker with a new field `page_size`.
	PageSize uintptr `json:"page_size_kib"` // This is actually in bytes in the deprecated version.
	// This field is not used in the serialization. It's metadata we're keeping to track the state of the
	// pages within this region
	PageState []PageState `json:"-"`
}

// endOffset returns the end offset of the region in bytes.
// The end offset is exclusive.
func (r *Region) endOffset() int64 {
	return int64(r.Offset + r.Size)
}

// endHostVirtAddr returns the end address of the region in host virtual address.
// The end address is exclusive.
func (r *Region) endHostVirtAddr() uintptr {
	return r.BaseHostVirtAddr + r.Size
}

// shiftedOffset returns the offset of the given address in the region.
func (r *Region) shiftedOffset(addr uintptr) int64 {
	return int64(addr - r.BaseHostVirtAddr + r.Offset)
}

// shiftedHostVirtAddr returns the host virtual address of the given offset in the region.
func (r *Region) shiftedHostVirtAddr(off int64) uintptr {
	return uintptr(off) + r.BaseHostVirtAddr - r.Offset
}

// pageState returns the current PageState of a page in the region.
//
// This assumes that the caller has already checked that `addr` lies
// within this region.
func (r *Region) pageState(addr uintptr) PageState {
	page_idx := (addr - r.BaseHostVirtAddr) / r.PageSize

	return r.PageState[page_idx]
}

// setPageState sets the current PageState of a page in the region.
//
// This assumes that the caller has already checked that `addr` lies
// within this region.
func (r *Region) setPageState(addr uintptr, state PageState) {
	page_idx := (addr - r.BaseHostVirtAddr) / r.PageSize
	r.PageState[page_idx] = state
}

// addrInRegion returns true if an address is included in the region
func (r *Region) addrInRegion(addr uintptr) bool {
	return addr >= r.BaseHostVirtAddr && addr < r.endHostVirtAddr()
}
