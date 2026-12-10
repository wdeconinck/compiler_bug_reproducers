# Fortran OpenMP `PRIVATE` Array Default Initialization Reproducer

This directory contains a reproducer for missing default initialization of
components in an OpenMP `PRIVATE` array of a finalizable Fortran derived type.

## Context

This was discovered in ECMWF's Atlas project while testing arrays of Fortran
trace handles inside OpenMP parallel regions. An incorrectly initialized
default-null C pointer can subsequently cause invalid resource releases.
The reduced example has no Atlas dependencies and requires no C or C++ code.
It only checks initialization; it never dereferences or releases a C pointer.

## Description

The reproducer consists of [main.F90](main.F90). A derived type contains a
`type(c_ptr)` component initialized to `c_null_ptr`, and has an elemental final
subroutine. An array of three objects is checked in a two-thread parallel region,
repeated 32 times.

Five source variants are selected with `WORKAROUND`:

- `WORKAROUND=0`: declares the array outside the parallel region and lists it in
  an OpenMP `private` clause.
- `WORKAROUND=1`: each thread calls a recursive procedure that declares its own
  local array of the same type.
- `WORKAROUND=2`: each thread enters a Fortran `BLOCK` inside the parallel region
  and declares its own local array there, without a helper procedure.
- `WORKAROUND=3`: keeps the OpenMP `private` array but replaces the default-null
  component with `type(c_ptr), allocatable :: ptr`. It checks that each component
  starts unallocated, instead of checking that its C pointer value is null.
- `WORKAROUND=4`: keeps the plain C pointer and OpenMP `private` array, adding
  `logical :: initialized = .false.`. It checks this flag instead of
  `c_associated`, sets it to `.true.` during initialization and resets it to
  `.false.` during finalization. Both transitions are also checked.

