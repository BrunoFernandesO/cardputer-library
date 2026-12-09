#!/usr/bin/env bash
# Publish one project's firmware into this library.
#
#   scripts/publish.sh <project-checkout-dir> <out-dir> <version>
#
#   <project-checkout-dir>  the project repo; must hold library.json (or the file
#                           named by LIBRARY_JSON)
#   <out-dir>               holds <id>-<version>-app.bin and <id>-<version>-merged.bin
#   <version>               the release tag, e.g. v1.0.0
#
# Writes firmware/<id>/ (the two .bin files, screenshot.png, info.json,
# manifest.json) and appends <id> to projects.json if it is not there yet.
# Only the latest version is kept: older .bin files in firmware/<id>/ are deleted.
#
# JSON is handled by jq when it is installed (GitHub's runners), otherwise by
# Python 3 (a Windows PC with Git Bash). Both write the same bytes.
#
# Environment (all optional):
#   LIBRARY_JSON       metadata file, relative to the project dir. Default: library.json.
#                      A project with several firmware variants has one file per variant.
#   PUBLISH_DATE       release date to record (UTC, ISO 8601). Default: now, or the
#                      date already recorded when the same version is published again.
#   PUBLISH_JSON_TOOL  "jq" or "python", to force one of them.
#   LIBRARY_DIR        library checkout to write into. Default: the one holding this script.

set -euo pipefail

die() { echo "publish.sh: $*" >&2; exit 1; }

