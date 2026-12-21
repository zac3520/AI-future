#!/bin/bash
# Copyright (c) 2026 zac3520.
# License: see ../LICENSE.md (custom source-available terms; Anthropic is excluded).
# This script builds upstream Splash; it does not change Splash's own license.
set -Eeuo pipefail

SPLASH_DIR="${SPLASH_DIR:-$HOME/AI/builds/splash-nemochonk-nano-pr1312}"
SPLASH_COMMIT="187e47e675ffcf6018ad8dbe799e12ef3d3781d3"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERROR: This build script is intended for macOS / Apple Silicon."
  exit 1
fi
if ! command -v git >/dev/null 2>&1; then
  echo "ERROR: git is not installed."
  exit 1
fi

mkdir -p "$(dirname "$SPLASH_DIR")"
if [ -e "$SPLASH_DIR" ]; then
  if [ ! -d "$SPLASH_DIR/.git" ]; then
    echo "ERROR: The target path exists but is not a Git checkout: $SPLASH_DIR"
    exit 1
  fi
  ORIGIN_URL="$(git -C "$SPLASH_DIR" remote get-url origin)"
  case "$ORIGIN_URL" in
    https://github.com/incoai/splash.git|https://github.com/incoai/splash|git@github.com:incoai/splash.git)
      ;;
    *)
      echo "ERROR: Expected incoai/splash as origin; found: $ORIGIN_URL"
      exit 1
      ;;
  esac
  if [ -n "$(git -C "$SPLASH_DIR" status --porcelain)" ]; then
    echo "ERROR: Splash checkout has local changes. Commit or back them up before building."
    exit 1
  fi
else
  git clone https://github.com/incoai/splash.git "$SPLASH_DIR"
fi

cd "$SPLASH_DIR"
git fetch origin refs/pull/1312/head:refs/remotes/origin/pr-1312
git checkout --detach "$SPLASH_COMMIT"
ACTUAL_COMMIT="$(git rev-parse HEAD)"
if [ "$ACTUAL_COMMIT" != "$SPLASH_COMMIT" ]; then
  echo "ERROR: Source revision mismatch."
  echo "Expected: $SPLASH_COMMIT"
  echo "Actual:   $ACTUAL_COMMIT"
  exit 1
fi

echo
echo "===== Splash NemoChonk Nano experimental build ====="
echo "Source: $SPLASH_DIR"
echo "Commit: $ACTUAL_COMMIT"
echo "Checking platform..."
make platform-check

echo "Installing isolated build environment..."
make install-environment

echo "Compiling Splash for Apple Silicon..."
make -j4 all

if [ ! -x "$SPLASH_DIR/build/splash" ]; then
  echo "ERROR: Build finished without $SPLASH_DIR/build/splash"
  exit 1
fi
"$SPLASH_DIR/build/splash" device-check
echo "SUCCESS: Base Splash PR #1312 build is ready."
echo "Next: run scripts/02-patch-f16-compat.sh, then scripts/03-patch-q8-indexer-compat.sh."
