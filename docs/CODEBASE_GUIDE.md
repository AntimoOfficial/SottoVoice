# 代码结构与技术栈

本文用于回答三个问题：SottoVoice 如何工作、代码应从哪里读、修改某项行为应进入哪个模块。

## 1. 工程定位

SottoVoice 不是从零开发的输入法框架，而是基于 VoiceInk 的原生 macOS 应用。当前产品身份、bundle identifier、Xcode 工程、scheme 与可执行产物已经统一为 SottoVoice；部分源码目录和内部类型仍沿用上游命名，用来保留清晰的继承边界。

当前日常主路径是：

```text
模式快捷键
→ Core Audio 录音
→ 本地 whisper.cpp 识别
→ 文本过滤与术语处理
→ 本地 Qwen3-0.6B 保守整理
→ 剪贴板与当前光标
→ SwiftData 历史记录
```

`VoiceInk/Transcription/Cloud`、部分 `Streaming` 实现和助手能力来自上游。它们仍可编译，但不是 SottoVoice 当前本地闭环的必要运行路径。

## 2. 技术栈

| 层次 | 技术 | 当前职责 |
| --- | --- | --- |
| 平台 | macOS 14.4 及以上 | 菜单栏、权限、全局事件、剪贴板与窗口管理 |
| 语言 | Swift，工程设置为 Swift 5 | 应用、业务逻辑、并发和系统集成 |
| 界面 | SwiftUI 与 AppKit | 设置页、录音浮层、菜单栏和系统窗口 |
| 并发 | Swift Concurrency、`async`、`await`、`MainActor` | 录音状态、模型推理、服务启动与 UI 协调 |
| 音频 | Core Audio、AVFoundation | 麦克风设备管理、WAV 录制和音量计 |
| 全局快捷键 | Core Graphics Event Tap、AppKit 键盘事件 | 捕获并抑制语言模式快捷键 |
| 本地 ASR | `whisper.cpp` XCFramework | 在进程内运行多语言 Whisper 推理 |
| 本地整理 | 静态 `llama.cpp`、Qwen3-0.6B GGUF | 通过回环地址执行非思考模式的保守文本整理 |
| 持久化 | SwiftData、UserDefaults | 历史、词典、指标、模式和偏好设置 |
| 文本注入 | `NSPasteboard`、`CGEvent`、可选 AppleScript | 将结果保留到剪贴板并粘贴到当前光标 |
| 日志 | OSLog | 初始化、录音、转录、模型与粘贴诊断 |
| 构建 | Xcode、`xcodebuild`、Make、CMake、Bash | 编译应用、Whisper 与本地 Qwen 运行时 |
| 测试 | Swift Testing | 六语言契约、配置编解码、默认 provider 与权限复查状态 |

## 3. 运行时架构

```mermaid
flowchart LR
    A[ModeShortcutManager] --> B[RecordingShortcutManager]
    B --> C[VoiceInkEngine]
    C --> D[Recorder]
    C --> E[ModeRuntimeConfiguration]
    D --> F[TranscriptionPipeline]
    E --> F
    F --> G[TranscriptionServiceRegistry]
    G --> H[WhisperTranscriptionService]
    F --> I[AIEnhancementService]
    I --> J[EmbeddedLLMService]
    J --> N[Qwen3-0.6B]
    F --> K[TranscriptionDelivery]
    K --> L[CursorPaster]
    F --> M[SwiftData]
```

### 3.1 启动与依赖装配

`VoiceInk/VoiceInk.swift` 是应用入口。它完成 SwiftData 容器创建、模型管理器初始化、`VoiceInkEngine` 组装、快捷键管理器创建，以及 SottoVoice 六语言默认配置安装。

这里采用显式依赖装配，没有单独的依赖注入框架。核心对象由入口创建后传给下游服务。

### 3.2 快捷键与模式解析

`ModeShortcutManager` 读取已启用模式的快捷键，并由 `ShortcutMonitor` 安装全局 Event Tap。快捷键事件交给 `RecordingShortcutManager`，最终调用 `VoiceInkEngine.toggleRecord`。

模式不是单一语言标签。`ModeConfig` 同时保存：

- ASR 语言代码
- Whisper 初始提示
- 术语表
- ASR 模型
- 整理提供方与模型
- 整理提示词
- 输出方式与自动发送行为

`ModeRuntimeConfiguration` 在每次录音开始时把持久化配置解析为不可变的转录、整理与输出运行参数，避免处理中途读取到变化的全局状态。

### 3.3 录音

`Recorder` 管理设备选择、音频硬件准备、开始与停止录音、媒体暂停和音量计。底层 `CoreAudioRecorder` 将音频写入 WAV 文件，并可向流式服务提供音频块。

录音文件保存在应用支持目录的 `Recordings` 子目录。`VoiceInkEngine` 维护录音状态机，并把停止后的音频交给转录流水线。

### 3.4 转录流水线