[ $# -eq 3 ] || die "usage: scripts/publish.sh <project-checkout-dir> <out-dir> <version>"
PROJECT_DIR=$1
OUT_DIR=$2
VERSION=$3

LIB_DIR=${LIBRARY_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
META="$PROJECT_DIR/${LIBRARY_JSON:-library.json}"
[ -f "$META" ] || die "no ${LIBRARY_JSON:-library.json} in $PROJECT_DIR"

# ---- JSON helpers: jq or Python ------------------------------------------------

TOOL=${PUBLISH_JSON_TOOL:-}
if [ -z "$TOOL" ]; then
  if command -v jq >/dev/null 2>&1; then TOOL=jq; else TOOL=python; fi
fi

PY=
if [ "$TOOL" = python ]; then
  # On Windows "python3" can be a Store stub that exists but does not run: test it.
  for candidate in python3 python; do
    if "$candidate" -c 'import json' >/dev/null 2>&1; then PY=$candidate; break; fi
  done
  [ -n "$PY" ] || die "needs jq or Python 3"
elif [ "$TOOL" != jq ]; then
  die "PUBLISH_JSON_TOOL must be jq or python"
fi

# Output is written as bytes with "\n" endings, so Windows Python matches jq.
PY_CODE='
import json, sys

def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)

def save(path, data):
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")

cmd, a = sys.argv[1], sys.argv[2:]
if cmd == "get":
    value = load(a[0]).get(a[1])
    if value is not None and value is not False:
        sys.stdout.buffer.write((str(value) + "\n").encode("utf-8"))
elif cmd == "info":
    data = load(a[0])
    data.update(version=a[2], date=a[3], app_bin=a[4], merged_bin=a[5],
                app_size=int(a[6]), merged_size=int(a[7]))
    save(a[1], data)
elif cmd == "manifest":
    save(a[0], {
        "name": a[1],
        "version": a[2],
        "new_install_prompt_erase": True,
        "builds": [{"chipFamily": "ESP32-S3", "parts": [{"path": a[3], "offset": 0}]}],
    })
elif cmd == "add-id":
    ids = load(a[0])
    if a[1] not in ids:
        ids.append(a[1])
    save(a[0], ids)
'

# json_get <file> <key>: prints a top-level value, or nothing if absent.
json_get() {
  if [ "$TOOL" = jq ]; then
    jq -r --arg k "$2" '.[$k] // empty' "$1"
  else
    "$PY" -c "$PY_CODE" get "$1" "$2"
  fi
}

# ---- Read and check the inputs -------------------------------------------------

ID=$(json_get "$META" id)
NAME=$(json_get "$META" name)
SHOT=$(json_get "$META" screenshot)

[[ $ID =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "library.json: \"id\" must be lower-case letters, digits and dashes (got '$ID')"
[[ $VERSION =~ ^v[0-9A-Za-z][0-9A-Za-z._-]*$ ]] || die "version must look like v1.0.0 (got '$VERSION')"
[ -n "$NAME" ] || die "library.json: \"name\" is missing"

APP="$ID-$VERSION-app.bin"
MERGED="$ID-$VERSION-merged.bin"
[ -f "$OUT_DIR/$APP" ] || die "missing $OUT_DIR/$APP"
[ -f "$OUT_DIR/$MERGED" ] || die "missing $OUT_DIR/$MERGED"

if [ -n "$SHOT" ]; then
  case "$SHOT" in /*|*..*) die "library.json: \"screenshot\" must be a path inside the project" ;; esac
  [ -f "$PROJECT_DIR/$SHOT" ] || die "library.json: screenshot '$SHOT' not found in the project"
fi

DEST="$LIB_DIR/firmware/$ID"
PROJECTS="$LIB_DIR/projects.json"
mkdir -p "$DEST"

# ---- Date: keep the recorded one when the same build is published again --------

if [ -n "${PUBLISH_DATE:-}" ]; then
  DATE=$PUBLISH_DATE
elif [ -f "$DEST/info.json" ] \
  && [ "$(json_get "$DEST/info.json" version)" = "$VERSION" ] \
  && cmp -s "$OUT_DIR/$APP" "$DEST/$APP" \
  && cmp -s "$OUT_DIR/$MERGED" "$DEST/$MERGED"; then
  DATE=$(json_get "$DEST/info.json" date)
else
  DATE=$(date -u +%Y-%m-%dT%H:%M:%SZ)
fi

# ---- Files ---------------------------------------------------------------------

find "$DEST" -maxdepth 1 -type f -name '*.bin' -delete
cp "$OUT_DIR/$APP" "$DEST/$APP"
cp "$OUT_DIR/$MERGED" "$DEST/$MERGED"

if [ -n "$SHOT" ]; then
  cp "$PROJECT_DIR/$SHOT" "$DEST/screenshot.png"
else
  rm -f "$DEST/screenshot.png"
fi

APP_SIZE=$(wc -c < "$DEST/$APP" | tr -d '[:space:]')
MERGED_SIZE=$(wc -c < "$DEST/$MERGED" | tr -d '[:space:]')

[ -f "$PROJECTS" ] || printf '[]\n' > "$PROJECTS"

if [ "$TOOL" = jq ]; then
  jq --arg version "$VERSION" --arg date "$DATE" \
     --arg app_bin "$APP" --arg merged_bin "$MERGED" \
     --argjson app_size "$APP_SIZE" --argjson merged_size "$MERGED_SIZE" \
     '. + {version: $version, date: $date, app_bin: $app_bin, merged_bin: $merged_bin,
           app_size: $app_size, merged_size: $merged_size}' \
     "$META" > "$DEST/info.json"

  jq -n --arg name "$NAME" --arg version "$VERSION" --arg path "$MERGED" \
     '{name: $name, version: $version, new_install_prompt_erase: true,
       builds: [{chipFamily: "ESP32-S3", parts: [{path: $path, offset: 0}]}]}' \
     > "$DEST/manifest.json"

  jq --arg id "$ID" 'if any(.[]; . == $id) then . else . + [$id] end' \
     "$PROJECTS" > "$PROJECTS.tmp"
  mv "$PROJECTS.tmp" "$PROJECTS"
else
  "$PY" -c "$PY_CODE" info "$META" "$DEST/info.json" "$VERSION" "$DATE" \
        "$APP" "$MERGED" "$APP_SIZE" "$MERGED_SIZE"
  "$PY" -c "$PY_CODE" manifest "$DEST/manifest.json" "$NAME" "$VERSION" "$MERGED"
  "$PY" -c "$PY_CODE" add-id "$PROJECTS" "$ID"
fi

echo "Published $ID $VERSION ($DATE): app $APP_SIZE bytes, merged $MERGED_SIZE bytes ($TOOL)"
