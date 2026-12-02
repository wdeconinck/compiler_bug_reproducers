#!/usr/bin/env sh

set -eu

cxx=${CXX:-nvc++}
cxx_flags=${CXXFLAGS:--O0}
build_dir="build"

cd "$(dirname "$0")"
mkdir -p "${build_dir}"
ulimit -c 0

compile_one() {
  workaround=$1
  echo "==> compiling with WORKAROUND=${workaround}"
  # shellcheck disable=SC2086
  "${cxx}" -std=c++17 ${cxx_flags} -DWORKAROUND="${workaround}" \
    main.cc callee.cc -o "${build_dir}/reproducer-workaround${workaround}"
}

compile_one 0
compile_one 1

bad_rc=0
echo "==> running ${build_dir}/reproducer-workaround0"
"${build_dir}/reproducer-workaround0" || bad_rc=$?
if [ "${bad_rc}" -ne 0 ]; then
  echo "WORKAROUND=0: failed with exit code ${bad_rc}"
else
  echo 'WORKAROUND=0: passed'
fi

echo "==> running ${build_dir}/reproducer-workaround1"
"${build_dir}/reproducer-workaround1"
echo 'WORKAROUND=1: passed'

if [ "${bad_rc}" -ne 0 ]; then
  echo 'Result: bug reproduced. The direct extern "C" call failed, but the function-pointer call passed.'
else
  echo 'Result: bug not reproduced. Both direct and workaround paths passed.'
fi
