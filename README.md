# Compiler Bug Reproducers

Small reproducers for compiler bugs encountered in ECMWF projects.
Each directory contains a description, build instructions, and any known workarounds.

## Table of contents

| Index | Reproducer | Affected compilers |
| --- | --- | --- |
| [001](001/) | [Inherited Fortran finalization and mixed C++/Fortran shared libraries](001/README.md) | Cray CCE |
| [002](002/) | [Finalization of allocatable arrays of derived types](002/README.md) | Cray CCE, Intel classic and LLVM |
| [003](003/) | [Copy-in of discontiguous sections to `CONTIGUOUS` dummy arguments](003/README.md) | NVHPC |
| [004](004/) | [C++ exceptions from direct `extern "C"` calls](004/README.md) | NVHPC |
| [005](005/) | [Default initialization of Fortran OpenMP `PRIVATE` arrays](005/README.md) | NVHPC, GNU Fortran, Intel classic and LLVM, classic Flang |
| [006](006/) | [Allocation status of OpenMP `PRIVATE` allocatable scalars](006/README.md) | Intel LLVM (ifx) |
