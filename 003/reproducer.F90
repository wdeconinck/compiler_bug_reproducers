module checksum_reproducer_mod

! Minimal reproducer for an NVHPC bug involving a discontiguous actual argument
! passed to a CONTIGUOUS dummy. The interesting behavior is not the checksum
! formula itself; it is the path by which the dummy argument is observed as a
! raw contiguous byte sequence.

! The reduced case keeps only the ingredients needed to make the bug visible:
! - a rank-2 slice like source(2:2,:) that is logically 1 x N but not stored
!   as a contiguous block in the parent array,
! - a dummy argument declared CONTIGUOUS, TARGET,
! - an address-based byte view created with c_loc and c_f_pointer,
! - a simple deterministic reduction over those bytes.

! When the compiler honors CONTIGUOUS correctly, a temporary contiguous copy is
! created for a discontiguous actual argument before the dummy is observed as
! raw storage. If that copy-in step is skipped or mishandled, the reduction sees
! the wrong bytes and the checksum changes.

use, intrinsic :: iso_c_binding, only : c_f_pointer, c_size_t, c_loc, c_sizeof, c_double, c_int8_t, c_int64_t

implicit none

private
public :: checksum, expected_checksum

contains

function simple_checksum_real64_r2(array) result(simple_checksum)
  ! Compute a deliberately simple checksum from the raw byte representation of a
  ! rank-2 real(c_double) array.
  !
  ! This routine is intentionally not expressed in terms of normal Fortran array
  ! semantics such as SUM or element-wise loops over reals. Instead it takes an
  ! address-based view of the dummy argument and walks the underlying bytes in
  ! linear storage order. That is the key observation point for the compiler bug.
  !
  ! The exact arithmetic is unimportant. It only needs to be deterministic and
  ! sensitive to byte-order/content differences, so a weighted sum of squared
  ! unsigned byte values is sufficient.
  real(c_double), contiguous, target, intent(in) :: array(:,:)
  integer(c_int64_t) :: simple_checksum
  integer(c_int8_t), pointer :: bytes(:)
  integer(c_size_t) :: byte_count
  integer(c_int64_t) :: byte_value
  integer(c_int64_t) :: weight
  integer :: i

  ! Number of bytes in the contiguous dummy argument storage.
  byte_count = size(array, kind=c_size_t) * c_sizeof(array(1,1))

  ! Reinterpret the dummy argument storage as a linear byte array without making
  ! another copy. This is the reduced analogue of the original checksum path.
  call c_f_pointer(c_loc(array(1,1)), bytes, [int(byte_count)])

  simple_checksum = 0_c_int64_t
  do i = 1, size(bytes)
    ! Treat the signed 8-bit value as an unsigned byte before reducing it.
    byte_value = int(unsigned_byte(bytes(i)), c_int64_t)
    weight = int(i, c_int64_t)
    simple_checksum = simple_checksum + weight * byte_value * byte_value
  end do
end function simple_checksum_real64_r2

#ifndef WORKAROUND
#define WORKAROUND 0
#endif

function checksum(field) result(simple_checksum)
  ! Main reproducer entry point.
  !
  ! With WORKAROUND=0, a potentially discontiguous actual argument is passed
  ! directly into simple_checksum_real64_r2, relying on the compiler to honor
  ! the CONTIGUOUS dummy contract.
  !
  ! With WORKAROUND=1, an explicit contiguous copy is created first. This avoids
  ! the compiler path under suspicion and serves as the known-good workaround.
  real(c_double), intent(in) :: field(:,:)
  integer(c_int64_t) :: simple_checksum
#if WORKAROUND
  real(c_double), allocatable :: contiguous_field(:,:)

  ! Force the expected copy-in step explicitly in source code.
  allocate(contiguous_field(size(field, 1), size(field, 2)))
  contiguous_field(:,:) = field(:,:)
  simple_checksum = simple_checksum_real64_r2(contiguous_field)
