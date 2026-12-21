#!/bin/bash
# Copyright (c) 2026 zac3520.
# License: see ../LICENSE.md and ../NOTICE-ANTHROPIC.md.
# Dual-route oMLX Splash router for Apple Silicon; upstream Splash is unchanged.
set -Eeuo pipefail

: "${SPLASH_DIR:=$HOME/AI/builds/splash-nemochonk-nano-pr1312}"
: "${ORIGINAL_SPLASH:=/opt/homebrew/bin/splash}"
: "${OMLX_SPLASH_HUB:=$HOME/.omlx/splash/hub}"
: "${OMLX_SETTINGS:=$HOME/.omlx/settings.json}"
: "${BIN_DIR:=$HOME/.local/bin}"
ROUTER="$BIN_DIR/splash-omlx-router"
ATOMIC_BRIDGE="$BIN_DIR/splash-omlx-atomic"
NANO_MARKER="NemoChonk-Nano-95B-A7B-Preview-Uncensored-MXFP4_MOE"
SPLASH_COMMIT="187e47e675ffcf6018ad8d8be799e12ef3d3781d3"
MTP_NAME="mtp-NemoChonk-Nano-95B-A7B-Preview-BF16.gguf"
MMPROJ_NAME="mmproj-NemoChonk-Nano-95B-A7B-Preview-BF16.gguf"

