# AtomicChat NemoChonk Nano GGUF on Splash — Apple Silicon

**A reproducible community compatibility report for AtomicChat's NemoChonk Nano GGUF variant on Splash PR #1312.**

[中文说明](#中文说明) · [English summary](#english-summary) · [Scripts](./scripts/) · [Benchmark](./RESULTS.md) · [oMLX 0.8.7 integration](#可选omlx-087-集成) · [Codex compatibility](./CODEX-COMPATIBILITY.md) · [License](./LICENSE.md)

> Experimental community report. This is not an official AtomicChat or Splash release, and the compatibility patches here have not been merged upstream.

## 中文说明

### 项目目的

记录如何在 Apple Silicon 上使用 Splash PR #1312 运行 AtomicChat 的 NemoChonk Nano 95B-A7B Preview Uncensored MXFP4 MoE GGUF，并解决加载过程中遇到的两类张量类型不兼容问题。

这份记录希望帮助遇到相同错误的用户快速定位原因、复现补丁和验证结果，而不是宣称所有 AtomicChat GGUF 变体都已获得官方支持。

### 本次实测环境

| 项目 | 实测信息 |
|---|---|
| 设备 | Apple MacBook Pro M5 Max，128 GB 统一内存 |
| 推理引擎 | Splash，基于 PR #1312 的实验构建 |
| Splash 源码版本 | `187e47e675ffcf6018ad8dbe799e12ef3d3781d3` |
| 模型 | AtomicChat NemoChonk Nano 95B-A7B Preview Uncensored MXFP4 MoE GGUF |
| 视觉投影 | 独立 BF16 `mmproj` GGUF |
| MTP | 独立 BF16 `mtp` GGUF |
| 服务端口 | `9606` |
| 启动时设置的最大上下文 | `524288` tokens（512K；本次并未完成 512K 长上下文压力测试） |

模型权重、视觉投影、MTP 文件均不随本仓库分发，使用者必须从模型发布方获取并遵守其许可条款。

### 关键兼容性问题

**问题 1：F16 Hyper-Connection 张量**

```text
unsupported GGUF type F16 for blk.0.hc_attn_mix.weight
```

该张量来自主模型 GGUF 分片，不是 BF16 视觉投影文件，也不是 MTP sidecar。原始 Nano 加载路径对该控制张量只接受 F32/BF16，而这份 AtomicChat 主模型将其存储为 F16。补丁在相应加载路径增加 F16 识别，并调用已有的 FP16 转换逻辑。

**问题 2：Q8_0 Indexer Projection 张量**

```text
unsupported GGUF type Q8_0 for blk.3.indexer.proj.weight
```

该张量同样来自主模型 GGUF。加载器原本只允许 F32/BF16，但 AtomicChat 版本使用 Q8_0。补丁在 `indexer.proj.weight` 的类型白名单中加入 Q8_0；既有 `convertRawToBf16()` 路径负责将其转换为引擎使用的 BF16 缓冲区。

### 为什么这不是视觉文件问题

三个文件属于不同组件：

- 主模型：两个 `...MXFP4_MOE-00001/00002-of-00002.gguf` 分片，包含 MXFP4、Q8_0、F16 等不同类型的张量。
- 视觉投影：独立的 `mmproj-...-BF16.gguf`。
- MTP 预测器：独立的 `mtp-...-BF16.gguf`。

报错中的 `blk.*` 张量名来自主模型加载路径。BF16 mmproj 不会把主模型内部的 F16 或 Q8_0 张量变成 BF16。

### 复现步骤

1. 在 macOS / Apple Silicon 环境准备 Git、Xcode Command Line Tools 及 Splash 所需构建依赖。
2. 按脚本说明获取 AtomicChat GGUF 主模型分片、BF16 mmproj 和 BF16 MTP 文件。不要把权重上传到本仓库。
3. 运行 `scripts/01-build-splash-pr1312.sh`，构建固定版本的 Splash PR #1312。
4. 运行 `scripts/02-patch-f16-compat.sh`，增加主模型 F16 控制张量兼容。
5. 运行 `scripts/03-patch-q8-indexer-compat.sh`，在 Indexer Projection 的受支持类型中加入 Q8_0。
6. 运行 `scripts/04-run-atomicchat-nano.sh` 启动模型。

默认目录沿用本次测试者的 `~/AI/` 结构。可通过环境变量覆盖路径，例如：

```bash
SPLASH_DIR="$HOME/path/to/splash" \
MODEL_ROOT="$HOME/path/to/AtomicChat-GGUF" \
PORT=9606 MAX_CONTEXT=524288 \
bash scripts/04-run-atomicchat-nano.sh
```

脚本会检查模型分片和 sidecar 是否存在，并通过符号链接建立 staging 目录，不会复制或改写模型文件。运行前请核实脚本中的文件名与自己下载的模型文件一致。

### 可选：oMLX 0.8.7 集成

除独立 Splash 启动方式外，本项目还记录了 AtomicChat Nano GGUF 经由 oMLX 0.8.7 启动的可选桥接方案。用户已确认该桥接能够成功启动模型。

安装脚本：

```bash
bash scripts/05-install-omlx-087-nano-bridge.sh
```

这项桥接针对 **oMLX 0.8.7** 和 Splash PR #1312 的固定源码提交 `187e47e675ffcf6018ad8dbe799e12ef3d3781d3`。它解决的是两套目录结构之间的参数映射问题：

- `~/.omlx/cache/splash/<model-id>` 是 oMLX 的持久化 SSD 缓存目录，不是模型目录。
- 真正的 Splash snapshot 位于 `~/.omlx/splash/hub/models--omlx--<model-id>/snapshots/<revision>/`。
- 主 GGUF 分片位于 snapshot 的 `split/` 子目录；BF16 MTP 和 mmproj 位于 snapshot 根目录。
- 包装器把主模型目录映射为 `--model-dir snapshot/split/`，把视觉投影映射为 `--mmproj`；Splash PR #1312 从目标目录的父目录发现 `mtp-*.gguf`。

安装器会核对 Splash commit、CLI 参数、snapshot revision、两片主模型、MTP 和 mmproj，并在替换已有包装器前创建带时间戳的备份。模型权重、MTP、mmproj 和 tokenizer 均不会被复制或修改。

本次实测的 oMLX model ID 为 `omlx/NemoChonk-Nano-95B-A7B-Preview-Uncensored-MXFP4_MOE-9cc676f2`。末尾 ID 由 oMLX 生成，其他安装环境可能不同；遇到不同 ID 时，使用安装器的 `NANO_MODEL_ID` 环境变量指定日志中的完整 model ID（不含 `:split`）。

包装器对 `--version` 返回 `Splash 1.8.2+source`，仅为满足 oMLX 的数字版本解析要求；这不是 Splash 上游正式发布版本号。实际源码版本仍由安装器检查的 commit SHA 确定。

此桥接是针对上述固定组合的实验性方案，不代表 oMLX 原生支持，也不保证其他版本或模型通用。模型启动成功不等于 MTP 接受率、视觉能力或长上下文能力均已完成系统验证；这些项目仍需单独测试。



### 双路分流：原版 Splash + Atomic Nano PR #1312

如果同一台 Mac 需要让 oMLX 中不同的外部 GGUF 模型使用不同 Splash 构建，可使用新增的双路 Router 安装器：

```bash
bash scripts/06-install-omlx-splash-router.sh
```

本项目实测的分流关系：

| 模型 | 处理路径 |
|---|---|
| AtomicChat NemoChonk Nano MXFP4 MoE GGUF | Router → Atomic 专用 Bridge → 固定 PR #1312 源码构建 |
| 其他需要外部 Splash 的模型（本次包括 Qwen3.8 AD-4.85） | Router → 原版 Splash（本次实测为 1.9.0） |
| NemoChonk Nano Q4 oMLX 原生 VLM 版本 | 由 oMLX 原生引擎处理；本次环境没有把它送入 Splash |

安装器会检查固定 Splash commit、原版 Splash 可执行文件、Atomic Hub snapshot、两片主 GGUF、MTP 和 mmproj；安装前备份已有 Router/Bridge，并备份 `~/.omlx/settings.json`，然后将 `integrations.splash_path` 指向 Router。默认原版 Splash 路径为 `/opt/homebrew/bin/splash`；其他 Homebrew 安装位置可通过 `ORIGINAL_SPLASH` 覆盖。源码目录可通过 `SPLASH_DIR` 覆盖。

若 Hub 中只有一个匹配的 Atomic Nano model ID，安装器会自动识别。若存在多个候选目录，可显式设置完整 ID：

```bash
NANO_MODEL_ID='omlx/NemoChonk-Nano-95B-A7B-Preview-Uncensored-MXFP4_MOE-<hash>' \
bash scripts/06-install-omlx-splash-router.sh
```

**缓存参数兼容修正：** 本次 oMLX 0.8.7 的 Atomic 启动命令曾在 `--max-cache-disk 0` 后额外传入一个没有 `--cache-dir` 标记的 `~/.omlx/cache/splash/<model-id>` 路径，导致 PR #1312 CLI 将其判定为多余参数并退出。Atomic Bridge 只移除这种独立的 oMLX 缓存路径；遇到合法的 `--cache-dir DIRECTORY` 参数对时会保留两项，不会误删真正的缓存目录参数。

Router 的 `--version` 和 Atomic Bridge 的 `--version` 返回 `1.8.2+router` / `1.8.2+source`，只是为了兼容 oMLX 对 Splash 版本字符串的解析，**不是 Splash 上游发行版号**。真实 Nano 推理由安装器校验的 PR #1312 commit 提供。

这项安装器只创建或更新两个包装脚本和 oMLX 的 `splash_path` 设置；不复制、不改写模型权重、tokenizer、MTP 或 mmproj。它面向上述固定模型与版本组合，不代表所有 GGUF 或所有 oMLX 版本均适用。安装后必须完整重启 oMLX，不能只对先前加载失败的模型重复点击 Load，因为 engine pool 可能暂存之前的失败状态。

本次实测确认的是手工安装后的相同分流结构和 Atomic Nano 启动结果；新增的 06 号脚本是将该流程整理成可复用安装器，**尚未在另一台干净的 macOS 机器上独立验证**。首次运行前请核对路径和 model ID，并保留安装器自动生成的备份。

### Codex App 兼容性记录

当前测试环境中，Codex 可以连接 Qwen3.8 AD-4.85 和 oMLX 原生 Nano Q4，但仍无法正常连接或使用已成功启动的 Atomic Nano MXFP4。**模型在 oMLX/Splash 中成功启动，不等于 Codex 客户端协议兼容已经通过。**

目前尚未确认根因。此前诊断出现过 `Invalid Mistral conversation` 和被拒绝的 `POST /v1/chat/completions` 请求，但这些仅是排查线索。请先用其他 OpenAI-compatible Chat Completions 客户端测试单轮纯文本，再逐步增加多轮上下文和工具调用，并对照 Codex、oMLX、Splash 三侧日志。具体观察、建议收集的诊断信息和当前规避方式见 [CODEX-COMPATIBILITY.md](./CODEX-COMPATIBILITY.md)。


### 测试结果

一次图片识别请求成功返回完整的场景、主体、空间布局、材质细节和不确定性说明。该次请求的性能数据见 [RESULTS.md](./RESULTS.md)。测试中思考 Token 为 0，因此这不是开启思考模式的推理质量测试。

### 当前已知限制

- `512K` 是本次启动时配置的最大上下文，不代表已通过 512K 长上下文压力测试。
- 图片识别测试为单次案例，尚未进行多图、多分辨率或文字密集场景的系统评估。
- 本次没有记录关闭 DFlash 的同条件基线，因此 DFlash 接受率不能直接换算成加速倍数。
- 未对不同设备、不同内存容量或其他 AtomicChat GGUF 变体作兼容性承诺。
- 本补丁是针对固定 Splash 源码版本的实验性补丁；上游更新后必须重新检查代码上下文，不应盲目套用。

## English summary

This repository documents a successful local image-understanding run of AtomicChat NemoChonk Nano GGUF using an experimental Splash build based on PR #1312 on an Apple M5 Max MacBook Pro with 128 GB unified memory.

Two loader compatibility gaps were found in the **main model GGUF**, not in the vision projector or MTP sidecar:

1. `F16` at `blk.0.hc_attn_mix.weight` — the loader's control-tensor path did not accept F16.
2. `Q8_0` at `blk.3.indexer.proj.weight` — the loader's accepted-type list did not include Q8_0 for this tensor.

The standalone scripts apply targeted source edits to a pinned Splash revision, rebuild the engine, and launch the model with separate BF16 vision and MTP sidecars. An optional bridge installer also records the user-confirmed oMLX 0.8.7 launch path by mapping the oMLX snapshot layout to Splash PR #1312's local GGUF interface. Model weights are not redistributed.

The recorded single image request reached **97.92 decoded tokens/s** and **77.05 end-to-end output tokens/s**. This is one reported test, not a general performance guarantee. The configured 512K maximum context was not stress-tested, and the run used zero reasoning tokens. Full details and caveats are in [RESULTS.md](./RESULTS.md).

The dual-route behavior was first verified with manually installed wrapper scripts on the recorded Mac. The new `06` installer packages that procedure for reuse, but it has **not yet been independently tested on a clean second Mac**; review the detected paths and retain the generated backups on first use.

On the recorded setup, Codex works with Qwen3.8 AD-4.85 and the native oMLX Nano Q4 model, but does not successfully connect to or use AtomicChat Nano MXFP4 even after the model starts through the oMLX/Splash router. The root cause is not confirmed; earlier `Invalid Mistral conversation` and rejected Chat Completions requests are diagnostic clues, not a proven explanation. See [CODEX-COMPATIBILITY.md](./CODEX-COMPATIBILITY.md) for the tested matrix and a cautious isolation procedure.

## Upstream references

- [Splash repository](https://github.com/incoai/splash)
- [Splash PR #1312](https://github.com/incoai/splash/pull/1312)
- [AtomicChat NemoChonk Nano GGUF model page](https://huggingface.co/AtomicChat/NemoChonk-Nano-95B-A7B-Preview-Uncensored-GGUF)
- [Project compatibility scripts](./scripts/)

## Attribution and licensing

Splash and its upstream source files remain governed by their own licenses. The scripts and documentation authored for this project are subject to the custom source-available terms in [LICENSE.md](./LICENSE.md), including the Anthropic exclusion in [NOTICE-ANTHROPIC.md](./NOTICE-ANTHROPIC.md). Splash-derived fragments in the F16 patch remain under Apache 2.0; see [THIRD-PARTY-NOTICES.md](./THIRD-PARTY-NOTICES.md). This project is **not** an OSI-approved Open Source project.
On the recorded setup, Codex works with Qwen3.8 AD-4.85 and the native oMLX Nano Q4 model, but does not successfully connect to or use AtomicChat Nano MXFP4 even after the model starts through the oMLX/Splash router. The root cause is not confirmed; earlier `Invalid Mistral conversation` and rejected Chat Completions requests are diagnostic clues, not a proven explanation. See [CODEX-COMPATIBILITY.md](./CODEX-COMPATIBILITY.md) for the tested matrix and a cautious isolation procedure.

## Upstream references

- [Splash repository](https://github.com/incoai/splash)
- [Splash PR #1312](https://github.com/incoai/splash/pull/1312)
- [AtomicChat NemoChonk Nano GGUF model page](https://huggingface.co/AtomicChat/NemoChonk-Nano-95B-A7B-Preview-Uncensored-GGUF)
- [Project compatibility scripts](./scripts/)

## Attribution and licensing

Splash and its upstream source files remain governed by their own licenses. The scripts and documentation authored for this project are subject to the custom source-available terms in [LICENSE.md](./LICENSE.md), including the Anthropic exclusion in [NOTICE-ANTHROPIC.md](./NOTICE-ANTHROPIC.md). Splash-derived fragments in the F16 patch remain under Apache 2.0; see [THIRD-PARTY-NOTICES.md](./THIRD-PARTY-NOTICES.md). This project is **not** an OSI-approved Open Source project.
