#!/bin/bash
# Copyright (c) 2026 zac3520.
# License: see ../LICENSE.md (custom source-available terms; Anthropic is excluded).
# Original launcher. Model weights and upstream Splash are not redistributed here.
set -Eeuo pipefail

SPLASH_DIR="${SPLASH_DIR:-$HOME/AI/builds/splash-nemochonk-nano-pr1312}"
MODEL_ROOT="${MODEL_ROOT:-$HOME/AI/huggingface/GGUF-Models/NemoChonk-Nano-AtomicChat-MXFP4-Full}"
TARGET_DIR="${TARGET_DIR:-$MODEL_ROOT/NemoChonk-Nano-95B-A7B-Preview-Uncensored-MXFP4_MOE}"
MMPROJ_SOURCE="${MMPROJ_SOURCE:-$MODEL_ROOT/mmproj-NemoChonk-Nano-95B-A7B-Preview-BF16.gguf}"
MTP_SOURCE="${MTP_SOURCE:-$MODEL_ROOT/mtp-NemoChonk-Nano-95B-A7B-Preview-BF16.gguf}"
STAGE="${STAGE:-$HOME/AI/tmp/Splash-AtomicChat-NemoChonk-Nano}"
PORT="${PORT:-9606}"
MAX_CONTEXT="${MAX_CONTEXT:-524288}"

if [ ! -x "$SPLASH_DIR/splash" ] || [ ! -x "$SPLASH_DIR/build/splash" ]; then
  echo "ERROR: Splash build or launcher was not found in: $SPLASH_DIR"
  exit 1
fi
if [ ! -d "$TARGET_DIR" ]; then
  echo "ERROR: AtomicChat model folder not found: $TARGET_DIR"
  exit 1
fi

shopt -s nullglob
SHARD1=("$TARGET_DIR"/*-00001-of-00002.gguf)
SHARD2=("$TARGET_DIR"/*-00002-of-00002.gguf)
shopt -u nullglob
if [ "${#SHARD1[@]}" -ne 1 ] || [ "${#SHARD2[@]}" -ne 1 ]; then
  echo "ERROR: Expected exactly two GGUF shards in: $TARGET_DIR"
  exit 1
fi
for FILE in "${SHARD1[0]}" "${SHARD2[0]}" "$MMPROJ_SOURCE" "$MTP_SOURCE"; do
  if [ ! -f "$FILE" ]; then
    echo "ERROR: Required model component is missing: $FILE"
    exit 1
  fi
done

if [ -e "$STAGE" ] && [ ! -f "$STAGE/.atomicchat-splash-stage" ]; then
  echo "ERROR: Refusing to use an unmarked staging directory: $STAGE"
  exit 1
fi
mkdir -p "$STAGE"
touch "$STAGE/.atomicchat-splash-stage"
for SOURCE in "${SHARD1[0]}" "${SHARD2[0]}" "$MMPROJ_SOURCE" "$MTP_SOURCE"; do
  DESTINATION="$STAGE/$(basename "$SOURCE")"
  if [ -e "$DESTINATION" ] && [ ! -L "$DESTINATION" ]; then
    echo "ERROR: Refusing to replace a non-symlink: $DESTINATION"
    exit 1
  fi
  ln -sfn "$SOURCE" "$DESTINATION"
done

printf '
===== AtomicChat NemoChonk Nano / Splash =====
'
printf 'Splash: %s
Model: %s
Vision: %s
MTP: %s
Port: %s
Context: %s tokens
' \
  "$SPLASH_DIR" "${SHARD1[0]}" "$MMPROJ_SOURCE" "$MTP_SOURCE" "$PORT" "$MAX_CONTEXT"
echo "GGUF shards and sidecars are linked, not copied."
echo "Stop the server with Control-C."
cd "$SPLASH_DIR"
"$SPLASH_DIR/splash" serve \
  --model local/atomicchat-nano \
  --model-dir "$STAGE" \
  --mmproj "$STAGE/$(basename "$MMPROJ_SOURCE")" \
  --max-context "$MAX_CONTEXT" \
  --max-concurrent-requests 1 \
  --weights original \
  --port "$PORT" \
  --offline
