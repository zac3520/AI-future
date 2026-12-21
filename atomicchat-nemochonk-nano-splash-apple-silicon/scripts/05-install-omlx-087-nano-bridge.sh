#!/bin/bash
# Copyright (c) 2026 zac3520.
# License: see ../LICENSE.md (custom source-available terms; Anthropic is excluded).
# Original oMLX-to-Splash compatibility wrapper installer. Upstream Splash is unchanged.
set -Eeuo pipefail

SPLASH_DIR="${SPLASH_DIR:-$HOME/AI/builds/splash-nemochonk-nano-pr1312}"
OMLX_SPLASH_HUB="${OMLX_SPLASH_HUB:-$HOME/.omlx/splash/hub}"
WRAPPER="${WRAPPER:-$HOME/.local/bin/splash-omlx-nano}"
NANO_MODEL_ID="${NANO_MODEL_ID:-omlx/NemoChonk-Nano-95B-A7B-Preview-Uncensored-MXFP4_MOE-9cc676f2}"
SPLASH_COMMIT="187e47e675ffcf6018ad8dbe799e12ef3d3781d3"
MTP_NAME="mtp-NemoChonk-Nano-95B-A7B-Preview-BF16.gguf"
MMPROJ_NAME="mmproj-NemoChonk-Nano-95B-A7B-Preview-BF16.gguf"

