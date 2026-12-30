#!/usr/bin/env bash
# The application's own tests on this machine: bash app/tests/run.sh <unpacked trx64-sdk-0.10.0>
set -euo pipefail
S=${1:?the unpacked SDK}; H=$(cd "$(dirname "$0")" && pwd); O=$(mktemp -d); trap 'rm -rf "$O"' EXIT
for t in gcr floppy hdfs; do
  src="$H/../lib/gs_$t.cc"; [ $t != floppy ] || src="$src $H/../lib/gs_gcr.cc"
  g++ -g -O1 -fsanitize=address,undefined -Wall -Wno-misleading-indentation -I"$H/../lib" -I"$S/include" -o "$O/$t" "$H/test_gs_$t.cc" $src; "$O/$t"
done
