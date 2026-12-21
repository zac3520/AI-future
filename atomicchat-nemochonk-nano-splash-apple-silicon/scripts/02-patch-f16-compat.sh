#!/bin/bash
# Copyright (c) 2026 zac3520.
# License: see ../LICENSE.md (custom source-available terms; Anthropic is excluded).
# Original compatibility patch script. Splash source remains under its upstream license.
set -Eeuo pipefail

SPLASH_DIR="${SPLASH_DIR:-$HOME/AI/builds/splash-nemochonk-nano-pr1312}"
SOURCE="$SPLASH_DIR/runtime/model/NemoChonk.mm"

if [ ! -f "$SOURCE" ]; then
  echo "ERROR: Splash Nano source file was not found:"
  echo "$SOURCE"
  exit 1
fi

cd "$SPLASH_DIR"
CURRENT_COMMIT="$(git rev-parse HEAD)"
EXPECTED_COMMIT="187e47e675ffcf6018ad8dbe799e12ef3d3781d3"
if [ "$CURRENT_COMMIT" != "$EXPECTED_COMMIT" ]; then
  echo "ERROR: The source checkout is not the expected PR #1312 revision."
  echo "Expected: $EXPECTED_COMMIT"
  echo "Actual:   $CURRENT_COMMIT"
  exit 1
fi

python3 - "$SOURCE" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
original = source

# GGUF F16 tensors can be converted by the existing BF16 packing routines.
# Add F16 wherever the Nano GGUF loader already supports BF16 or Q8_0 matrices,
# and wherever it supports F32/BF16 scalar or control tensors.
source = source.replace(
    "{ggml::kBF16, ggml::kQ8_0}",
    "{ggml::kBF16, ggml::kF16, ggml::kQ8_0}",
)
source = source.replace(
    "{ggml::kF32, ggml::kBF16}",
    "{ggml::kF32, ggml::kBF16, ggml::kF16}",
)

old = '''  MetalBuffer tensorF32(const GgufFile &file, const std::string &name, std::initializer_list<uint64_t> dims,
                        uint64_t elems) {
    const GgufTensor &t = requireTensor(file, name, dims, {ggml::kF32});
    const uint64_t outBytes = elems * 4u;
    countFixed(outBytes);
    if (!storage_) return {};
    return storage_->loadBuffer(name, outBytes, [&file, t](std::span<uint8_t> dst, const MetalBuffer &) {
      readGgufRaw(file, t, dst);
    });
  }
'''
new = '''  MetalBuffer tensorF32(const GgufFile &file, const std::string &name, std::initializer_list<uint64_t> dims,
                        uint64_t elems) {
    const GgufTensor &t = requireTensor(file, name, dims, {ggml::kF32, ggml::kBF16, ggml::kF16});
    const unt64_t outBytes = elems * 4u;
    countFixed(outBytes);
    if (!storage_) return {};
    return storage_->loadBuffer(name, outBytes, [&file, t, elems](std::span<uint8_t> dst, const MetalBuffer &) {
      std::vector<uint8_t> raw(t.bytes);
      readGgufRaw(file, t, raw);
      auto *out = reinterpret_cast<float *>(dst.data());
      if (t.type == ggml::kF32) {
        std::memcpy(out, raw.data(), elems * sizeof(float));
      } else if (t.type == ggml::kF16) {
        const auto *src = reinterpret_cast<const uint16_t *>(raw.data());
        for (uint64_t i = 0; i < elems; ++i) out[i] = fp16ToFloat(src[i]);
      } else {
        const auto *src = reinterpret_cast<const uint16_t *>(raw.data());
        for (uint64_t i = 0; i < elems; ++i) out[i] = bf16ToFloat(src[i]);
      }
    });
  }
'''
if source.count(old) != 1:
    raise SystemExit(f"ERROR: tensorF32 source pattern expected once, found {source.count(old)}")
source = source.replace(old, new, 1)