fail() { echo "ERROR: $*" >&2; exit 1; }
[ "$(uname -s)" = "Darwin" ] || fail "macOS is required."
[ -x "$SPLASH_DIR/splash" ] || fail "Splash launcher not found: $SPLASH_DIR/splash"
[ -d "$SPLASH_DIR/.git" ] || fail "Splash Git checkout not found: $SPLASH_DIR"
ACTUAL_COMMIT="$(git -C "$SPLASH_DIR" rev-parse HEAD 2>/dev/null || true)"
[ "$ACTUAL_COMMIT" = "$SPLASH_COMMIT" ] || { echo "Expected: $SPLASH_COMMIT" >&2; echo "Actual: ${ACTUAL_COMMIT:-unknown}" >&2; fail "Wrong Splash revision."; }
HELP="$("$SPLASH_DIR/splash" serve --help 2>&1)" || fail "Could not read Splash CLI help."
printf '%s\n' "$HELP" | grep -q -- --model-dir || fail "Splash lacks --model-dir."
printf '%s\n' "$HELP" | grep -q -- --mmproj || fail "Splash lacks --mmproj."
case "$NANO_MODEL_ID" in */*) ;; *) fail "NANO_MODEL_ID must be namespace/name." ;; esac
HUB_NAME="$(printf '%s' "$NANO_MODEL_ID" | sed 's#/#--#g')"
MODEL_HUB="$OMLX_SPLASH_HUB/models--$HUB_NAME"
[ -f "$MODEL_HUB/refs/main" ] || fail "Snapshot ref missing: $MODEL_HUB/refs/main"
REVISION="$(cat "$MODEL_HUB/refs/main")"
[[ "$REVISION" =~ ^[0-9a-f]{40}$ ]] || fail "Invalid snapshot revision: $REVISION"
SNAPSHOT="$MODEL_HUB/snapshots/$REVISION"
SPLIT_DIR="$SNAPSHOT/split"
[ -d "$SPLIT_DIR" ] || fail "Snapshot split directory missing: $SPLIT_DIR"
P1="$(find -L "$SPLIT_DIR" -maxdepth 1 -type f -name '*-00001-of-00002.gguf' | wc -l | tr -d ' ')"
P2="$(find -L "$SPLIT_DIR" -maxdepth 1 -type f -name '*-00002-of-00002.gguf' | wc -l | tr -d ' ')"
[ "$P1" = 1 ] && [ "$P2" = 1 ] || fail "Snapshot does not contain exactly two main GGUF shards."
[ -f "$SNAPSHOT/$MTP_NAME" ] || fail "MTP missing from snapshot root: $MTP_NAME"
[ -f "$SNAPSHOT/$MMPROJ_NAME" ] || fail "mmproj missing from snapshot root: $MMPROJ_NAME"

mkdir -p "$(dirname "$WRAPPER")"
BACKUP=""
if [ -e "$WRAPPER" ] || [ -L "$WRAPPER" ]; then
  BACKUP="$WRAPPER.before-snapshot-bridge.$(date +%Y%m%d-%H%M%S)"
  cp -p "$WRAPPER" "$BACKUP"
  echo "Backed up existing wrapper: $BACKUP"
fi
TMP="$(mktemp "$(dirname "$WRAPPER")/.splash-omlx-nano.XXXXXX")"
trap 'rm -f "$TMP"' EXIT
{
  printf '%s\n' '#!/bin/bash' 'set -Eeuo pipefail'
  printf 'ROOT=%q\nHUB_ROOT=%q\nNANO_MODEL_ID=%q\nMTP_NAME=%q\nMMPROJ_NAME=%q\n' "$SPLASH_DIR" "$OMLX_SPLASH_HUB" "$NANO_MODEL_ID" "$MTP_NAME" "$MMPROJ_NAME"
  cat <<'WRAPPER'
if [ "$#" -gt 0 ] && [ "$1" = "--version" ]; then
  # Compatibility label for oMLX's numeric version parser; not an upstream release claim.
  echo 'Splash 1.8.2+source'
  exit 0
fi
ARGS=()
MODEL_ID=""
while [ "$#" -gt 0 ]; do
  ARG="$1"
  shift
  case "$ARG" in
    --model)
      ARGS+=(--model)
      [ "$#" -gt 0 ] || { echo 'ERROR: --model needs a value.' >&2; exit 2; }
      MODEL_ARG="$1"
      MODEL_ID="$(printf '%s' "$MODEL_ARG" | sed 's/:split$//')"
      ARGS+=("$MODEL_ARG")
      shift
      ;;
    --cache-dir)
      ARGS+=(--cache-dir)
      [ "$#" -gt 0 ] || { echo 'ERROR: --cache-dir needs a value.' >&2; exit 2; }
      ARGS+=("$1")
      shift
      ;;
    "$HOME"/.omlx/cache/splash/*)
      # Drop the stray positional oMLX SSD-cache path; it is not a model directory.
      ;;
    *) ARGS+=("$ARG") ;;
  esac
done
[ -n "$MODEL_ID" ] || { echo 'ERROR: Missing --model in oMLX command.' >&2; exit 2; }
if [ "$MODEL_ID" = "$NANO_MODEL_ID" ]; then
  HUB_NAME="$(printf '%s' "$NANO_MODEL_ID" | sed 's#/#--#g')"
  MODEL_HUB="$HUB_ROOT/models--$HUB_NAME"
  [ -f "$MODEL_HUB/refs/main" ] || { echo "ERROR: Nano snapshot ref missing: $MODEL_HUB/refs/main" >&2; exit 2; }
  REVISION="$(cat "$MODEL_HUB/refs/main")"
  [[ "$REVISION" =~ ^[0-9a-f]{40}$ ]] || { echo "ERROR: Invalid Nano snapshot revision: $REVISION" >&2; exit 2; }
  SNAPSHOT="$MODEL_HUB/snapshots/$REVISION"
  TARGET_DIR="$SNAPSHOT/split"
  MTP_PATH="$SNAPSHOT/$MTP_NAME"
  MMPROJ_PATH="$SNAPSHOT/$MMPROJ_NAME"
  [ -d "$TARGET_DIR" ] || { echo "ERROR: Nano split directory missing: $TARGET_DIR" >&2; exit 2; }
  PART1_COUNT="$(find -L "$TARGET_DIR" -maxdepth 1 -type f -name "*-00001-of-00002.gguf" | wc -l | tr -d " ")"
  PART2_COUNT="$(find -L "$TARGET_DIR" -maxdepth 1 -type f -name "*-00002-of-00002.gguf" | wc -l | tr -d " ")"
  [ "$PART1_COUNT" = "1" ] && [ "$PART2_COUNT" = "1" ] || { echo "ERROR: Nano snapshot is missing one of its two GGUF shards: $TARGET_DIR" >&2; exit 2; }
  [ -f "$MTP_PATH" ] || { echo "ERROR: Nano MTP missing: $MTP_PATH" >&2; exit 2; }
  [ -f "$MMPROJ_PATH" ] || { echo "ERROR: Nano mmproj missing: $MMPROJ_PATH" >&2; exit 2; }
  for ARG in "${ARGS[@]}"; do
    case "$ARG" in --model-dir|--mmproj) echo "ERROR: Duplicate $ARG in incoming oMLX command." >&2; exit 2 ;; esac
  done
  ARGS+=(--model-dir "$TARGET_DIR" --mmproj "$MMPROJ_PATH")
fi
if [ "${SPLASH_NANO_BRIDGE_DRY_RUN:-0}" = 1 ]; then
  printf 'BRIDGE:'; printf ' %q' "${ARGS[@]}"; printf '\n'; exit 0
fi
exec "$ROOT/splash" "${ARGS[@]}"
WRAPPER
} > "$TMP"
chmod 755 "$TMP"
bash -n "$TMP"
mv -f "$TMP" "$WRAPPER"
trap - EXIT
bash -n "$WRAPPER"
printf '\nInstalled oMLX-to-Splash Nano bridge.\nWrapper: %s\nSplash commit: %s\nSnapshot: %s\n' "$WRAPPER" "$ACTUAL_COMMIT" "$SNAPSHOT"
printf 'Main shards: %s\nMTP and mmproj: verified in snapshot root.\n' "$SPLIT_DIR"
printf 'Backup: %s\n' "${BACKUP:-none}"
printf 'No model weights or sidecars were copied or modified. Restart oMLX after confirming integrations.splash_path.\n'
