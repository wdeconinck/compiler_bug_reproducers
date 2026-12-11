# ifx OpenMP `PRIVATE` Allocatable Scalar Allocation Status Reproducer

This directory contains a reproducer for an Intel ifx bug: the private copy of an
unallocated allocatable scalar listed in an OpenMP `private` clause starts with an
allocated status.

## Context

This was discovered in ECMWF's Atlas project. A test privatizes an unallocated
`type(atlas_Trace), allocatable` handle, then allocates and assigns it inside the
parallel region. With ifx, `ALLOCATE` failed with:

```text
forrtl: severe (151): allocatable array is already allocated
```

The reduced example has no Atlas dependencies and requires no C or C++ code.

## Description

The reproducer consists of [main.F90](main.F90). The original variable is never
allocated. Inside a two-thread parallel region, repeated 32 times, each thread
checks `allocated(x)` on its private copy. If it is unallocated, the thread
allocates and deallocates it; otherwise the failure is counted and `ALLOCATE` is
skipped, so the result is reported rather than aborting.

Under OpenMP's
[list-item privatization rules](https://www.openmp.org/spec-html/5.2/openmpse25.html),
"If the allocation status is unallocated, the new list item … will have an initial
allocation status of unallocated". Every private copy must therefore start
unallocated, and all variants should print
`Private copies already allocated on entry: 0` and exit successfully.

Four source variants are selected with `WORKAROUND`:

- `WORKAROUND=0`: `integer, allocatable :: x`, listed in `private`. The minimal case.
- `WORKAROUND=1`: an allocatable scalar of a derived type with a `c_ptr` component
  initialized to `c_null_ptr` and a final subroutine, like Atlas' trace handle.
- `WORKAROUND=2`: the same derived type with an additional component
  `logical, allocatable :: unused`, which is never allocated.
- `WORKAROUND=3`: no `private` clause; each thread calls a recursive procedure
  declaring its own local `integer, allocatable :: x`.

In the failing variants, every private copy reports `allocated(x)` as true on entry.
The program prints the count and exits with status 1. If such a program allocates the
private copy instead, `ALLOCATE` fails with runtime error 151, or may succeed by
chance; in either case the allocation status is wrong. With newer ifx releases, the
program can instead crash or hang, apparently while freeing the bogus allocation at
the end of the region.

## Observed results

Tested on Linux x86-64 at both `-O0` and `-O3`, five runs per variant, with and
without heap perturbation (`MALLOC_PERTURB_=85,165,255` with glibc's thread cache
disabled):

| Compiler | `WORKAROUND=0` (integer) | `WORKAROUND=1` (derived type) | `WORKAROUND=2` (allocatable component) | `WORKAROUND=3` (procedure-local) |
|---|---|---|---|---|
| Intel ifx 2024.2.1, 2025.0.1, 2025.3.1 | Runtime failure (exit 1) | Runtime failure (exit 1) | Pass | Pass |
| Intel ifx 2026.2.0 (conda-forge) | Crash, occasionally exit 1 | Crash, occasionally exit 1 | Pass | Pass |
| Intel Classic ifort 2021.10.0, 2021.13.1 | Pass | Pass | Pass | Pass |
| GNU Fortran 9.3.0, 13.2.0, 15.2.0 | Pass | Pass | Pass | Pass |
| NVHPC 22.11, 24.5, 24.11, 26.1 | Pass | Pass | Pass | Pass |
| LLVM Flang 20.0.0git (AMD AFAR drop 5.1) | Pass | Pass | Pass | Pass |
| Classic Flang (AOCC 4.0.0) | Pass | Pass | Pass | Pass |

The ifx failures were deterministic: every run failed, at both optimization levels.
In the runs inspected, all 64 private copies (32 repetitions, two threads) reported
allocated. `-qopenmp` behaves like `-fiopenmp` (tested with ifx 2025.3.1), and the
failure also occurs with a single thread. The bug is specific to ifx; the classic
Intel compiler is not affected.

ifx 2026.2.0, the latest release at the time of testing, is still affected. It was
installed from conda-forge (`ifx_linux-64`, repackaged Intel binaries), which links
LLVM's OpenMP runtime 23.1.7 instead of Intel's `libiomp5`. It was tested with that
runtime and with Intel's `libiomp5` from ifx 2025.3.1, at `-O0` and `-O3`, with
five runs per variant and two threads, without heap perturbation. Variants 0 and 1
failed in every run with both runtimes: mostly with a segmentation fault
(`forrtl: severe (174)`, in `kmpc_free` in the run inspected), occasionally an abort
or the exit 1 above, and once a hang. This is consistent with freeing the bogus
allocation at the end of the region. Variants 2 and 3 passed in every run.

The release notes for ifx 2026.0 to 2026.2 do not mention a fix for this behavior.

Allocatable *arrays* are not affected: a private `integer, allocatable :: x(:)`
starts unallocated with ifx 2025.0.1 and 2025.3.1.

## Workarounds

- **Allocatable component** (`WORKAROUND=2`): adding an unused, never-allocated
  allocatable component to the derived type makes ifx create correctly unallocated
  private copies. Atlas uses this, guarded by
  `#if defined(__INTEL_COMPILER) || defined(__INTEL_LLVM_COMPILER)`. It only applies
  to derived types.
- **Procedure-local variable** (`WORKAROUND=3`): avoid privatizing the allocatable;
  declare it in a recursive procedure called from inside the parallel region. This
  works for any type, including intrinsic types.

## Relationship to reproducer 005

[Reproducer 005](../005/README.md) concerns *default initialization of components* of
`PRIVATE` arrays, and affects many compilers. This reproducer concerns the *allocation
status* of `PRIVATE` allocatable scalars, which is independent of default
initialization (`WORKAROUND=0` uses an intrinsic type) and affects only ifx.

In a separate check, the same unused allocatable component also made ifx 2025.0.1
default-initialize components of private non-allocatable scalars and arrays. It did
not help ifort, GNU Fortran or NVHPC with those cases, so it is not a workaround for
reproducer 005 in general.

## Usage

Initialize the compiler environment as usual, then run:

```sh
FC=ifx ./run.sh
FC=ifx FFLAGS=-O3 ./run.sh
FC=ifx OPENMP_FLAGS=-qopenmp ./run.sh
FC=gfortran OPENMP_FLAGS=-fopenmp ./run.sh
FC=nvfortran OPENMP_FLAGS=-mp ./run.sh
```

The script uses `FC=ifx`, `FFLAGS=-O0` and `OPENMP_FLAGS=-fiopenmp` by default; set
`FC` explicitly if your environment already exports a different `FC`. It builds and
runs all four variants and reports whether the bug reproduces. As in entries 004 and
005, a reproduced bug is a successful script result. Exit status 1 or a crash in
`WORKAROUND=0` or `1` counts as reproduced. Compilation failures and any failure of
a workaround variant (`WORKAROUND=2` or `3`) make the script fail. The program
requires two OpenMP threads and exits with status 2 if the runtime cannot provide
them. A hang is possible with newer ifx releases; the script has no timeout.

To compile and run one variant manually:

```sh
mkdir -p build
cd build
ifx -fiopenmp -O0 -DWORKAROUND=0 ../main.F90 -o integer
./integer
```
