#ifndef WORKAROUND
#define WORKAROUND 0
#endif

module handle_module
  use, intrinsic :: iso_c_binding, only: c_ptr, c_null_ptr, c_associated, c_loc
  implicit none

  type :: handle
#if WORKAROUND == 3
    type(c_ptr), allocatable :: ptr
#else
    type(c_ptr) :: ptr = c_null_ptr
#endif
#if WORKAROUND == 4
    logical :: initialized = .false.
#endif
  contains
    final :: finalize_handle
  end type

contains

  impure elemental subroutine finalize_handle(this)
    type(handle), intent(inout) :: this
#if WORKAROUND == 3
    if (allocated(this%ptr)) deallocate(this%ptr)
#elif WORKAROUND == 4
    if (this%initialized) this%ptr = c_null_ptr
    this%initialized = .false.
#else
    this%ptr = c_null_ptr
#endif
  end subroutine

#if WORKAROUND == 4
  subroutine initialize_handle(this, ptr)
    type(handle), intent(inout) :: this
    type(c_ptr), intent(in) :: ptr

    this%ptr = ptr
    this%initialized = .true.
  end subroutine
#endif

end module

program reproducer
  use handle_module
  use omp_lib, only: omp_get_num_threads
  implicit none
#if WORKAROUND == 0 || WORKAROUND == 3 || WORKAROUND == 4
  type(handle) :: handles(3)
#endif
  integer :: failures, workers, repetition

  failures = 0
  workers = 0
  do repetition = 1, 32
#if WORKAROUND == 1 || WORKAROUND == 2
!$omp parallel num_threads(2) reduction(+:failures) reduction(max:workers)
    workers = omp_get_num_threads()
#if WORKAROUND == 2
    block
      type(handle) :: handles(3)

      call check(handles, failures)
    end block
#else
    call check_local(failures)
#endif
#else
!$omp parallel num_threads(2) private(handles) reduction(+:failures) reduction(max:workers)
    workers = omp_get_num_threads()
    call check(handles, failures)
#endif
!$omp end parallel
  enddo
  if (workers /= 2) then
    print *, 'Two OpenMP threads are required'
    stop 2
  endif
  print *, 'Incorrectly initialized components:', failures
  if (failures /= 0) stop 1

contains

#if WORKAROUND == 1
  recursive subroutine check_local(failures)
    integer, intent(inout) :: failures
    type(handle) :: handles(3)

    call check(handles, failures)
  end subroutine
#endif

  subroutine check(handles, failures)
#if WORKAROUND == 4
    type(handle), intent(inout) :: handles(3)
#else
    type(handle), intent(in) :: handles(3)
#endif
    integer, intent(inout) :: failures
    integer :: i
#if WORKAROUND == 4
    integer, target :: marker

    marker = 0
#endif

    do i = 1, size(handles)
#if WORKAROUND == 3
      if (allocated(handles(i)%ptr)) failures = failures + 1
#elif WORKAROUND == 4
      if (handles(i)%initialized) failures = failures + 1
      call initialize_handle(handles(i), c_loc(marker))
      if (.not. handles(i)%initialized) failures = failures + 1
      call finalize_handle(handles(i))
      if (handles(i)%initialized) failures = failures + 1
#else
      if (c_associated(handles(i)%ptr)) failures = failures + 1
#endif
    enddo
  end subroutine
end program
