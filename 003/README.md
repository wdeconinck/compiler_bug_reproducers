# NVHPC `CONTIGUOUS` Copy-In Reproducer

This directory contains a reproducer for an NVHPC
bug triggered by passing a discontiguous array section to a Fortran dummy argument declared with
`CONTIGUOUS`.

## Context

This was discovered in ECMWF's ectrans project when attempting to checksum a discontiguous array slice.
The checksumming algorithm uses the `CONTIGUOUS` attribute. 

## Description

The reproducer is [reproducer.F90](reproducer.F90). It uses a
Fortran-only raw-storage observation via `c_loc` and `c_f_pointer`, and reduces the bytes with a
simple weighted arithmetic norm to mimick a checksumming algorithm.

The case mirrors the shape of a rank-2 slice like `field(2:2,:)`,
which is logically `1 x N` but physically strided in memory. It is expected
that a **contiguous** temporary copy is made due to the presence of the `CONTIGUOUS` attribute

Two executables are produced:

- `WORKAROUND=0`: passes the discontiguous section directly to the `CONTIGUOUS` dummy.
- `WORKAROUND=1`: first makes an explicit contiguous copy, then calls the same norm path.

On a conforming compiler, both executables should pass.
Observed NVHPC version range:

- reproducible in version `22.11`, `23.7` :x:
- not reproducible in version `24.1`, `24.5`, `24.7` :white_check_mark:
- reproducible from `25.1` onwards, tested up to `26.5` :x:
- newer versions were not available and have not been tested

For the tested affected versions, the observed behavior is:

- `WORKAROUND=0`: fails
- `WORKAROUND=1`: passes

## Usage

```sh
./run.sh
FC=nvfortran ./run.sh
```

The script compiles without extra optimization/debug flags, runs, and reports whether the bug reproduces.

## Files

- `reproducer.F90`: reduced reproducer using a weighted arithmetic norm over a raw byte view
- `run.sh`: compile and verify script for the reproducer