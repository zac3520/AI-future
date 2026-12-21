<!-- Copyright (c) 2026 zac3520. See LICENSE.md and NOTICE-ANTHROPIC.md. -->

# Codex App Compatibility Notes — AtomicChat NemoChonk Nano

**Status date: 2026-12-21**

This document records one real Apple Silicon test setup. It is a troubleshooting note, not a claim that every Codex version or every AtomicChat Nano installation behaves the same way.

## Chinese

### 当前实测结果

测试组合：

- Apple Silicon MacBook Pro M5 Max, 128 GB unified memory
- oMLX 0.8.7
- AtomicChat NemoChonk Nano 95B-A7B Preview Uncensored MXFP4 MoE GGUF
- Splash experimental source checkout pinned to `187e47e675ffcf6018ad8d8be799e12ef3d3781d3` (Splash PR #1312)
- oMLX dual-route Splash Router

| 模型 / 客户端 | 本次测试观察 |
|---|---|
| Qwen3.8 AD-4.85 + Codex | 可以连接并使用 |
| NemoChonk Nano Q4 (oMLX native engine) + Codex | 可以连接并使用 |
| AtomicChat Nano MXFP4 + oMLX/Splash | 模型可以成功启动；服务端加载成功 |
| AtomicChat Nano MXFP4 + Codex | Codex 仍无法正常连接或使用 |

**不要把“模型成功加载”与“Codex 客户端兼容”当成同一件事。** 本次环境已验证 Atomic Nano 能由 oMLX Router 转交给 PR #1312 版 Splash 并启动；但 Codex 对这一路模型的访问仍未通过。

### 已观察到的错误线索

此前在同一套实验环境的诊断中，曾出现过：

```text
Invalid Mistral conversation
```

以及 `POST /v1/chat/completions` 请求被拒绝的记录。Codex 与本地 OpenAI-compatible 服务之间可能涉及 Responses API、Chat Completions 转换、Mistral/Tekken 对话格式或工具消息顺序等兼容边界。

这些只是排查线索，**目前没有足够证据认定其中任何一项就是这次 Codex 连接失败的唯一原因**。也不能据此断言是 Codex、oMLX、Splash PR #1312 或 AtomicChat 模型单方面的缺陷。

### 建议排查顺序

1. 先确认 oMLX 中 Atomic Nano 状态为 Ready，并确认 Splash 子进程仍在运行。
2. 用一个简单、支持 OpenAI-compatible Chat Completions 的客户端，向同一 oMLX 服务发送单轮纯文本请求；先不要启用工具调用。
3. 若单轮请求成功，再依次测试多轮对话、system/developer 消息和工具调用。
4. 对照 Codex 的请求端点及 oMLX/Splash 日志，区分连接失败、HTTP 状态错误和模型协议解析错误。
5. 分享日志时删除 API key、Authorization header、私有路径和个人数据。

在兼容性问题解决前，本次测试者继续使用 AD-4.85 或 Nano Q4 作为 Codex 后端；Atomic Nano 则单独通过已验证的服务端路径测试。此为当前环境的实际规避方式，不代表所有用户都必须采用相同配置。

### 需要收集的最小诊断信息

- Codex App 版本及所用 provider 配置类型（不要公开密钥）
- Codex 请求失败时的 HTTP 状态码和错误正文
- 对应时间段的 oMLX server log
- 对应 Atomic Nano 的 Splash log
- 同一模型通过直接 Chat Completions 请求是否成功

没有这些对照信息前，不应把“Codex 连不上 Atomic”简化成模型加载失败。

## English

On the recorded M5 Max / 128 GB setup with oMLX 0.8.7 and the pinned Splash PR #1312 build, AtomicChat Nano MXFP4 can be loaded by the oMLX dual-route router. In the same setup, Codex works with Qwen3.8 AD-4.85 and the native oMLX Nano Q4 model, but does not successfully connect to or use AtomicChat Nano MXFP4.

This is an observed client-compatibility limitation, not a confirmed root cause or a universal statement about all Codex releases. Earlier diagnostic logs included `Invalid Mistral conversation` and rejected `POST /v1/chat/completions` requests; these are investigation clues only.

To isolate the layer involved, first verify that the model is Ready, then test a single-turn plain-text Chat Completions request with a separate compatible client. Add multi-turn history and tool calls only after that passes. Compare the Codex HTTP error with the matching oMLX and Splash logs, and redact credentials before sharing diagnostics.

Until a reproducible minimal request identifies the incompatibility, do not claim that Codex support for AtomicChat Nano is confirmed. The current tested workaround is to use AD-4.85 or Nano Q4 for Codex and test Atomic Nano through a separately verified client path.
