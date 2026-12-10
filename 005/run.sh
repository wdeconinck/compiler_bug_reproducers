#!/usr/bin/env sh

set -eu

fc=${FC:-nvfortran}
fflags=${FFLAGS:--O0}
openmp_flags=${OPENMP_FLAGS:--mp}
build_dir="build"

cd "$(dirname "$0")"
mkdir -p "${build_dir}"
ulimit -c 0

compile_one() {
  workaround=$1
  echo "==> compiling with WORKAROUND=${workaround}"
  (
    cd "${build_dir}"
    # shellcheck disable=SC2086
    "${fc}" ${fflags} ${openmp_flags} -DWORKAROUND="${workaround}" \
      ../main.F90 -o "reproducer-workaround${workaround}"
  )
}

compile_one 0
compile_one 1
compile_one 3
compile_one 4

bad_rc=0
echo "==> running ${build_dir}/reproducer-workaround0"
"${build_dir}/reproducer-workaround0" || bad_rc=$?
if [ "${bad_rc}" -ne 0 ] && [ "${bad_rc}" -ne 1 ]; then
  echo "WORKAROUND=0: unexpected failure with exit code ${bad_rc}"
  exit "${bad_rc}"
fi
if [ "${bad_rc}" -ne 0 ]; then
  echo "WORKAROUND=0: failed with exit code ${bad_rc}"
else
  echo 'WORKAROUND=0: passed'
fi

echo "==> running ${build_dir}/reproducer-workaround1"
"${build_dir}/reproducer-workaround1"
echo 'WORKAROUND=1: passed'

candidate_failed=0
for workaround in 3 4; do
  candidate_rc=0
  echo "==> running ${build_dir}/reproducer-workaround${workaround}"
  "${build_dir}/reproducer-workaround${workaround}" || candidate_rc=$?
  case "${candidate_rc}" in
    0) echo "WORKAROUND=${workaround}: passed" ;;
    1)
      echo "WORKAROUND=${workaround}: runtime initialization failure (exit 1)"
      candidate_failed=1
      ;;
    *)
      echo "WORKAROUND=${workaround}: unexpected failure with exit code ${candidate_rc}"
      exit "${candidate_rc}"
      ;;
  esac
done

if [ "${bad_rc}" -ne 0 ] || [ "${candidate_failed}" -ne 0 ]; then
  echo 'Result: bug reproduced. A PRIVATE-array variant failed, but the procedure-local array passed.'
else
  echo 'Result: bug not reproduced. All compiled variants passed.'
fi
