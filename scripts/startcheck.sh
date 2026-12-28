#!/usr/bin/env bash
# The user's ROM 03 through the simulator in the ways a start can go wrong on the board (black screen, 2026-12-27). No Vivado. About 5 minutes, first run a few more.
#   bash scripts/startcheck.sh [~/apple2gs-roms/apple2gs.rom]
set -euo pipefail
ROM=$(realpath "${1:-$HOME/apple2gs-roms/apple2gs.rom}"); S=$(cd "$(dirname "$0")/../cores/apple2gs/sim/sys" && pwd); O=$S/../sim_out/start
[ -s "$ROM" ] || { echo "STOP: no ROM at $ROM"; exit 1; }
bash "$S/run.sh" build
one() { local n=$1; shift; mkdir -p "$O/$n"; echo "== $n"; bash "$S/run.sh" --rom "$ROM" --speed 0 --frames 40 --trace "$@" --out "$O/$n" 2>&1 | grep -E '^[0-9]+ frames|^stack|STOP' | cut -c1-150 || true; }
one new-order
one old-order --oldorder
one reset-5ms --reset-at 5
one reset-50ms --reset-at 50
one reset-150ms --reset-at 150
sed -n 1,14p "$O/new-order/trace.txt"
