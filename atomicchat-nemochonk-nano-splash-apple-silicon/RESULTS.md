# Recorded Test Results — 2026-12-21

## Test scope

- Engine: Splash, experimental build based on PR #1312
- Model ID reported by the client: `local/atomicchat-nano`
- Hardware: MacBook Pro M5 Max, 128 GB unified memory
- Input: one image-understanding request
- Prompt tokens: 2,532
- Completion tokens: 890
- Reasoning tokens: 0
- Configured maximum context at launch: 524,288 tokens (512K); not stress-tested at that length

## Performance

| Metric | Reported value |
|---|---:|
| Client total time | 11.551 s |
| Prefill time | 1.401 s |
| Prefill speed | 1,807.59 tokens/s |
| Decode time | 9.058 s |
| Decode speed | 97.92 tokens/s |
| End-to-end average output speed | 77.05 tokens/s |
| DFlash proposals | 979 |
| DFlash accepted | 347 |
| DFlash acceptance rate | 35.44% |

## Qualitative visual result

The returned description covered the indoor setting, an adult person lying on a bed, clothing and surrounding objects, spatial placement, material and lighting details, visible graphic motifs on a nearby cushion, and explicit uncertainty about details that could not be confirmed. This is a record of the model's generated output, not an independent ground-truth annotation.

No source image is included in this repository.

## Interpretation and caveats

- The reported decode speed is a single-run measurement on one machine and one request. It is not a benchmark average or a guarantee for other prompts, context lengths, model builds, or devices.
- There is no same-condition baseline in this record for comparison with another model or with DFlash disabled. Do not infer a verified 2x speedup from this run alone.
- The run returned zero reasoning tokens; it validates this image-understanding path, not long-form reasoning quality.
- Although 512K was configured as the maximum context, this request used only 2,532 prompt tokens. No 512K context capacity claim is made.
- DFlash acceptance rate is not the same as end-to-end speedup.