`TranscriptionPipeline.run` 是最重要的业务主干，顺序为：

```text
选择转录服务
→ ASR
→ 输出过滤
→ 分段与格式化
→ 词语替换
→ 本地 Qwen 整理
→ 输出投递
→ 保存记录与耗时
```

`TranscriptionServiceRegistry` 根据模型提供方选择具体服务。当前六语言默认模型走 `WhisperTranscriptionService`，后者加载本地 GGUF 模型，将模式的 `language` 与 `prompt` 传入 `whisper.cpp`。

整理阶段失败时，流水线记录错误，但继续使用 ASR 文本。该降级行为是日常可用性的硬约束。

### 3.5 文本整理

`AIEnhancementService` 负责构造整理请求、注入术语和有限上下文、调用模型并过滤输出。`ModeRuntimeResolver` 固定解析为 `SottoVoice Local` 与 Qwen3-0.6B，因此旧模式或残留 API key 不能把整理请求切回云端。

`EmbeddedLLMService` 管理应用内置的 `llama-server`：

- 应用启动后在后台预热；若预热尚未完成，第一次整理请求复用同一启动任务
- 服务冷启动单独使用 30 秒就绪预算，单次整理请求默认使用 15 秒超时
- 仅监听 `127.0.0.1:49321`
- 加载应用支持目录中的 `qwen3-0.6b.gguf`
- 使用低温度与非思考模式
- 应用退出时终止

应用与 `llama-server` 之间使用回环地址上的 OpenAI 兼容 JSON 接口，请求不离开本机。Qwen 缺失、启动失败、请求失败或超时时，上层使用 ASR 原文继续投递。

### 3.6 文本投递

`TranscriptionDelivery` 选择最终文本并调用 `CursorPaster`。`CursorPaster` 先写入 `NSPasteboard`，再通过 `CGEvent` 发送 Command 加 V；用户也可以选择 AppleScript 路径。

SottoVoice 默认不恢复旧剪贴板，因此最终文本在粘贴后仍留在剪贴板。辅助功能权限不足时，粘贴命令失败，但文本不会丢失。

## 4. 目录地图

| 路径 | 作用 |
| --- | --- |
| `VoiceInk/VoiceInk.swift` | 应用入口、SwiftData 和核心服务装配 |
| `VoiceInk/AppDelegate.swift` | macOS 生命周期与退出清理 |
| `VoiceInk/SottoVoice` | SottoVoice 自有默认配置与迁移入口 |
| `VoiceInk/Transcription/Engine` | 录音状态机、服务注册、主流水线和输出投递 |
| `VoiceInk/Transcription/Whisper` | `whisper.cpp` 桥接、模型管理和本地 ASR |
| `VoiceInk/Transcription/Processing` | 标点、分段、填充词和替换规则 |
| `VoiceInk/Services/AIEnhancement` | 整理服务抽象、内置 LLM、输出过滤和上游可选提供方 |
| `VoiceInk/Modes` | 模式模型、持久化、运行参数、触发条件和编辑界面 |
| `VoiceInk/Shortcuts` | 全局快捷键存储、监听与录音动作 |
| `VoiceInk/Paste` | 剪贴板快照、文本注入和粘贴策略 |
| `VoiceInk/Models` | SwiftData 与通用领域模型 |
| `VoiceInk/Views` | SwiftUI 界面、AppKit 面板和设置页 |
| `VoiceInk/Services` | 设备、词典、历史、日志、导入导出等横向能力 |
| `SottoVoiceTests` | 不依赖系统授权交互的自动化测试 |
| `script` | 构建运行、测试和模型安装入口 |
| `docs` | 产品边界、上游选型和代码导览 |

## 5. SottoVoice 自有代码

理解本项目相对上游的变化，优先看以下文件：

| 文件 | 关键变化 |
| --- | --- |
| `VoiceInk/SottoVoice/SottoVoiceDefaults.swift` | 六语言模式、快捷键、ASR 提示、整理提示词和术语表 |
| `VoiceInk/Modes/ModeConfig.swift` | 新增 `transcriptionPrompt` 与 `terminology` 持久化字段 |
| `VoiceInk/Modes/ModeRuntimeConfiguration.swift` | 将分语言提示和术语注入实际运行参数 |
| `VoiceInk/Services/AIEnhancement/AIService.swift` | 整理服务抽象与本地 provider 状态 |
| `VoiceInk/Services/AIEnhancement/EmbeddedLLMService.swift` | 无 Ollama 的本地 Qwen 运行时 |
| `VoiceInk/Services/AIEnhancement/AIEnhancementService.swift` | 内置提供方调用和失败映射 |
| `VoiceInk/Transcription/Engine/TranscriptionPipeline.swift` | 整理失败回退与最终文本选择 |
| `VoiceInk/Paste/CursorPaster.swift` | 粘贴后保留最终文本到剪贴板 |
| `Makefile` | 构建固定版本的 Whisper 与 llama.cpp，并校验 Qwen 模型 |
| `script/build_and_run.sh` | 唯一构建、装配、签名和启动入口 |
| `script/install_local_model.sh` | Qwen 模型安装与完整性校验 |