#else
  ! Let the compiler handle the discontiguous actual argument.
  simple_checksum = simple_checksum_real64_r2(field)
#endif
end function checksum

function expected_checksum(field) result(simple_checksum)
  ! Reference implementation used by the test harness.
  !
  ! This always makes an explicit contiguous copy before calling the same byte
  ! reduction routine. The comparison between checksum(field) and
  ! expected_checksum(field) therefore isolates the question: did the compiler
  ! behave as though it had created the required contiguous temporary?
  real(c_double), intent(in) :: field(:,:)
  integer(c_int64_t) :: simple_checksum
  real(c_double), allocatable :: contiguous_field(:,:)

  allocate(contiguous_field(size(field, 1), size(field, 2)))
  contiguous_field(:,:) = field(:,:)
  simple_checksum = simple_checksum_real64_r2(contiguous_field)
end function expected_checksum

integer function unsigned_byte(value) result(as_int)
  ! Convert a signed 8-bit storage unit to the corresponding 0..255 value.
  ! This keeps the checksum independent of whether c_int8_t is signed on the
  ! platform, which it typically is.
  integer(c_int8_t), intent(in) :: value

  as_int = int(value)
  if (as_int < 0) as_int = as_int + 256
end function unsigned_byte

end module checksum_reproducer_mod

program reproducer

! The driver constructs one parent array, then evaluates three related cases:
!
! 1. observed = checksum(source(2:2,:))
!    This is the interesting failing path: the actual argument is a rank-2
!    slice that is shape-compatible but physically strided in memory.
!
! 2. expected = expected_checksum(source(2:2,:))
!    This computes the reference answer for the same logical slice, but with an
!    explicit copy that guarantees contiguous storage.
!
! 3. copied = checksum(contiguous_row)
!    This checks that the checksum routine itself is sane when given data that
!    is already contiguous at the call site.
!
! The reproducer therefore distinguishes two failure modes cleanly:
! - if copied /= expected, the reduction logic itself is wrong,
! - if observed /= expected but copied == expected, the problem is specifically
!   in the compiler handling of the discontiguous actual argument.

use, intrinsic :: iso_c_binding, only : c_double, c_int64_t
use checksum_reproducer_mod, only : checksum, expected_checksum

implicit none

real(c_double) :: source(4, 6)
real(c_double) :: contiguous_row(1, 6)
integer(c_int64_t) :: observed
integer(c_int64_t) :: expected
integer(c_int64_t) :: copied
integer :: i
integer :: j

! Fill the parent array with values that vary across both indices so that the
! raw byte pattern is nontrivial and any incorrect storage walk is detectable.
do j = 1, size(source, 2)
  do i = 1, size(source, 1)
    source(i, j) = 1000.0_c_double * real(j, c_double) + real(10 * i + j, c_double) + 0.125_c_double * real(i * j, c_double)
  end do
end do

! A separate contiguous 1 x N array holding the same logical data as the slice
! source(2:2,:). This provides a control case for the checksum routine.
contiguous_row(1, :) = source(2, :)

! The three-way comparison described above.
observed = checksum(source(2:2, :))
expected = expected_checksum(source(2:2, :))
copied = checksum(contiguous_row)

write(*, '(a)') 'tested slice = source(2:2,:)'
write(*, '(a)') 'variant      = Fortran only (simple checksum over raw bytes)'
write(*, '(a,1x,i0)') 'observed  =', observed
write(*, '(a,1x,i0)') 'expected  =', expected
write(*, '(a,1x,i0)') 'copied    =', copied

if (copied /= expected) then
  write(*, '(a)') 'FAILED: explicit contiguous copy does not match the reference implementation.'
  error stop 2
end if

if (observed /= expected) then
  ! This is the compiler-bug signature the reproducer is designed to expose.
  write(*, '(a)') 'FAILED: discontiguous actual argument did not behave like a contiguous temporary.'
  error stop 1
end if

write(*, '(a)') 'PASSED'

end program reproducer