#!/usr/bin/env sh

set -eu

fc=${FC:-nvfortran}
build_dir="build"

case "$(basename "${fc}")" in
  nvfortran|pgfortran)
    fpp_flags='-Mpreprocess'
    ;;
  gfortran|ifx|ifort|flang|ftn)
    fpp_flags='-cpp'
    ;;
  *)
    fpp_flags=''
    ;;
esac

mkdir -p "${build_dir}"

compile_one() {
  workaround=$1
  exe="${build_dir}/reproducer-workaround${workaround}"
  echo "==> compiling with WORKAROUND=${workaround}"
  # shellcheck disable=SC2086
  (
    cd "${build_dir}"
    "${fc}" ${fpp_flags} -DWORKAROUND=${workaround} ../reproducer.F90 -o "reproducer-workaround${workaround}"
  )
  echo "==> running ${exe}"
  "${exe}"
}

cd "$(dirname "$0")"

bad_rc=0
if compile_one 0; then
  echo 'WORKAROUND=0: passed'
else
  bad_rc=$?
  echo "WORKAROUND=0: failed with exit code ${bad_rc}"
fi

compile_one 1
echo 'WORKAROUND=1: passed'

if [ "${bad_rc}" -ne 0 ]; then
  echo 'Result: bug reproduced. The direct discontiguous call failed, but the explicit copy passed.'
else
  echo 'Result: bug not reproduced. Both direct and workaround paths passed.'
fi