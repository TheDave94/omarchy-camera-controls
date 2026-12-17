#!/bin/sh
# verify.sh - local verification for the omarchy-camera-controls plugin (POSIX sh).
set -eu
export LC_ALL=C

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

python3 -m unittest discover -s tests -p 'test_*.py'

if command -v node >/dev/null 2>&1; then
    node tests/test_store.js
fi

python3 - <<'PY'
import json
with open("manifest.json", "r", encoding="utf-8") as fh:
    manifest = json.load(fh)
assert manifest.get("schemaVersion") == 1, "manifest schemaVersion must be 1"
assert manifest.get("id") == "io.github.thedave94.camera-controls", "unexpected plugin id"
assert "bar-widget" in manifest.get("kinds", []), "bar-widget kind missing"
entry = manifest.get("entryPoints", {}).get("barWidget")
assert entry and __import__("os").path.isfile(entry), "barWidget entry point missing"
print("manifest ok")
PY

if command -v omarchy-plugin-validate >/dev/null 2>&1; then
    omarchy-plugin-validate "$ROOT"
fi