fail() { echo "ERROR: $*" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || fail "macOS is required."
[ -x "$ORIGINAL_SPLASH" ] || fail "Original Splash executable not found: $ORIGINAL_SPLASH"
[ -x "$SPLASH_DIR/splash" ] || fail "Splash PR #1312 launcher not found: $SPLASH_DIR/splash"
[ -d "$SPLASH_DIR/.git" ] || fail "Splash PR #1312 Git checkout not found: $SPLASH_DIR"
[ -f "$OMLX_SETTINGS" ] || fail "oMLX settings file not found: $OMLX_SETTINGS"

ACTUAL_COMMIT="$(git -C "$SPLASH_DIR" rev-parse HEAD 2>/dev/null || true)"
[ "$ACTUAL_COMMIT" = "$SPLASH_COMMIT" ] || {
  echo "Expected Splash commit: $SPLASH_COMMIT" >&2
  echo "Actual Splash commit:   ${ACTUAL_COMMIT:-unknown}" >&2
  fail "Wrong Splash source revision."
}

ORIGINAL_VERSION="$("$ORIGINAL_SPLASH" --version 2>&1 | head -n 1)"
ORIGINAL_HELP="$("$ORIGINAL_SPLASH" serve --help 2>&1)" || fail "Could not read original Splash CLI help."
printf '%s\n' "$ORIGINAL_HELP" | grep -q -- '--model' || fail "Original Splash CLI does not expose --model."

NANO_MODEL_ID="${NANO_MODEL_ID:-}"
if [ -z "$NANO_MODEL_ID" ]; then
  CANDIDATE_COUNT=0
  CANDIDATE=""
  for MATCH in "$OMLX_SPLASH_HUB"/models--omlx--"$NANO_MARKER"-*; do
    [ -d "$MATCH" ] || continue
    CANDIDATE_COUNT=$((CANDIDATE_COUNT + 1))
    CANDIDATE="$MATCH"
  done
  [ "$CANDIDATE_COUNT" -eq 1 ] || {
    echo "Matching Atomic Nano Hub directories: $CANDIDATE_COUNT" >&2
    echo "Set NANO_MODEL_ID to the complete oMLX model ID, for example:" >&2
    echo "NANO_MODEL_ID='omlx/$NANO_MARKER-<hash>' bash $0" >&2
    fail "Could not identify one unambiguous Atomic Nano snapshot."
  }
  HUB_SUFFIX="$(basename "$CANDIDATE" | sed 's/^models--omlx--//')"
  NANO_MODEL_ID="omlx/$HUB_SUFFIX"
fi

case "$NANO_MODEL_ID" in
  omlx/*"$NANO_MARKER"*) ;;
  *) fail "NANO_MODEL_ID must be the full omlx/ model ID for Atomic Nano." ;;
esac

HUB_NAME="$(printf '%s' "$NANO_MODEL_ID" | sed 's#/#--#g')"
MODEL_HUB="$OMLX_SPLASH_HUB/models--$HUB_NAME"
REF_FILE="$MODEL_HUB/refs/main"
[ -f "$REF_FILE" ] || fail "Atomic Nano snapshot ref missing: $REF_FILE"
REVISION="$(cat "$REF_FILE")"
[[ "$REVISION" =~ ^[0-9a-f]{40}$ ]] || fail "Invalid Atomic Nano snapshot revision: $REVISION"

SNAPSHOT="$MODEL_HUB/snapshots/$REVISION"
SPLIT_DIR="$SNAPSHOT/split"
[ -d "$SPLIT_DIR" ] || fail "Atomic Nano split directory missing: $SPLIT_DIR"

P1="$(find -L "$SPLIT_DIR" -maxdepth 1 -type f -name '*-00001-of-00002.gguf' | wc -l | tr -d ' ')"
P2="$(find -L "$SPLIT_DIR" -maxdepth 1 -type f -name '*-00002-of-00002.gguf' | wc -l | tr -d ' ')"
[ "$P1" = 1 ] && [ "$P2" = 1 ] || fail "Atomic Nano snapshot must contain exactly two main GGUF shards."
[ -f "$SNAPSHOT/$MTP_NAME" ] || fail "Atomic Nano MTP missing: $SNAPSHOT/$MTP_NAME"
[ -f "$SNAPSHOT/$MMPROJ_NAME" ] || fail "Atomic Nano mmproj missing: $SNAPSHOT/$MMPROJ_NAME"

SOURCE_HELP="$("$SPLASH_DIR/splash" serve --help 2>&1)" || fail "Could not read PR #1312 Splash CLI help."
printf '%s\n' "$SOURCE_HELP" | grep -q -- '--model-dir' || fail "PR #1312 Splash lacks --model-dir."
printf '%s\n' "$SOURCE_HELP" | grep -q -- '--mmproj' || fail "PR #1312 Splash lacks --mmproj."

mkdir -p "$BIN_DIR"
BACKUP_SUFFIX="$(date +%Y%m%d-%H%M%S)"
backup_if_present() {
  local path="$1"
  if [ -e "$path" ] || [ -L "$path" ]; then
    cp -p "$path" "$path.backup-$BACKUP_SUFFIX"
    echo "Backup: $path.backup-$BACKUP_SUFFIX"
  fi
}
backup_if_present "$ATOMIC_BRIDGE"
backup_if_present "$ROUTER"

TMP_BRIDGE="$(mktemp "$BIN_DIR/.splash-omlx-atomic.XXXXXX")"
TMP_ROUTER="$(mktemp "$BIN_DIR/.splash-omlx-router.XXXXXX")"
trap 'rm -f "$TMP_BRIDGE" "$TMP_ROUTER"' EXIT

{
  printf '%s\n' '#!/bin/bash' 'set -Eeuo pipefail'
  printf 'ROOT=%q\nHUB_ROOT=%q\nMTP_NAME=%q\nMMPROJ_NAME=%q\n' "$SPLASH_DIR" "$OMLX_SPLASH_HUB" "$MTP_NAME" "$MMPROJ_NAME"
  cat <<'BRIDGE'
if [ "$#" -gt 0 ] && [ "$1" = "--version" ]; then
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
      [ "$#" -gt 0 ] || { echo "ERROR: --model needs a value." >&2; exit 2; }
      MODEL_ARG="$1"
      shift
      MODEL_ID="$(printf '%s' "$MODEL_ARG" | sed 's/:split$//')"
      ARGS+=(--model "$MODEL_ARG")
      ;;
    --model=*)
      MODEL_ID="$(printf '%s' "${ARG#--model=}" | sed 's/:split$//')"
      ARGS+=("$ARG")
      ;;
    *)
      ARGS+=("$ARG")
      ;;
  esac
done

case "$MODEL_ID" in
  *NemoChonk-Nano-95B-A7B-Preview-Uncensored-MXFP4_MOE*) ;;
  *)
    echo "ERROR: Atomic bridge received a non-Atomic model: $MODEL_ID" >&2
    exit 2
    ;;
esac

CLEAN_ARGS=()
I=0
while [ "$I" -lt "${#ARGS[@]}" ]; do
  ARG="${ARGS[$I]}"
  case "$ARG" in
    --cache-dir)
      CLEAN_ARGS+=("$ARG")
      I=$((I + 1))
      [ "$I" -lt "${#ARGS[@]}" ] || { echo "ERROR: --cache-dir needs a directory." >&2; exit 2; }
      CLEAN_ARGS+=("${ARGS[$I]}")
      ;;
    --cache-dir=*)
      CLEAN_ARGS+=("$ARG")
      ;;
    "$HOME"/.omlx/cache/splash/*)
      echo "[Atomic bridge] Dropping stray positional oMLX cache path: $ARG" >&2
      ;;
    *)
      CLEAN_ARGS+=("$ARG")
      ;;
  esac
  I=$((I + 1))
done
ARGS=("${CLEAN_ARGS[@]}")

[ -n "$MODEL_ID" ] || { echo "ERROR: Missing --model." >&2; exit 2; }

HUB_NAME="$(printf '%s' "$MODEL_ID" | sed 's#/#--#g')"
MODEL_HUB="$HUB_ROOT/models--$HUB_NAME"
REF_FILE="$MODEL_HUB/refs/main"
[ -f "$REF_FILE" ] || { echo "ERROR: Atomic snapshot ref missing: $REF_FILE" >&2; exit 2; }

REVISION="$(cat "$REF_FILE")"
[[ "$REVISION" =~ ^[0-9a-f]{40}$ ]] || { echo "ERROR: Invalid Atomic snapshot revision: $REVISION" >&2; exit 2; }

SNAPSHOT="$MODEL_HUB/snapshots/$REVISION"
TARGET_DIR="$SNAPSHOT/split"
MTP_PATH="$SNAPSHOT/$MTP_NAME"
MMPROJ_PATH="$SNAPSHOT/$MMPROJ_NAME"

[ -d "$TARGET_DIR" ] || { echo "ERROR: Atomic split directory missing: $TARGET_DIR" >&2; exit 2; }
PART1_COUNT="$(find -L "$TARGET_DIR" -maxdepth 1 -type f -name '*-00001-of-00002.gguf' | wc -l | tr -d ' ')"
PART2_COUNT="$(find -L "$TARGET_DIR" -maxdepth 1 -type f -name '*-00002-of-00002.gguf' | wc -l | tr -d ' ')"
[ "$PART1_COUNT" = 1 ] && [ "$PART2_COUNT" = 1 ] || { echo "ERROR: Atomic main GGUF shards are incomplete." >&2; exit 2; }
[ -f "$MTP_PATH" ] || { echo "ERROR: Atomic MTP missing: $MTP_PATH" >&2; exit 2; }
[ -f "$MMPROJ_PATH" ] || { echo "ERROR: Atomic mmproj missing: $MMPROJ_PATH" >&2; exit 2; }

for ARG in "${ARGS[@]}"; do
  case "$ARG" in
    --model-dir|--mmproj)
      echo "ERROR: Duplicate $ARG in incoming oMLX command." >&2
      exit 2
      ;;
  esac
done

ARGS+=(--model-dir "$TARGET_DIR" --mmproj "$MMPROJ_PATH")

if [ "${SPLASH_NANO_BRIDGE_DRY_RUN:-0}" = 1 ]; then
  printf 'ATOMIC_BRIDGE:'
  printf ' %q' "${ARGS[@]}"
  printf '\n'
  exit 0
fi

exec "$ROOT/splash" "${ARGS[@]}"
BRIDGE
} > "$TMP_BRIDGE"

{
  printf '%s\n' '#!/bin/bash' 'set -Eeuo pipefail'
  printf 'ORIGINAL=%q\nATOMIC_BRIDGE=%q\n' "$ORIGINAL_SPLASH" "$ATOMIC_BRIDGE"
  cat <<'ROUTER_SCRIPT'
if [ "$#" -gt 0 ] && [ "$1" = "--version" ]; then
  echo 'Splash 1.8.2+router'
  exit 0
fi

MODEL_ID=""
EXPECT_MODEL=0
for ARG in "$@"; do
  if [ "$EXPECT_MODEL" -eq 1 ]; then
    MODEL_ID="$(printf '%s' "$ARG" | sed 's/:split$//')"
    EXPECT_MODEL=0
    continue
  fi
  case "$ARG" in
    --model) EXPECT_MODEL=1 ;;
    --model=*)
      MODEL_ID="$(printf '%s' "${ARG#--model=}" | sed 's/:split$//')"
      ;;
  esac
done

case "$MODEL_ID" in
  *NemoChonk-Nano-95B-A7B-Preview-Uncensored-MXFP4_MOE*) TARGET="ATOMIC" ;;
  *) TARGET="ORIGINAL" ;;
esac

if [ "${SPLASH_ROUTER_DRY_RUN:-0}" = 1 ]; then
  echo "ROUTE=$TARGET"
  echo "MODEL=$MODEL_ID"
  exit 0
fi

if [ "$TARGET" = "ATOMIC" ]; then
  exec "$ATOMIC_BRIDGE" "$@"
fi
exec "$ORIGINAL" "$@"
ROUTER_SCRIPT
} > "$TMP_ROUTER"

chmod 755 "$TMP_BRIDGE" "$TMP_ROUTER"
bash -n "$TMP_BRIDGE"
bash -n "$TMP_ROUTER"
mv -f "$TMP_BRIDGE" "$ATOMIC_BRIDGE"
mv -f "$TMP_ROUTER" "$ROUTER"
trap - EXIT

SPLASH_ROUTER_DRY_RUN=1 "$ROUTER" serve --model "$NANO_MODEL_ID:split"
SPLASH_ROUTER_DRY_RUN=1 "$ROUTER" serve --model "omlx/Qwen3.8-test-model:split"
SPLASH_NANO_BRIDGE_DRY_RUN=1 "$ATOMIC_BRIDGE" serve \
  --model "$NANO_MODEL_ID:split" \
  --max-cache-disk 0 \
  "$HOME/.omlx/cache/splash/router-dry-run" \
  --port 1

python3 - "$OMLX_SETTINGS" "$ROUTER" <<'PY'
import datetime
import json
import shutil
import sys
from pathlib import Path

settings_path = Path(sys.argv[1]).expanduser()
router_path = sys.argv[2]

try:
    data = json.loads(settings_path.read_text(encoding="utf-8"))
except Exception as exc:
    raise SystemExit(f"ERROR: Cannot parse {settings_path}: {exc}")

if not isinstance(data, dict):
    raise SystemExit("ERROR: oMLX settings root must be a JSON object.")

integrations = data.setdefault("integrations", {})
if not isinstance(integrations, dict):
    raise SystemExit("ERROR: settings.integrations is not a JSON object.")

stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
backup = settings_path.with_name(settings_path.name + ".backup-router-" + stamp)
shutil.copy2(settings_path, backup)

previous = integrations.get("splash_path")
integrations["splash_path"] = router_path

temporary = settings_path.with_name(settings_path.name + ".tmp-router")
temporary.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
temporary.replace(settings_path)

print(f"Updated integrations.splash_path: {previous!r} -> {router_path!r}")
print(f"Settings backup: {backup}")
PY

printf '\nInstalled dual-route oMLX Splash router.\n'
printf 'Original Splash: %s (%s)\n' "$ORIGINAL_SPLASH" "$ORIGINAL_VERSION"
printf 'Atomic source checkout: %s (%s)\n' "$SPLASH_DIR" "$ACTUAL_COMMIT"
printf 'Atomic model ID: %s\n' "$NANO_MODEL_ID"
printf 'Router: %s\nAtomic bridge: %s\n' "$ROUTER" "$ATOMIC_BRIDGE"
printf 'oMLX settings: %s\n' "$OMLX_SETTINGS"
printf 'No model, tokenizer, MTP, or mmproj files were copied or modified.\n'
printf 'Restart oMLX before testing model loads.\n'
