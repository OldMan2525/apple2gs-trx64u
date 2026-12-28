#!/usr/bin/env bash
# The Apple IIgs core on MultiCore v0.3.8 / SDK 0.8.1, in a build tree of its own (~/trx-apple2gs; no other core's tree is touched). Run on the VM.
#   bash scripts/vm.sh check    tree, then the core alone through Vivado (about 15 minutes): size and timing. Do this first.
#   bash scripts/vm.sh all      tree, build, pack (45 to 90 minutes)
#   bash scripts/vm.sh tree     v0.3.8 + cores/apple2gs of this repository, one commit
#   bash scripts/vm.sh build    build_core.sh (the bitstream; its own pack uses the shared app and may stop: ignored, `pack` makes the real .cor)
#   bash scripts/vm.sh pack     the core's app from the published SDK 0.8.1 + this build's bitstream -> ~/trx64-artifacts/apple2gs-<commit>.cor
# One Vivado run at a time: it refuses to start beside another. Every step stops with "STOP:" and the reason. Safe to run again.
set -Eeuo pipefail
trap 'echo "STOP: $0 failed at line $LINENO: $BASH_COMMAND"' ERR
ID=apple2gs; W=$(cd "$(dirname "$0")/.." && pwd); T=${T:-$HOME/trx-$ID}; TAG=v0.3.8; BR=$ID-0.3.8
UP=${UP:-git@github.com:Jondalar/TRX64U-MultiCore.git}
SDK=trx64-sdk-0.8.1.tar.gz; SHA=09ff85c0be14dd9e28fa8b24c711fdab8380f5cd451c4cdab558064d2a0897d0
OUT=$W/vm_out; ART=${ART:-$HOME/trx64-artifacts}; mkdir -p "$OUT"
stop() { echo "STOP: $*"; exit 1; }
g() { git -c user.name=OldMan2525 -c user.email=81668787+OldMan2525@users.noreply.github.com "$@"; }
novivado() { [ -z "$(docker ps --format '{{.Image}}' | grep vivado || true)" ] || stop "another Vivado run is on (docker ps): wait for it"; }
clean() { cd "$T" || stop "no $T: run tree first"; [ "$(git branch --show-current)" = "$BR" ] && [ -d "cores/$ID" ] && [ -z "$(git status --short)" ] || stop "$T is not clean on $BR: run tree first"; }

