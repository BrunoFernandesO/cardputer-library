#!/usr/bin/env bash
# Self-test for publish.sh, on a throw-away project and library in a temp folder.
#
#   bash scripts/test.sh
#
# For each JSON tool that is installed (jq, Python) it checks that:
#   - publishing the same version twice changes nothing (idempotent);
#   - publishing a new version removes the old .bin files;
#   - projects.json lists the project once.
# When both tools are installed it also checks they write identical files.

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

# Fixture project: non-ASCII text and a backtick, to catch encoding differences.
mkdir -p "$TMP/project/docs" "$TMP/out"
cat > "$TMP/project/library.json" <<'EOF'
{
  "id": "test-project",
  "name": "Test Project",
  "tagline": "Só um teste · ação",
  "description": "A fixture.",
  "features": ["one", "two"],
  "controls": [["Menu", "`Enter` play · `` ` `` back"]],
  "screenshot": "docs/shot.png"
}
EOF
printf 'png' > "$TMP/project/docs/shot.png"
printf 'app-one' > "$TMP/out/test-project-v1.0.0-app.bin"
printf 'merged-one' > "$TMP/out/test-project-v1.0.0-merged.bin"
printf 'app-two!' > "$TMP/out/test-project-v1.1.0-app.bin"
printf 'merged-two!' > "$TMP/out/test-project-v1.1.0-merged.bin"

# One line per file with its checksum: equal output means equal trees.
snapshot() { (cd "$1" && find . -type f | LC_ALL=C sort | while read -r f; do cksum "$f"; done); }

run_tool() {
  local tool=$1 lib="$TMP/lib-$1"
  mkdir -p "$lib"
  export PUBLISH_JSON_TOOL=$tool LIBRARY_DIR=$lib
  unset PUBLISH_DATE

  bash "$SCRIPT_DIR/publish.sh" "$TMP/project" "$TMP/out" v1.0.0
  local first; first=$(snapshot "$lib")
  sleep 1   # a second later: a fresh date would differ
  bash "$SCRIPT_DIR/publish.sh" "$TMP/project" "$TMP/out" v1.0.0
  [ "$first" = "$(snapshot "$lib")" ] || fail "$tool: second publish of v1.0.0 changed the library"

  local d="$lib/firmware/test-project"
  for f in test-project-v1.0.0-app.bin test-project-v1.0.0-merged.bin screenshot.png info.json manifest.json; do
    [ -f "$d/$f" ] || fail "$tool: $f missing"
  done
  grep -q '"app_size": 7' "$d/info.json" || fail "$tool: app_size wrong"
  grep -q '"merged_size": 10' "$d/info.json" || fail "$tool: merged_size wrong"
  grep -q 'Só um teste · ação' "$d/info.json" || fail "$tool: non-ASCII text was changed"

  PUBLISH_DATE=2026-01-02T03:04:05Z bash "$SCRIPT_DIR/publish.sh" "$TMP/project" "$TMP/out" v1.1.0
  [ "$(find "$d" -name '*.bin' | wc -l | tr -d '[:space:]')" = 2 ] || fail "$tool: old .bin files were not removed"
  [ -f "$d/test-project-v1.1.0-merged.bin" ] || fail "$tool: new merged .bin missing"
  grep -q '"path": "test-project-v1.1.0-merged.bin"' "$d/manifest.json" || fail "$tool: manifest path wrong"
  [ "$(grep -c 'test-project' "$lib/projects.json")" = 1 ] || fail "$tool: projects.json should list the id once"

  echo "ok: $tool"
}

TOOLS=()
command -v jq >/dev/null 2>&1 && TOOLS+=(jq)
for candidate in python3 python; do
  if "$candidate" -c 'import json' >/dev/null 2>&1; then TOOLS+=(python); break; fi
done
[ ${#TOOLS[@]} -gt 0 ] || fail "neither jq nor Python 3 is installed"

for tool in "${TOOLS[@]}"; do run_tool "$tool"; done

# A second variant of the same project: its own metadata file, its own entry.
sed 's/"test-project"/"test-project-b"/' "$TMP/project/library.json" > "$TMP/project/variant-b.json"
printf 'app-b' > "$TMP/out/test-project-b-v1.0.0-app.bin"
printf 'merged-b' > "$TMP/out/test-project-b-v1.0.0-merged.bin"
for tool in "${TOOLS[@]}"; do
  PUBLISH_JSON_TOOL=$tool LIBRARY_DIR="$TMP/lib-$tool" LIBRARY_JSON=variant-b.json PUBLISH_DATE=2026-01-02T03:04:05Z     bash "$SCRIPT_DIR/publish.sh" "$TMP/project" "$TMP/out" v1.0.0
  [ -f "$TMP/lib-$tool/firmware/test-project-b/info.json" ] || fail "$tool: variant entry missing"
  [ -f "$TMP/lib-$tool/firmware/test-project/info.json" ] || fail "$tool: variant removed the first entry"
  [ "$(grep -c 'test-project' "$TMP/lib-$tool/projects.json")" = 2 ] || fail "$tool: projects.json should list both ids"
  echo "ok: $tool, second variant"
done

if [ ${#TOOLS[@]} -eq 2 ]; then
  diff -r "$TMP/lib-jq" "$TMP/lib-python" || fail "jq and Python wrote different files"
  echo "ok: jq and Python write identical files"
fi

echo "All publish.sh tests passed (${TOOLS[*]})."
