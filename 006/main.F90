#ifndef WORKAROUND
#define WORKAROUND 0
#endif

module handle_module
  use, intrinsic :: iso_c_binding, only: c_ptr, c_null_ptr
  implicit none

  type :: handle
    type(c_ptr) :: ptr = c_null_ptr
#if WORKAROUND == 2
    ! Never allocated; its presence changes how the private copy is created.
    logical, allocatable :: unused
#endif
  contains
    final :: finalize_handle
  end type

contains

  subroutine finalize_handle(this)
    type(handle), intent(inout) :: this
    this%ptr = c_null_ptr
  end subroutine

end module

program reproducer
  use handle_module
  use omp_lib, only: omp_get_num_threads
  implicit none
#if WORKAROUND == 0
  integer, allocatable :: x
#elif WORKAROUND == 1 || WORKAROUND == 2
  type(handle), allocatable :: x
#endif
  integer :: failures, workers, repetition

  failures = 0
  workers = 0
  do repetition = 1, 32
#if WORKAROUND == 3
!$omp parallel num_threads(2) reduction(+:failures) reduction(max:workers)
    workers = omp_get_num_threads()
    call check_local(failures)
#else
!$omp parallel num_threads(2) private(x) reduction(+:failures) reduction(max:workers)
    workers = omp_get_num_threads()
    ! The original x is unallocated, so each private copy must start unallocated.
    if (allocated(x)) then
      failures = failures + 1
    else
      allocate(x)
      deallocate(x)
    endif
#endif
!$omp end parallel
  enddo
  if (workers /= 2) then
    print *, 'Two OpenMP threads are required'
    stop 2
  endif
  print *, 'Private copies already allocated on entry:', failures
  if (failures /= 0) stop 1

contains

#if WORKAROUND == 3
  recursive subroutine check_local(failures)
    integer, intent(inout) :: failures
    integer, allocatable :: x

    if (allocated(x)) then
      failures = failures + 1
    else
      allocate(x)
      deallocate(x)
    endif
  end subroutine
#endif

end program