tree() {
  [ -z "$(git -C "$W" status --short cores)" ] || stop "uncommitted changes in $W/cores"
  [ -d "$T/.git" ] || git -c advice.detachedHead=false clone -q --branch "$TAG" "$UP" "$T" || stop "clone of $UP"
  cd "$T" || stop "no $T"
  [ -z "$(git status --short)" ] || stop "$T has uncommitted changes (git -C $T status --short)"
  if git rev-parse -q --verify "refs/heads/$BR" >/dev/null; then git checkout -q "$BR"; else git checkout -q -b "$BR" "$TAG"; fi
  rm -rf "cores/$ID"; mkdir -p "cores/$ID"
  git -C "$W" archive HEAD "cores/$ID" | tar x --exclude="cores/$ID/sim" --exclude="cores/$ID/docs"
  [ -z "$(git status --short --ignored "cores/$ID" | grep '^!!')" ] || stop ".gitignore hides a file of cores/$ID"
  python3 tools/toml_a_list.py check "$ID" | tail -1; python3 tools/core_toml.py --check | tail -1
  git add -A "cores/$ID"
  git diff --cached --quiet || g commit -q -m "$ID: large core on MultiCore 0.3.8 (work repo $(git -C "$W" rev-parse --short HEAD))"
  echo "tree: OK $(git log --oneline -1)"
}
check() {
  clean; novivado; rm -rf "$T/$ID-synth-out"
  docker run --rm --init --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$T:/w" -w /w/host vivado-env:2024.1 vivado -mode batch -nojournal -nolog -source ../cores/$ID/synth_check.tcl > "$OUT/check.log" 2>&1 || true
  cp "$T/$ID-synth-out"/*.rpt "$OUT/" 2>/dev/null || true; rm -rf "$T/$ID-synth-out"
  grep -E '^=== |^ERROR|CRITICAL WARNING' "$OUT/check.log" | awk '!s[$0]++' | head -60 || true
  grep -q '^=== .*Slice LUTs' "$OUT/check.log" || { tail -15 "$OUT/check.log"; stop "the check did not finish"; }
  echo "check: OK (whole log $OUT/check.log, hierarchy $OUT/util.rpt)"
}
build() {
  clean; novivado
  export PATH="$HOME/bin:$PATH"; command -v build_core.sh >/dev/null || stop "no build_core.sh in ~/bin"
  date +%s > "$OUT/build.start"
  echo "build: started $(date +%H:%M), log $OUT/build.log"
  TRX_REPO="$T" build_core.sh "$ID" > "$OUT/build.log" 2>&1 || true
  grep -nE 'mono cache|WNS|timing failed|no bitstream|=== impl' "$OUT/build.log" | tail -8 || true
  grep -qE 'mono cache hit|WNS' "$OUT/build.log" || { grep -E '^ERROR' "$OUT/build.log" | head -5; tail -15 "$OUT/build.log"; stop "no bitstream was made"; }
  ! grep -q 'timing failed' "$OUT/build.log" || stop "timing failed: keep $OUT/build.log"
  # a file Vivado could not read or a dropped constraint gives only a warning, and a wrong core
  if grep -nE 'CRITICAL WARNING.*(Synth 8-4445|Synth 8-2898|Designutils 20-1307|could not open|cannot open)' "$OUT/build.log" | head -5 | grep .; then stop "Vivado skipped a file or a constraint"; fi
  echo "build: OK"
}
pack() {
  clean
  local BIT=${BIT:-/srv/trx64-build/cache/multicore/runs/local/large-$ID/${ID}_mono.bit} C; C=$(git rev-parse --short=8 HEAD)
  [ -s "$BIT" ] || stop "no bitstream at $BIT: run build first"
  grep -q 'mono cache hit' "$OUT/build.log" 2>/dev/null || [ "$(stat -c %Y "$BIT")" -ge "$(cat "$OUT/build.start" 2>/dev/null || echo 9999999999)" ] || stop "the bitstream is older than this build: run build again"
  mkdir -p "$HOME/trx64-sdk" "$ART"; rm -rf "$OUT/app" "$OUT/cor"; mkdir -p "$OUT/app" "$OUT/cor"
  [ -s "$HOME/trx64-sdk/$SDK" ] || curl -fsSL -o "$HOME/trx64-sdk/$SDK" "https://github.com/trx64-mc/sdk-foundation/releases/download/sdk-0.8.1/$SDK"
  echo "$SHA  $HOME/trx64-sdk/$SDK" | sha256sum -c --quiet || stop "the SDK file is not sdk-0.8.1's (delete $HOME/trx64-sdk/$SDK)"
  docker run --rm --init --entrypoint /bin/bash --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$T:/w" -v "$HOME/trx64-sdk:/sdk:ro" -v "$OUT/app:/out" -w /w 1541u-build:latest \
    -c "RV_PREFIX=riscv32-unknown-elf- bash tools/sdk_core_app.sh /sdk/$SDK $ID /out" > "$OUT/link.log" 2>&1 || { tail -20 "$OUT/link.log"; stop "the app does not link"; }
  grep -q 'sdk_core_app: ok' "$OUT/link.log" || { tail -20 "$OUT/link.log"; stop "the app does not link"; }
  mget() { TRX_CORE_DESC="$T/cores/$ID/mono/core.toml" python3 tools/core_toml.py get "$ID" "$1"; }
  bash tools/pack_large_cor.sh --id "$ID" --name "$(mget name)" --version "$(mget version)" --bit "$BIT" --app-bin "$OUT/app/$ID.app" --heap 0 \
    --sizes "cores/$ID/app/sdk.toml" --bit-commit "$C" --app-commit "$C" --out "$OUT/cor" > "$OUT/pack.log" 2>&1 || { tail -20 "$OUT/pack.log"; stop "the packer stopped"; }
  cp "$OUT/cor/$ID.cor" "$ART/$ID-$C.cor"; ls -l "$ART/$ID-$C.cor" | awk '{print $5, $9}'; sha256sum "$ART/$ID-$C.cor"
  echo "pack: OK"
}
case "${1:-}" in tree|build|pack) "$1" ;; check) tree; check ;; all) tree; build; pack ;; *) sed -n '2,8p' "$0"; exit 2 ;; esac
