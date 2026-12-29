#!/usr/bin/env bash
# "Does Vivado build what the source says?" for the first moments of a start with the user's ROM 03 (black screen, 2026-12-27). On the VM:
#   bash scripts/netsim.sh             Vivado synthesis of the core alone into a netlist (about 15 minutes, no place and route), then the comparison
#   bash scripts/netsim.sh compare     the comparison again with the netlist that is there
# US=<microseconds> (default 400). Everything lands in v0310_out/net, which is not in the repository (the ROM is in there).
set -Eeuo pipefail
trap 'echo "STOP: $0 failed at line $LINENO: $BASH_COMMAND"' ERR
W=$(cd "$(dirname "$0")/.." && pwd); C=$W/cores/apple2gs; R=$C/rtl; T=${T:-$HOME/trx-apple2gs-0310}; N=$W/v0310_out/net; US=${US:-400}
ROM=${ROM:-$HOME/apple2gs-roms/apple2gs.rom}; IMG=vivado-env:2024.1; OSS=${OSS:-$HOME/tools/oss-cad-suite}
stop() { echo "STOP: $*"; exit 1; }
if [ -f "$OSS/environment" ]; then set +u; . "$OSS/environment"; set -u; fi
for x in verilator iverilog vvp g++ python3; do command -v $x >/dev/null || stop "no $x"; done
[ "$(stat -c %s "$ROM" 2>/dev/null || echo 0)" = 262144 ] || stop "no ROM 03 (262144 bytes) at $ROM"
mkdir -p "$N"
if [ "${1:-}" != compare ]; then
  [ -d "$T/cores/apple2gs" ] || stop "no $T: run scripts/v0310.sh tree first"
  diff -rq "$R" "$T/cores/apple2gs/rtl" >/dev/null || stop "the build tree has other sources: run scripts/v0310.sh tree first"
  [ -z "$(docker ps --format '{{.Image}}' | grep vivado || true)" ] || stop "another Vivado run is on (docker ps): wait for it"
  rm -rf "$N"; mkdir -p "$N"; cp "$C/sim/net/gs_clk_bb.v" "$C/sim/net/netlist.tcl" "$N/"
  cat > "$N/synth.sh" <<'S'
set -e
vivado -mode batch -nojournal -nolog -source /net/netlist.tcl > /net/synth.log 2>&1
V=${XILINX_VIVADO:-$(dirname "$(dirname "$(readlink -f "$(command -v vivado)")")")}; U=$V/data/verilog/src
[ -d "$U/unisims" ] || { echo "ERROR: no $U/unisims"; exit 1; }
mkdir -p /net/unisims; cp "$U/glbl.v" /net/
for c in $(grep -ohE '^[[:space:]]+[A-Z][A-Z0-9_]*' /net/net.v | tr -d ' \t' | sort -u); do if [ -f "$U/unisims/$c.v" ]; then cp "$U/unisims/$c.v" /net/unisims/; fi; done
S
  echo "netlist: Vivado started $(date +%H:%M), log $N/synth.log"
  docker run --rm --init --user "$(id -u):$(id -g)" -e HOME=/tmp -e NET=/net -v "$T:/w" -v "$N:/net" -w /w/host "$IMG" bash /net/synth.sh > "$N/docker.log" 2>&1 || {
    grep -hE '^ERROR' "$N/synth.log" "$N/docker.log" | head -8 || true; tail -5 "$N/docker.log"; stop "the netlist was not made"; }
  echo "netlist: OK, $(ls "$N/unisims" | wc -l) kinds of cells"
  # what Vivado says about latches, several drivers, undriven nets, set and reset together
  grep -hE 'CRITICAL|Synth 8-(327|3352|6859|3848|5788|7137|6841|7186|5856|4767|6430)\b' "$N/synth.log" | cut -c1-190 | awk '!s[$0]++' | head -25 || true
