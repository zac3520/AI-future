#!/bin/bash
# Copyright (c) 2026 zac3520.
# License: see ../LICENSE.md (custom source-available terms; Anthropic is excluded).
# Original compatibility patch script. Splash source remains under its upstream license.
set -Eeuo pipefail
EXPECTED_COMMIT="187e47e675ffcf6018ad8dbe799e12ef3d3781d3"

SPLASH_DIR="${SPLASH_DIR:-$HOME/AI/builds/splash-nemochonk-nano-pr1312}"
SOURCE="$SPLASH_DIR/runtime/model/NemoChonk.mm"

if [ ! -d "$SPLASH_DIR/.git" ]; then
  echo "ERROR: Splash Git checkout not found: $SPLASH_DIR"
  exit 1
fi
CURRENT_COMMIT="$(git -C "$SPLASH_DIR" rev-parse HEAD)"
if [ "$CURRENT_COMMIT" != "$EXPECTED_COMMIT" ]; then
  echo "ERROR: Unexpected Splash revision."
  echo "Expected: $EXPECTED_COMMIT"
  echo "Actual:   $CURRENT_COMMIT"
  exit 1
fi

if [ ! -f "$SOURCE" ]; then
  echo "ERROR: NemoChonk.mm not found: $SOURCE"
  exit 1
fi

python3 - "$SOURCE" <<'PY'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
source = path.read_text()
pattern = re.compile(
    r'(requireTensor\(file,\s*p\s*\+\s*"indexer\.proj\.weight",\s*'
    r'\{\s*WIDE_WIDTH\s*,\s*SPARSE_INDEX_HEADS\s*\},\s*\{)'
    r'([^}]+)'
    r'(\}\s*\);)',
    re.MULTILINE,
)
matches = list(pattern.finditer(source))
if len(matches) != 1:
    print(f"ERROR: expected exactly one indexer.proj.weight type check; found {len(matches)}")
    sys.exit(1)

match = matches[0]
types = match.group(2)
if "ggml::kQ8_0" in types:
    print("Q8_0 is already accepted for indexer.proj.weight; no source change needed.")
else:
    updated = types.rstrip() + ", ggml::kQ8_0"
    source = source[:match.start(2)] + updated + source[match.end(2):]
    path.write_text(source)
    print("Patched only indexer.proj.weight: Q8_0 is now accepted.")

print("The existing convertRawToBf16() path will convert this Q8_0 tensor to the BF16 engine buffer.")
PY

cd "$SPLASH_DIR"

echo
echo "===== Checking source diff ====="
git diff --check

echo
echo "===== Rebuilding Splash ====="
make -j4 all

echo
echo "===== Verifying rebuilt engine ====="
./build/splash device-check

echo
echo "SUCCESS: Q8_0 indexer projection compatibility patch compiled."
echo "Next: rerun the existing AtomicChat Nano launch script on port 9606."
echo "No model, vision projector, or MTP files were not modified."
