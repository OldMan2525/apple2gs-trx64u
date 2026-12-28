#!/usr/bin/env bash
# A 5.25" image in the simulator with the user's ROM 03: does it start, and is the boot sector in the machine's memory the one of the image? No Vivado. 15 to 30 minutes.
#   bash scripts/diskcheck.sh <image .dsk .do .po .2mg> [frames, default 1200]
set -euo pipefail
[ $# -ge 1 ] && [ -s "$1" ] || { echo "STOP: no such file: ${1:-(none given)}"; exit 1; }
IMG=$(realpath "$1"); FR=${2:-1200}; ROM=$(realpath "${ROM:-$HOME/apple2gs-roms/apple2gs.rom}"); S=$(cd "$(dirname "$0")/../cores/apple2gs/sim/sys" && pwd); O=$S/../sim_out/disk
[ -s "$ROM" ] || { echo "STOP: no ROM at $ROM"; exit 1; }
rm -rf "$O"; mkdir -p "$O"
python3 - "$IMG" "$O" <<'P'
import sys, hashlib
d = open(sys.argv[1], 'rb').read(); n = sys.argv[1].lower(); o = sys.argv[2]
print('image: %d bytes, .%s, sha1 %s, starts %s' % (len(d), n.rsplit('.', 1)[-1], hashlib.sha1(d).hexdigest()[:12], d[:8].hex(' ')))
if d[:3] == b'WOZ' or len(d) in (232960, 223440): print('NOTE: WOZ and NIB images do not run in this simulator, only on the C64U; they are not checked here'); sys.exit(0)
off = int.from_bytes(d[24:28], 'little') if d[:4] == b'2IMG' else 0
if off: print('2MG: order %d (0 DOS, 1 ProDOS, 2 nibbles), data at %d' % (int.from_bytes(d[12:16], 'little'), off))
b = d[off:]
if len(b) < 143360: print('STOP: too short for a 5.25" disk'); sys.exit(0)
open(o + '/disk.' + ('po' if n.endswith('.po') or (off and d[12] == 1) else 'dsk'), 'wb').write(b[:143360])
P
IM=$(ls "$O"/disk.* 2>/dev/null || true); [ -n "$IM" ] || exit 0
bash "$S/run.sh" build
echo "simulation started $(date +%H:%M), $FR pictures"
bash "$S/run.sh" --rom "$ROM" --speed 0 --d525 "$IM" --frames "$FR" --shot "$((FR/4)),$((FR/2)),$((FR*3/4)),$FR" --memout "$O/mem.bin" --out "$O" 2>&1 | grep -E '^[0-9]+ frames|unknown|error' || true
python3 - "$IM" "$O/mem.bin" <<'P'
import sys
s = open(sys.argv[1], 'rb').read()[:256]; m = open(sys.argv[2], 'rb').read(); a = m[0x800:0x900]
bad = [i for i in range(256) if s[i] != a[i]]
print('boot sector in memory: %s' % ('the same as on the disk' if not bad else '%d bytes differ, first at %02X' % (len(bad), bad[0])))
for q in (0x00, 0x40, 0x50, 0x60): print('08%02X disk   %s\n     memory %s' % (q, s[q:q + 16].hex(' '), a[q:q + 16].hex(' ')))
P
echo "pictures: $(cd "$O" && ls f*.png | tr '\n' ' ')in $(realpath "$O")"