fi
[ -s "$N/net.v" ] || stop "no netlist: run without 'compare' first"
mkdir -p "$N/rtl" "$N/gate"
python3 - "$ROM" "$N/rtl/rom.hex" <<'P'
import sys
open(sys.argv[2], 'w').write('\n'.join('%02x' % b for b in open(sys.argv[1], 'rb').read()) + '\n')
P
cp "$N/rtl/rom.hex" "$N/gate/rom.hex"; mkdir -p "$N/rtl/rtl"; ln -sfn "$R/rom" "$N/rtl/rtl/roms"; cp "$R/rom/chr_kegs.mem" "$N/rtl/chr.mem"
. "$C/sim/files.sh"; SRC=$(for f in $GS_SRC; do case $f in */gs_clk.v) ;; *) echo "$f";; esac; done)
UW=-Wno-USEBEFOREDECL; case $(verilator --lint-only $UW "$R/trx/gs_lpf.v" 2>&1 || true) in *"nknown warning"*) UW=;; esac
cd "$N/rtl"
verilator --binary --timing -j 2 -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN $UW -sv -I"$R/src" -I"$R/trx" \
  --top-module tb_start --Mdir obj "$C/sim/net/tb_start.v" $SRC > build.log 2>&1 || { grep rror build.log | head -5; stop "the source did not build (whole log $N/rtl/build.log)"; }
./obj/Vtb_start +us="$US" | grep addresses | tail -1 | sed 's/^/source:  /'
cd "$N/gate"
# Vivado writes the black box as an empty module of its own: the bench's gs_clk takes its place
python3 - ../net.v net.v <<'P'
import re, sys
t = open(sys.argv[1]).read()
t, n = re.subn(r'(?ms)^(?:\(\*[^\n]*\*\)[ \t]*\n?)*[ \t]*module gs_clk\b.*?^[ \t]*endmodule[^\n]*\n', '', t)
open(sys.argv[2], 'w').write(t)
P
LIB=(-s glbl -y ../unisims ../glbl.v); [ -f ../glbl.v ] || LIB=()
iverilog -g2012 -s tb_start "${LIB[@]}" -o s.vvp "$C/sim/net/tb_start.v" net.v > build.log 2>&1 || { grep -v warning build.log | head -8; stop "the netlist did not compile (whole log $N/gate/build.log)"; }
echo "netlist: simulation started $(date +%H:%M)"
vvp s.vvp +us="$US" > sim.log 2>&1 || true
grep addresses sim.log | tail -1 | sed 's/^/netlist: /' || { tail -5 sim.log; stop "the netlist simulation did not run"; }
trap - ERR
python3 - "$N" <<'P'
import sys
n = sys.argv[1]
def rd(k, f): return [l.split() for l in open('%s/%s/%s' % (n, k, f))]
a, b = rd('rtl', 'addr.log'), rd('gate', 'addr.log')
m = min(len(a), len(b)); d = next((i for i in range(m) if a[i][0] != b[i][0]), None)
if m < 50: print('RESULT: too few addresses (%d, %d)' % (len(a), len(b)))
elif d is None and abs(len(a) - len(b)) > 20 + m // 10: print('RESULT: the same %d addresses, then one of them stops (source %d, netlist %d); last: %s' % (m, len(a), len(b), ' '.join(v[0] for v in (a if len(a) < len(b) else b)[-12:])))
elif d is None: print('RESULT: the same %d addresses' % m)
else:
    print('RESULT: first difference at address %d of %d (%s us)' % (d, m, b[d][1]))
    for k, x in (('source ', a), ('netlist', b)): print(k, ' '.join(v[0] for v in x[max(0, d - 24):d]), '|', ' '.join(v[0] for v in x[d:d + 16]))
same = d is None
x, y = rd('rtl', 'ddr.log'), rd('gate', 'ddr.log')
m = min(len(x), len(y)); d = next((i for i in range(m) if x[i] != y[i]), None)
print('memory:', 'the same %d transfers' % m if d is None else 'first difference at transfer %d of %d' % (d, m))
if d is not None:
    for i in range(max(0, d - 2), min(m, d + 3)): print('  source ', *x[i]); print('  netlist', *y[i])
sys.exit(0 if same and len(a) > 50 and abs(len(a) - len(b)) <= 20 + len(a) // 10 else 3)
P
