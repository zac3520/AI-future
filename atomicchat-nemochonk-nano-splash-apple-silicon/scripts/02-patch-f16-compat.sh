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

old = '''              if (tLogA.type == ggml::kF32) std::memcpy(&a, raw.data() + h * 4u, 4);
              else {
                uint16_t b = 0;
                std::memcpy(&b, raw.data() + h * 2u, 2);
                a = bf16ToFloat(b);
              }
'''
new = ''              if (tLogA.type == ggml::kF32) {
                std::memcpy(&a, raw.data() + h * 4u, 4);
              } else {
                uint16_t value = 0;
                std::memcpy(&value, raw.data() + h * 2u, 2);
                a = (tLogA.type == ggml::kF16) ? fp16ToFloat(value) : bf16ToFloat(value);
              }
'''
if source.count(old) != 1:
    raise SystemExit(f"ERROR: ssm_a FP16 conversion pattern expected once, found {source.count(old)}")
source = source.replace(old, new, 1)

old = '''      if (t.type == ggml::kF32) {
        std::memcpy(vals.data(), raw.data(), n * sizeof(float));
      } else {
        const auto *bf = reinterpret_cast<const uint16_t *>(raw.data());
        for (size_t i = 0; i < n; ++i) vals[i] = bf16ToFloat(bf[i]);
      }
'''
new = ''      if (t.type == ggml::kF32) {
        std::memcpy(vals.data(), raw.data(), n * sizeof(float));
      } else if (t.type == ggml::kF16) {
        const auto *fp16 = reinterpret_cast<const uint16_t *>(raw.data());
        for (size_t i = 0; i < n; ++i) vals[i] = fp16ToFloat(fp16[i]);
      } else {
        const auto *bf = reinterpret_cast<const uint16_t *>(raw.data());
        for (size_t i = 0; i < n; ++i) vals[i] = bf16ToFloat(bf[i]);
      }
'''
if source.count(old) != 1:
    raise SystemExit(f"ERROR: hcLogits FP16 conversion pattern expected once, found {source.count(old)}")
source = source.replace(old, new, 1)

if source == original:
    raise SystemExit("ERROR: No source changes were made; the expected patch may already be applied.")

path.write_text(source, encoding="utf-8")
print("Patched NemoChonk GGUF loader for F16 control tensors and matrix inputs.")
print("Existing GGUF files were not changed.")
PY

echo
echo "===== Patch summary ====="
git diff --stat -- runtime/model/NemoChonk.mm

echo
echo "===== Rebuilding Splash ====="
make -j4 all

if [ ! -x "$SPLASH_DIR/build/splash" ]; then
  echo "ERROR: Splash engine binary is missing after compilation."
  exit 1
fi

echo
echo "===== Verifying rebuilt engine ====="
"$SPLASH_DIR/build/splash" device-check

echo
echo "SUCCESS: F16 compatibility patch compiled."
echo "Next: rerun the existing AtomicChat Nano launch script on port 9606."
echo "The model, BF16 vision projector, and BF16 MTP files were not modified."