All five variants should compile, print `Incorrectly initialized components: 0`
and exit successfully on a compiler implementing the required features.
Under OpenMP's
[list-item privatization rules](https://www.openmp.org/spec-html/5.2/openmpse25.html),
a privatized Fortran object whose type has default initialization must receive
that default initialization. The component here is a C pointer value, not a
Fortran variable with the `POINTER` attribute.

In the failing `WORKAROUND=0` path, some private components are non-null on entry, before
application code has assigned them. The program reports the number of incorrect
components and exits with status 1. The count can vary with compiler, optimization
and stack contents; it is not part of the expected output.

## Observed results

Tested on Linux x86-64 at both `-O0` and `-O3`, unless an optimization level is
specified in the compiler column:

| Compiler | `WORKAROUND=0` (private array) | `WORKAROUND=1` (procedure-local array) | `WORKAROUND=2` (block-local array) | `WORKAROUND=3` (allocatable component) | `WORKAROUND=4` (logical flag) |
|---|---|---|---|---|---|
| NVHPC 22.11, 23.7 | Runtime failure (exit 1) | Pass | Compile error: unimplemented feature | Runtime failure (exit 1) | Runtime failure (exit 1) |
| NVHPC 24.1, 24.5, 24.7, 24.9, 24.11 | Runtime failure (exit 1) | Pass | Compile error: unimplemented feature | Runtime failure (exit 1) | Runtime failure (exit 1) |
| NVHPC 25.1, 25.3, 25.5, 25.7, 25.9, 25.11 | Runtime failure (exit 1) | Pass | Compile error: unimplemented feature | Runtime failure (exit 1) | Runtime failure (exit 1) |
| NVHPC 26.1, 26.3, 26.5, 26.9 | Runtime failure (exit 1) | Pass | Compile error: unimplemented feature | Runtime failure (exit 1) | Runtime failure (exit 1) |
| GNU Fortran 8.5.0, 9.3.0, 10.3.0, 11.2.0, 12.2.0 | Runtime failure (exit 1) | Pass | Pass | Pass | Runtime failure (exit 1) |
| GNU Fortran 13.1.0, 13.2.0, 14.1.0, 14.2.0, 15.1.0, 15.2.0 | Runtime failure (exit 1) | Pass | Pass | Pass | Runtime failure (exit 1) |
| Intel Classic ifort 2021.10.0 | Runtime failure (exit 1) | Pass | Pass | Runtime failure (exit 1) | Runtime failure (exit 1) |
| Intel ifx 2025.0.1, `-O0` | Runtime failure (exit 1) | Pass | Pass | Pass | Runtime failure (exit 1) |
| Intel ifx 2025.0.1, `-O3` | Runtime failure (exit 1) | Pass | Pass | Pass | Pass |
| LLVM Flang 22.0.0git (AMD AFAR drop 22.3.0) | Pass | Pass | Pass | Pass | Pass |
| Classic Flang (AOCC 2.3.0, 3.1.0), `-O0` | Runtime failure (exit 1) | Pass | Compile error: unimplemented feature | Runtime failure (exit 1) | Runtime failure (exit 1) |
| Classic Flang (AOCC 2.3.0, 3.1.0), `-O3` | Runtime failure (exit 1) | Pass | Compile error: unimplemented feature | Runtime failure (exit 1) | Pass |
| Classic Flang (AOCC 4.0.0), `-O0` | Runtime failure (exit 1) | Pass | Compile error: unimplemented feature | Runtime failure (exit 1) | Runtime failure (exit 1) |
| Classic Flang (AOCC 4.0.0), `-O3` | Pass | Pass | Compile error: unimplemented feature | Runtime failure (exit 1) | Pass |

Runtime failure means compilation succeeded but the program detected incorrectly
initialized components and executed `STOP 1`. Compile error means no executable
was produced; for the NVHPC block variant, the diagnostic is
`NVFORTRAN-S-1219-Unimplemented feature: BLOCK construct in the scope of a parallel directive.`
Classic Flang reports the same unimplemented feature with the prefix
`F90-S-1219`.

These are standalone reproducer results, not full Atlas build results.
The reduced example also fails with GNU, Intel and classic Flang; it is not
NVHPC-specific. Modern LLVM Flang passes all five variants.

The Flang runtime results were repeated 15 times per variant and optimization
level, using `MALLOC_PERTURB_=85,165,255` with glibc's thread cache disabled.
AOCC 4.0.0's passing private-array result is specific to the tested `-O3` build;
it does not indicate that the initialization bug is fixed at other settings.
The allocatable-component and logical-flag variants were also repeated 15 times at each
optimization level for every compiler listed above, using the same perturbation
settings.

## Usage

Initialize the compiler environment as usual, then run:

```sh
./run.sh
FFLAGS=-O3 ./run.sh
FC=gfortran OPENMP_FLAGS=-fopenmp ./run.sh
FC=ifort OPENMP_FLAGS=-qopenmp ./run.sh
FC=ifx OPENMP_FLAGS=-fiopenmp ./run.sh
FC=amdflang OPENMP_FLAGS=-fopenmp ./run.sh
FC=flang OPENMP_FLAGS=-fopenmp ./run.sh
```

For modern LLVM Flang, if linking cannot locate `libquadmath` or `libatomic`,
select an installed GCC toolchain, for example:

```sh
FC=amdflang OPENMP_FLAGS=-fopenmp FFLAGS="-O0 --gcc-toolchain=/path/to/gcc" ./run.sh
```

The script uses `FC=nvfortran`, `FFLAGS=-O0` and `OPENMP_FLAGS=-mp` by default.
It builds and runs `WORKAROUND=0`, `WORKAROUND=1`, `WORKAROUND=3` and
`WORKAROUND=4`, and reports whether the initialization bug reproduces.
`WORKAROUND=2` is tested manually, as
shown below, because NVHPC rejects that variant at compile time.
As in entry 004, a reproduced bug is a successful script result. Compilation
failures, unexpected exit statuses, and failure of the required procedure-local
comparison (`WORKAROUND=1`) make the script fail. Initialization failures
(exit 1) in `WORKAROUND=0`, `WORKAROUND=3` or `WORKAROUND=4` are reported as observed results,
not script failures.
The program requires two OpenMP threads and exits with status 2 if the runtime
cannot provide them.

Optional Linux heap perturbation:

```sh
MALLOC_PERTURB_=165 GLIBC_TUNABLES=glibc.malloc.tcache_count=0 ./run.sh
```

The private array itself can reside on the stack, so heap perturbation does not
guarantee a particular failure count and is not required to reproduce the bug.

To compile and run all five variants manually:

```sh
mkdir -p build
cd build
nvfortran -mp -O0 -DWORKAROUND=0 ../main.F90 -o private
./private

nvfortran -mp -O0 -DWORKAROUND=1 ../main.F90 -o local
./local

# Use a compiler supporting BLOCK inside an OpenMP parallel region.
gfortran -fopenmp -O0 -DWORKAROUND=2 ../main.F90 -o block
./block

nvfortran -mp -O0 -DWORKAROUND=3 ../main.F90 -o allocatable
./allocatable

nvfortran -mp -O0 -DWORKAROUND=4 ../main.F90 -o logical_flag
./logical_flag
```

## `BLOCK` alternative

`WORKAROUND=2` replaces the recursive helper with a Fortran `BLOCK` directly
inside the parallel region:

```fortran
block
  type(handle) :: handles(3)

  call check(handles, failures)
end block
```

This passes with every GNU Fortran release listed in the table above, Intel
Classic 2021.10.0, ifx 2025.0.1, and modern LLVM Flang 22.0.0git, at both `-O0`
and `-O3`. Every NVHPC and classic Flang release listed above rejects it at both
optimization levels. NVHPC reports:

```text
NVFORTRAN-S-1219-Unimplemented feature: BLOCK construct in the scope of a parallel directive.
```

The script therefore retains `WORKAROUND=1`, the procedure-local array, as its
working comparison. The manual commands in [Usage](#usage) include
`WORKAROUND=2` using gfortran; use `-qopenmp` with ifort or `-fiopenmp` with ifx
instead of `-fopenmp` when trying those compilers.

## Allocatable-component alternative

`WORKAROUND=3` changes the representation of an empty handle from a null C pointer
to an unallocated Fortran component:

```fortran
type(c_ptr), allocatable :: ptr
```

The original array's components are unallocated. OpenMP's privatization rules
require the new private components to start unallocated too. The check therefore
uses `allocated(ptr)` without reading an unallocated component's value.

This passes on all tested GNU Fortran releases, ifx 2025.0.1 and modern LLVM
Flang. It still fails on the tested NVHPC releases, Intel Classic 2021.10.0 and
classic Flang, so it is only a partial workaround.

This variant never allocates the component. It tests the initial allocation
status only, not subsequent pointer-value initialization, resource ownership or
allocation/finalization ordering. In particular, it does not exercise the
separate Atlas issue with premature allocatable-component deallocation during
NVHPC `BLOCK` finalization.

## Logical-flag alternative

`WORKAROUND=4` adds an explicit state flag without changing the plain pointer
storage or adding any allocation:

```fortran
type(c_ptr) :: ptr = c_null_ptr
logical :: initialized = .false.
```

The check first requires the flag to be false. It then initializes the handle
with the address of a local integer and requires the flag to be true. Finally,
it explicitly calls the final subroutine and requires the flag to be false
again. This variant does not use `c_associated` to decide whether the handle is
initialized, and never dereferences or releases the pointed-to integer.

The final subroutine clears the C pointer when the flag is true, then resets the
flag to false. `initialized` names the requested false/true/false state
sequence; a flag named `is_null` would conventionally have the opposite polarity.

Adding another default-initialized component does not reliably avoid the
private-array initialization issue. This variant fails with every tested NVHPC
and GNU Fortran release and Intel Classic at both optimization levels. It passes
with modern LLVM Flang at both levels, and with ifx and classic Flang only in the
tested `-O3` builds, not at `-O0`. It is therefore not a portable workaround.
The checks cover the flag transitions through explicit procedure calls; they
do not verify whether OpenMP automatically invokes the final subroutine.

## Files

- `main.F90`: private-array, procedure-local, block-local, allocatable-component and logical-flag paths
- `run.sh`: compile and verify script for `WORKAROUND=0`, `WORKAROUND=1`, `WORKAROUND=3` and `WORKAROUND=4`