Xcode 的 Debug target 也可直接构建。工程中的预构建阶段调用 `make setup`，后构建阶段负责装配 `llama-server`；共享 scheme 在构建结束后以 Bundle ID 写入显式 designated requirement。它不需要额外证书或钥匙串，同时能让 TCC 以稳定要求识别连续构建。

## 6. 数据边界

| 数据 | 存储方式 |
| --- | --- |
| 转录历史 | SwiftData `default.store` |
| 个人词典和替换规则 | SwiftData `dictionary.store` |
| 性能指标 | SwiftData `stats.store` |
| 模式与应用偏好 | UserDefaults |
| 录音文件 | 应用支持目录 `Recordings` |
| Whisper 模型 | 应用支持目录 `WhisperModels` |
| Qwen 模型和服务日志 | 应用支持目录 `LocalLLM` |

上述应用支持目录使用 `com.sottovoice.SottoVoice`。启动时会从上游旧目录 `com.prakashjoshipax.VoiceInk` 复制既有模型、录音与 SwiftData store，用于平滑迁移。

## 7. 依赖边界

### 7.1 日常闭环必需

- Apple 系统框架
- `whisper.cpp`
- Whisper 模型文件
- 静态 `llama.cpp` 运行时
- Qwen3-0.6B GGUF

原始音频、Whisper 识别、整理文本、提示和显式启用的有限上下文均留在本机。系统不需要 API key、Ollama 或独立常驻服务。

### 7.2 Xcode target 仍链接的上游 Swift Package

| Package | 用途 |
| --- | --- |
| `swift-atomics` | 模型状态的原子访问 |
| `Zip` | 模型压缩包处理 |
| `LaunchAtLogin` | 登录时启动 |
| `Sparkle` | 上游自动更新能力 |
| `MediaRemoteAdapter` | 录音期间暂停与恢复系统媒体 |
| `FluidAudio` | 上游可选本地 ASR 与流式能力 |
| `LLMkit` | 上游可选云端模型客户端 |
| `SelectedTextKit` | 选中文本上下文读取 |
| `MarkdownUI` | Markdown 界面渲染 |

这些包随应用编译，不等于日常路径会访问网络或启动外部服务。当前 target 仍保留它们，是复用成熟上游能力的代价；核心本地闭环不依赖其中的云端提供方。

## 8. 推荐阅读顺序

1. `README.md`：产品目标、运行方式和当前状态。
2. `docs/PROJECT_SPEC.md`：范围、约束和验收条件。
3. `docs/UNDERSTANDING_SOTTOVOICE.md`：按一次听写的生命周期建立整体理解。
4. `VoiceInk/SottoVoice/SottoVoiceDefaults.swift`：六语言产品定义。
5. `VoiceInk/VoiceInk.swift`：对象如何被创建和连接。
6. `VoiceInk/Transcription/Engine/VoiceInkEngine.swift`：录音状态机。
7. `VoiceInk/Transcription/Engine/TranscriptionPipeline.swift`：一次听写如何完成。
8. `AIEnhancementService.swift`、`EmbeddedLLMService.swift` 与 `CursorPaster.swift`：本地整理和最终注入。

完成这条路径后，再按需要阅读 `Views`、`History`、`Dictionary` 或上游可选服务。

## 9. 修改入口索引

| 目标 | 主要入口 |
| --- | --- |
| 增加或调整语言模式 | `SottoVoiceDefaults.swift` 与对应测试 |
| 改变 ASR 语言或提示 | `ModeConfig`、`ModeRuntimeConfiguration`、`WhisperTranscriptionService` |
| 更换本地整理模型 | `EmbeddedLLMService`、`install_local_model.sh`、`SottoVoiceDefaults` |
| 调整整理边界 | 六语言 cleanup prompt、`AIEnhancementOutputFilter`、流水线回退逻辑 |
| 改变快捷键行为 | `ModeShortcutManager`、`ShortcutMonitor`、`RecordingShortcutManager` |
| 改变粘贴与剪贴板行为 | `TranscriptionDelivery`、`CursorPaster`、`ClipboardManager` |
| 改变历史数据 | `Models/Transcription.swift` 与 SwiftData 容器配置 |
| 改变构建依赖 | `Makefile` 与 `script/build_and_run.sh` |

## 10. 当前工程边界

- 可执行文件名为 `SottoVoice.app`。
- bundle identifier 与应用支持目录使用 `com.sottovoice.SottoVoice`。
- 许可证继承 VoiceInk 的 GPL-3.0。
- Swift Package 中存在跟随 `main` 或 `master` 分支的上游依赖，原生推理依赖则已固定提交。
- 真实麦克风、辅助功能和跨应用粘贴依赖 macOS TCC 授权，不能由无头测试完整替代。
