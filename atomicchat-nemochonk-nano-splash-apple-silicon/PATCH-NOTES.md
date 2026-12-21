# Compatibility Patch Notes

These patches target the pinned Splash PR #1312 source revision:

`187e47e675ffcf6018ad8dbe799e12ef3d3781d3`

They are applied to `runtime/model/NemoChonk.mm` and are intended for the AtomicChat NemoChonk Nano GGUF variant tested here.

## F16 control tensors

The F16 patch expands accepted type lists for the Nano loader's supported matrix/control paths, teaches the float control-buffer path to convert F16 and BF16 inputs to F32, and adds FP16 conversion for `ssm_a` and Hyper-Connection logits. It uses existing `fp16ToFloat()` helpers and existing BF16 packing routines.

Observed error:

```text
unsupported GGUF type F16 for blk.0.hc_attn_mix.weight
```

## Q8_0 indexer projection

The Q8_0 patch changes only the accepted type list for `indexer.proj.weight`. It relies on the existing `convertRawToBf16()` implementation, which already handles Q8_0 dequantization into BF16 values.

Observed error:

```text
unsupported GGUF type Q8_0 for blk.3.indexer.proj.weight
```

## Important

The patches alter Splash source code, not GGUF model files. They do not replace or convert the BF16 vision projector or the BF16 MTP sidecar. Keep a backup of the Splash checkout before patching. Re-check the source and patch context before using these scripts on any revision other than the pinned commit.
