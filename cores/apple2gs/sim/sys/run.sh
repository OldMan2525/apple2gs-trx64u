#!/usr/bin/env bash
# The system bench (verilator 5, cc65, zlib). Without arguments: builds the test ROM, runs the machine at 2.8 and 14.3 MHz and checks every result; pictures in ../sim_out/sys.
#   bash sim/sys/run.sh                                         the checks
#   bash sim/sys/run.sh --rom ROM03.bin --frames 300 --shot 60,120,300 [--hd x.hdv] [--d35 x.po] [--d525 x.dsk] [--speed 4]    your own ROM (never put it into the repository)
set -euo pipefail
H=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); R=$(cd "$H/../../rtl" && pwd); L=$(cd "$H/../../app/lib" && pwd); O=$H/../sim_out/sys; mkdir -p "$O/work/rtl"
. "$H/../files.sh"
stop() { echo "STOP: $*" >&2; exit 1; }
# the VM has Verilator in the OSS CAD Suite only
OSS=${OSS:-$HOME/tools/oss-cad-suite}
if ! command -v verilator >/dev/null 2>&1 && [ -f "$OSS/environment" ]; then set +u; . "$OSS/environment"; set -u; fi
command -v verilator >/dev/null 2>&1 || stop "no verilator: neither on the PATH nor in $OSS (sudo apt install verilator, version 5 or newer)"
command -v g++ >/dev/null 2>&1 || stop "no g++ (sudo apt install build-essential)"
ln -sfn "$R/rom" "$O/work/rtl/roms"; cp "$R/rom/chr_kegs.mem" "$O/work/chr.mem"
SRC=$(for f in $GS_SRC; do case $f in */gs_clk.v) ;; *) echo "$f";; esac; done)
newest=$(ls -t $SRC "$R"/trx/*.vh "$H"/sim_main.cpp "$H"/sim_top.v "$L"/gs_gcr.* "$H/gs_trace.h" | head -1)
if [ ! -x "$O/obj/Vsim_top" ] || [ "$newest" -nt "$O/obj/Vsim_top" ]; then
  W=-Wno-USEBEFOREDECL; case $(verilator --lint-only $W "$R/trx/gs_lpf.v" 2>&1 || true) in *"nknown warning"*) W=;; esac          # an error from 5.05x on, unknown to older ones
  echo "building the simulator (a few minutes, only the first time): $(verilator --version | cut -d' ' -f1-2)"
  rm -f "$O"/obj/*.d                                       # a source that has moved leaves a rule make cannot satisfy
  verilator --cc --exe --build -j 2 -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN $W -sv -DGS_SIM -I"$R/src" -I"$R/trx" --top-module sim_top \
    -CFLAGS "-O3 -march=native -I$L -I$H" -LDFLAGS -lz --Mdir "$O/obj" "$H/sim_top.v" $SRC "$H/sim_main.cpp" "$L/gs_gcr.cc" > "$O/build.log" 2>&1 || { grep -E "rror|not found" "$O/build.log" | head -20 || true; tail -5 "$O/build.log"; stop "the simulator did not build (whole log: $O/build.log)"; }
fi
[ "${1:-}" = build ] && exit 0
cd "$O/work"
if [ $# -gt 0 ] && [ "$1" != build ]; then a=(); for x in "$@"; do [ -e "$OLDPWD/$x" ] && x="$OLDPWD/$x"; a+=("$x"); done; exec "$O/obj/Vsim_top" --out "$O" "${a[@]}"; fi
command -v ca65 >/dev/null 2>&1 || stop "no ca65 (sudo apt install cc65)"
ca65 -o tr.o "$H/testrom.s" 2>/dev/null; ld65 -C "$H/testrom.cfg" -o test.rom tr.o
for s in 0 4; do echo "=== speed $s"; mkdir -p "$O/s$s"; "$O/obj/Vsim_top" --rom test.rom --check --speed $s --frames 190 --shot 40,50,60,70,80,90,100,110,189 --out "$O/s$s" --wav "$O/s$s/a.wav" --type '130:hello "IIgs"'; done
