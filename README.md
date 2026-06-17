# SottoVoice

SottoVoice 是一个面向个人长期使用的 macOS 语音输入工具。它通过全局快捷键启动录音，在设备本地使用 Whisper 识别，再由本地 Qwen3-0.6B 轻度整理文本，最后将结果写入当前光标位置并同步到剪贴板。

当前工程基于 [VoiceInk](https://github.com/Beingpax/VoiceInk) 的原生 macOS 代码继续开发。选择现有基座，是为了复用已经验证的录音、全局快捷键、辅助功能权限、Whisper 模型管理、模式系统、个人词典和文本注入能力，将主要工作集中在多语言稳定性与个人工作流上。

## 短期目标

短期版本只解决一个问题：在 macOS 上形成可每天使用的本地听写闭环。

```text
语言快捷键
    ↓
录音
    ↓
本地 Whisper 识别
    ↓
本地 Qwen3-0.6B 保守整理
    ↓
写入当前光标并保留到剪贴板
```

首批语言模式包括：

| 模式 | ASR 语言代码 | 独立配置 |
| --- | --- | --- |
| 中文 | `zh` | 快捷键、提示词、术语表 |
| 日语 | `ja` | 快捷键、提示词、术语表 |
| 英语 | `en` | 快捷键、提示词、术语表 |
| 法语 | `fr` | 快捷键、提示词、术语表 |
| 韩语 | `ko` | 快捷键、提示词、术语表 |
| 越南语 | `vi` | 快捷键、提示词、术语表 |

整理模型只处理标点、大小写、分段、重复词和明显识别错误，不改写事实、语气与表达意图。整理服务不可用时，应用直接使用 ASR 原文，避免阻断输入。

## 当前状态

- 已选定 VoiceInk 作为原生 Swift 基座，并将当前产品身份统一迁移为 SottoVoice
- 已内置中文、日语、英语、法语、韩语和越南语六套模式
- 每个模式独立保存快捷键、ASR 语言、Whisper 提示、整理提示词与术语表
- 默认 ASR 为 `ggml-large-v3-turbo-q5_0`，默认整理模型为 `Qwen3-0.6B`
- 已完成仓库内 Whisper XCFramework、静态 `llama-server`、应用编译与本地启动
- 已支持在 Xcode 中直接使用 Debug scheme 构建，无需 Apple Developer 证书
- 已通过六语言配置和模式数据编解码单元测试
- 已从最终应用包加载 Qwen GGUF 完成越南语整理烟雾测试；测试句保留声调符号与 `SottoVoice` 专名，模型请求约 `232 ms`
- 开发机已安装 Whisper 与 Qwen3 模型；首次日常使用仍需在系统界面授予麦克风和辅助功能权限

当前可执行产物、bundle identifier 与应用支持目录均使用 SottoVoice。应用启动时会从上游旧目录 `~/Library/Application Support/com.prakashjoshipax.VoiceInk` 复制既有模型、录音和 SwiftData store 到新目录，避免迁移时丢失本地数据。

## 技术边界

- 平台：macOS 14.4 或更高版本
- 客户端：Swift、SwiftUI、AppKit、SwiftData
- ASR：本地 Whisper，基于 `whisper.cpp`
- 文本整理：本地 Qwen3-0.6B，通过应用托管的静态 `llama-server` 运行
- 文本注入：剪贴板配合辅助功能事件或 AppleScript
- 数据：音频、ASR 原文、整理提示和整理结果均留在本机
- 许可证：继承上游 GPL-3.0

## 构建

首次构建需要完整 Xcode，并会构建 `whisper.cpp` XCFramework、静态 `llama-server` 与解析 Swift Package 依赖。构建脚本会复用已经安装的 Qwen；仅在模型缺失时下载官方 GGUF。系统不要求 Ollama、Homebrew 模型服务或常驻后台守护进程。

```bash
./script/build_and_run.sh
```

统一脚本完成旧进程终止、本地签名构建与应用启动。Codex 桌面端的 `Run` 动作也指向该脚本。

完整构建流程、产物位置与清理方式见 [构建说明](BUILDING.md)。

## 首次运行

1. 运行 `./script/build_and_run.sh`，脚本会准备本地 Whisper 运行时。
2. 按应用引导授予麦克风和辅助功能权限。
3. 确认转录模型为 `Large v3 Turbo (Quantized)`。
4. 在任意文本输入框中使用下列快捷键开始听写，再次按下相同快捷键结束录音。

| 语言 | 默认快捷键 |
| --- | --- |
| 中文 | `Control + Option + 1` |
| 日语 | `Control + Option + 2` |
| 英语 | `Control + Option + 3` |
| 法语 | `Control + Option + 4` |
| 韩语 | `Control + Option + 5` |
| 越南语 | `Control + Option + 6` |

Whisper 模型目录为：

```text
~/Library/Application Support/com.sottovoice.SottoVoice/WhisperModels
```

Qwen 模型目录为：

```text
~/Library/Application Support/com.sottovoice.SottoVoice/LocalLLM
```

旧版 VoiceInk 目录仅作为自动迁移来源读取。

本地整理不需要 API key。Qwen 不可用或超时时，应用跳过整理并插入 ASR 原文。辅助功能权限不可用时，最终文本仍保留在剪贴板。

## 依赖边界

日常运行的核心推理依赖为应用内的 `whisper.cpp`、Whisper 模型、静态 `llama-server` 与 Qwen3-0.6B GGUF。`llama.cpp` 是运行 Qwen 的本地推理引擎，不是 Ollama，也不会作为独立常驻服务安装。Xcode 工程仍继承 VoiceInk 的若干 Swift Package，用于快捷键、辅助功能、更新、历史界面和上游可选能力；它们随应用构建，不要求用户另外启动服务。

## 理解代码

[理解 SottoVoice 教程](docs/UNDERSTANDING_SOTTOVOICE.md) 从一次听写的生命周期出发，解释运行时、配置、权限、依赖和调试方法。[代码结构与技术栈](docs/CODEBASE_GUIDE.md) 则作为目录职责与修改入口索引。阅读代码时应先沿着以下路径理解闭环：

```text
SottoVoiceDefaults
→ ModeShortcutManager
→ VoiceInkEngine
→ TranscriptionPipeline
→ WhisperTranscriptionService
→ 本地 Qwen3-0.6B
→ TranscriptionDelivery
→ CursorPaster
```

`VoiceInk/Transcription/Cloud`、部分流式服务和助手界面属于上游保留能力，不是当前本地日常听写主路径。

## 验证

构建并确认应用进程启动：

```bash
./script/build_and_run.sh --verify
```

运行不依赖系统授权交互的单元测试：

```bash
./script/test.sh
```

## 项目基准

完整范围、模式契约、隐私原则、验收条件与后续路线见 [项目说明](docs/PROJECT_SPEC.md)。系统化学习入口见 [理解 SottoVoice 教程](docs/UNDERSTANDING_SOTTOVOICE.md)。代码组织与技术实现见 [代码结构与技术栈](docs/CODEBASE_GUIDE.md)。上游候选与选型依据见 [上游项目评估](docs/UPSTREAM_EVALUATION.md)。

`PROJECT_SPEC.md` 是产品与实现决策的对齐基准；`CODEBASE_GUIDE.md` 是开发阅读入口；`UPSTREAM_EVALUATION.md` 解释工程基座为何采用 VoiceInk。

## 上游与许可证

SottoVoice 基于 Beingpax 开源的 [VoiceInk](https://github.com/Beingpax/VoiceInk)，并保留其 GPL-3.0 许可证。原始版权与许可证文本见 [LICENSE](LICENSE)。
