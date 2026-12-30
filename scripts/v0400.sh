#!/usr/bin/env bash
# The Apple IIgs core on MultiCore v0.4.0 / SDK 0.10.0 for both FPGAs, in a build tree of its own (~/trx-apple2gs-040; no other core's tree is touched).
#   bash scripts/v0400.sh all      tree, app, build, pack (one Vivado run at a time: it refuses to start beside another)
#   bash scripts/v0400.sh tree     v0.4.0 + this repository's committed cores/apple2gs, registered and checked; one commit
#   bash scripts/v0400.sh app      the core's app from the published SDK 0.10.0 (the same for both FPGAs)
#   bash scripts/v0400.sh build    the XC7A100T's bitstream (Vivado); the XC7A50T's is the tested one of the release below (its gateware is unchanged, and that is checked)
#   bash scripts/v0400.sh pack     ~/trx64-artifacts/apple2gs-<commit>.cor and apple2gs_100T-<commit>.cor
#   bash scripts/v0400.sh check    not needed for a build: tree, then the core alone through Vivado (about 15 minutes, XC7A50T): size and timing
# Every step stops with "STOP:" and the reason. Safe to run again. scripts/both.sh has the steps every core shares.
set -euo pipefail
ID=apple2gs; REPO=apple2gs-trx64u
W=$(cd "$(dirname "$0")/.." && pwd); T=${T:-$HOME/trx-$ID-040}; TAG=v0.4.0; BR=$ID-0.4.0
UP=${UP:-git@github.com:Jondalar/TRX64U-MultiCore.git}
REL50=v0.3.10; COM50=b2be3fa2; COR50=8b7a1ae4a7e5656c27b02725d151da268afb3f7acbb4527345c0a70058d38331; GW50=a338f61a35fc273e
source "$W/scripts/both.sh"

tree() {
  [ -z "$(git -C "$W" status --short)" ] || stop "$W has uncommitted changes (git -C $W status --short)"
  [ -d "$T/.git" ] || git -c advice.detachedHead=false clone -q --branch "$TAG" "$UP" "$T" || stop "clone of $UP"
  cd "$T" || stop "no $T"
  local t; for t in "$TAG" v0.3.7; do git rev-parse -q --verify "refs/tags/$t" >/dev/null || git fetch -q "$UP" "refs/tags/$t:refs/tags/$t" || stop "tag $t"; done
  [ -z "$(git status --short)" ] || stop "$T has uncommitted changes (git -C $T status --short)"
  if git rev-parse -q --verify "refs/heads/$BR" >/dev/null; then git checkout -q "$BR"; else git checkout -q -b "$BR" "$TAG"; fi
  [ "$(git merge-base HEAD "$TAG")" = "$(git rev-parse "$TAG^{commit}")" ] || stop "$BR is not based on $TAG"
  rm -rf "cores/$ID"; git -C "$W" archive HEAD "cores/$ID" | tar -x --exclude="cores/$ID/sim" || stop "cores/$ID of $W"
  # the host copy, layer 2 and the flat build are the SNES core's of v0.3.7 + the known edits
  local ref; ref=$(mktemp -d); git archive v0.3.7 cores/snes cores/common cores/c64scpu/mono/stubs | tar -x -C "$ref"
  python3 -I "cores/$ID/tools/gen_mono.py" --check --ref "$ref" --boot "$T" || { rm -rf "$ref"; stop "mono/ is not the SNES copy of v0.3.7 + the known edits"; }; rm -rf "$ref"
  python3 -I "cores/$ID/tools/gen_desc.py" --check || stop "desc.toml"
  python3 -I "cores/$ID/tools/gen_toml_a.py" --check || stop "gateware.toml"
  [ "$(git hash-object "cores/$ID/mono/host/bootrom_pkg.vhd")" = 886c4cff075681ba3df1a55db1cf78de51772815 ] || stop "wrong boot ROM in mono/host"
  grep -qx "cores/$ID" host/layers.txt || sed -i "s|^cores/diag\$|&\ncores/$ID|" host/layers.txt   # every file of cores/ is in one section (ci/layers_check.sh)
  [ -z "$(git status --short --ignored "cores/$ID" | grep '^!!')" ] || stop ".gitignore of $T hides a file of cores/$ID"
  git add -A "cores/$ID" host/layers.txt
  [ -z "$(git status --porcelain | grep -v '^[AMDR]  ' || true)" ] || stop "unexpected changes in $T (git -C $T status --short)"
  python3 tools/core_toml.py --check || stop "core_toml.py --check"
  python3 tools/toml_a_list.py check "$ID" || stop "toml_a_list.py check $ID"
  python3 tools/check_core_id.py || stop "check_core_id.py"
  bash ci/layers_check.sh || stop "layers_check.sh"
  git diff --cached --quiet || g commit -q -m "$ID: large core on MultiCore 0.4.0 (work repo $(git -C "$W" rev-parse --short HEAD))"
  echo "tree: OK $(git log --oneline -1)"
}
check() {
  cd "$T" || stop "no $T: run tree first"
  local dps; dps=$(docker ps --format '{{.Image}}') || stop "docker ps failed: cannot tell whether another Vivado run is on"
  ! grep -q vivado <<<"$dps" || stop "another Vivado run is on (docker ps): wait for it"
  rm -rf "$T/$ID-synth-out"
  docker run --rm --init --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$T:/w" -w /w/host vivado-env:2024.1 vivado -mode batch -nojournal -nolog -source ../cores/$ID/synth_check.tcl > "$OUT/check.log" 2>&1 || true
  cp "$T/$ID-synth-out"/*.rpt "$OUT/" 2>/dev/null || true; rm -rf "$T/$ID-synth-out"
  grep -E '^=== |^ERROR|CRITICAL WARNING' "$OUT/check.log" | awk '!s[$0]++' | head -60 || true
  grep -q '^=== .*Slice LUTs' "$OUT/check.log" || { tail -15 "$OUT/check.log"; stop "the check did not finish"; }
  echo "check: OK (whole log $OUT/check.log, hierarchy $OUT/util.rpt)"
}
if [ "${1:-}" = check ]; then tree; check; else main "$@"; fi
