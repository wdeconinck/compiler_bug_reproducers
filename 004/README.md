# NVHPC `extern "C"` Exception Reproducer

This directory contains a reproducer for an NVHPC C++ exception-handling bug
triggered by a direct call to a function declared with `extern "C"` linkage.

## Context

This was discovered in ECMWF's Atlas project while testing that reinitializing
a shared Fortran trace handle is rejected with a C++ exception. The reduced
example has no Atlas dependencies and involves no actual C or Fortran code.

## Description

The reproducer consists of [main.cc](main.cc) and [callee.cc](callee.cc).
The callee is a C++ function declared `extern "C"` and explicitly
`noexcept(false)`. It throws an `int`, which the caller attempts to catch with
`catch (int)`.

`extern "C"` specifies language linkage; it does not imply `noexcept`.
Both call paths should print `Caught: 42` and exit successfully.

Two executables are produced:

- `WORKAROUND=0`: calls the throwing function directly.
- `WORKAROUND=1`: calls the same function through a function pointer.

Observed on Linux x86-64 with NVHPC `26.1-0` and `26.9-0`, at both `-O0` and `-O3`:

- `WORKAROUND=0`: terminates with an uncaught `int` exception, exit status 134.
- `WORKAROUND=1`: prints `Caught: 42` and exits successfully.

The direct call also works correctly with Apple Clang on macOS.

## Usage

```sh
./run.sh
CXX=nvc++ CXXFLAGS=-O3 ./run.sh
CXX=clang++ ./run.sh
```

The script compiles both paths using C++17 and `-O0` by default, runs them,
and reports whether the bug reproduces. Compilation failures and workaround
failures cause the script to fail.

To compile and run manually:

```sh
nvc++ -std=c++17 -O0 main.cc callee.cc -o direct
./direct

nvc++ -std=c++17 -O0 -DWORKAROUND=1 main.cc callee.cc -o indirect
./indirect
```

## Files

- `main.cc`: caller with direct and function-pointer call paths
- `callee.cc`: throwing C++ function with C language linkage
- `run.sh`: compile and verify script for the reproducer
