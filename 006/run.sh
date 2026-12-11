#!/usr/bin/env sh

set -eu

fc=${FC:-ifx}
fflags=${FFLAGS:--O0}
openmp_flags=${OPENMP_FLAGS:--fiopenmp}
build_dir="build"

cd "$(dirname "$0")"
mkdir -p "${build_dir}"
ulimit -c 0

for workaround in 0 1 2 3; do
  echo "==> compiling with WORKAROUND=${workaround}"
  (
    cd "${build_dir}"
    # shellcheck disable=SC2086
    "${fc}" ${fflags} ${openmp_flags} -DWORKAROUND="${workaround}" \
      ../main.F90 -o "reproducer-workaround${workaround}"
  )
done

reproduced=0
for workaround in 0 1 2 3; do
  rc=0
  echo "==> running ${build_dir}/reproducer-workaround${workaround}"
  "${build_dir}/reproducer-workaround${workaround}" || rc=$?
  case "${workaround}:${rc}" in
    *:0) echo "WORKAROUND=${workaround}: passed" ;;
    [01]:1)
      echo "WORKAROUND=${workaround}: private copy reported as allocated (exit 1)"
      reproduced=1
      ;;
    [01]:2)
      echo "WORKAROUND=${workaround}: two OpenMP threads are required (exit 2)"
      exit 2
      ;;
    [01]:*)
      # Newer ifx releases may crash while freeing the bogus allocation.
      echo "WORKAROUND=${workaround}: crashed with exit code ${rc}"
      reproduced=1
      ;;
    *)
      echo "WORKAROUND=${workaround}: unexpected failure of a workaround variant (exit ${rc})"
      exit 1
      ;;
  esac
done

if [ "${reproduced}" -ne 0 ]; then
  echo 'Result: bug reproduced. A PRIVATE allocatable scalar variant failed; the workarounds passed.'
else
  echo 'Result: bug not reproduced. All variants passed.'
fi
