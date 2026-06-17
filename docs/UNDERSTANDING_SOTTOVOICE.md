# 理解 SottoVoice：零基础入门指南

## 开始之前：这个应用是做什么的？

想象一个场景：你正在写文档，但不想打字。你按下键盘上的一个组合键，开始说话，松开按键——你说的内容就自动出现在光标位置。

这就是 SottoVoice。它是一个运行在 Mac 上的语音输入工具。和 Siri 不同的是：
- 它不联网，所有处理都在你的电脑上完成
- 它不做任何「智能回复」，只把你说的内容原样转成文字
- 它支持六种语言，每种语言有独立的快捷键

本教程假设你从未接触过这个项目。我们会从一个具体的例子出发，一步一步理解整个系统。

---

## 第一部分：跟着一次听写走一遍

让我们用一个具体的例子。假设你现在打开了备忘录，光标在一个空白行上闪烁。

### 步骤 1：你按下 Control + Option + 3

这是「英语听写」的快捷键。

此时发生了一件事：macOS 系统检测到你按下了这个组合键。

负责这件事的代码在 `VoiceInk/Shortcuts/ShortcutMonitor.swift`。它是一个「键盘监听器」——可以理解为在系统层面装了一个传感器，无论你正在使用哪个应用，它都能感知到你按了什么键。这个传感器利用的是 macOS 提供的一个底层机制，叫做 **CGEvent Tap**（Core Graphics 事件拦截）。

不过，`ShortcutMonitor` 只是一个「耳朵」。它听到按键后，需要知道「这个按键对应什么操作」。于是它把事件传递给了 `RecordingShortcutManager`（`VoiceInk/Shortcuts/RecordingShortcutManager.swift`）。

`RecordingShortcutManager` 检查：这个按键是哪个模式的快捷键？找到了——是英语模式。于是它调用应用的「大脑」：`VoiceInkEngine`。

> **小结**：快捷键 → ShortcutMonitor（监听） → RecordingShortcutManager（查表） → VoiceInkEngine（执行）

### 步骤 2：VoiceInkEngine 开始录音

`VoiceInkEngine` 在 `VoiceInk/Transcription/Engine/VoiceInkEngine.swift` 中。它是整个应用的中枢，负责协调所有操作。

此刻它做三件事：

**第一，切换自己的状态。** 它内部有一个「状态机」，用代码表示就是：

```
空闲(idle) → 正在启动(starting) → 正在录音(recording)
```

这确保了：如果录音已经开始，你再按快捷键，它知道应该「停止」而不是「重新开始」。

**第二，创建一个 WAV 音频文件。** 录音需要把声音存到硬盘上。它在一个特定目录下创建文件：

```
~/Library/Application Support/com.sottovoice.SottoVoice/Recordings/
```

（`~` 表示你的用户主目录；旧版上游目录 `com.prakashjoshipax.VoiceInk` 会在启动时自动迁移到 SottoVoice 目录。）

**第三，启动麦克风。** 它调用 `Recorder`（`VoiceInk/Recorder.swift`），后者使用 macOS 的 **Core Audio** 框架开始采集音频。底层的录音实现在 `CoreAudioRecorder.swift` 中，它会持续把麦克风数据写入刚才创建的 WAV 文件。

同时，屏幕上会出现一个小小的录音提示窗口——这是 `RecorderUIManager` 负责的，让你知道「正在录音」。

> **小结**：VoiceInkEngine 切换状态 → 创建音频文件 → 启动麦克风录音 → 显示录音提示

### 步骤 3：你说话，然后再次按下 Control + Option + 3

你说了一句话：“Today I want to talk about machine learning”。

然后你再次按下相同的快捷键（或者松开按键，取决于设置）。

`ShortcutMonitor` → `RecordingShortcutManager` → `VoiceInkEngine` 这条链路再次触发。但这次，`VoiceInkEngine` 发现自己的状态是 `recording`，所以它知道：用户想停止录音。

它做两件事：

**第一，停止录音。** 麦克风关闭，WAV 文件保存完毕。

**第二，在数据库中创建一条「转录记录」。** 这是一个 `Transcription` 对象（定义在 `VoiceInk/Models/Transcription.swift`），用来追踪这次听写的全过程：什么时候开始的、用了哪个语言模式、识别出的文本是什么、花了多长时间。数据库用的是 **SwiftData**（Apple 的持久化框架），数据存在你的电脑上，不会上传到任何地方。

**第三，把音频文件和一个「模式快照」交给流水线。** 这是最关键的一步。接下来进入步骤 4。

> **小结**：再次按键 → 停止录音 → 创建数据库记录 → 启动处理流水线

### 步骤 4：Whisper 把语音转成文字

现在，WAV 音频文件和英语模式的配置被一起交给了 **TranscriptionPipeline**（`VoiceInk/Transcription/Engine/TranscriptionPipeline.swift`）。这是整个代码库最重要的文件。

流水线的第一步是 **ASR**（自动语音识别）。这是 Whisper 的工作。

Whisper 是 OpenAI 发布的一个开源语音识别模型。SottoVoice 通过 `whisper.cpp`（一个 C++ 实现的 Whisper 推理引擎，编译成了一个叫 XCFramework 的库）在应用内部运行它。模型文件是一个约 547 MB 的 `.gguf` 文件，存放在：

```
~/Library/Application Support/com.sottovoice.SottoVoice/WhisperModels/
```

关键是 `WhisperTranscriptionService`（`VoiceInk/Transcription/Whisper/WhisperTranscriptionService.swift`）被调用时，它收到了两个重要参数：

- **`language: "en"`** —— 明确告诉 Whisper 「这是英语」，不要自动猜测。
- **`prompt: "Natural English dictation with product names and technical terminology."`** —— 告诉 Whisper 「这里面可能有产品名称和技术术语，注意识别」。

为什么要明确指定语言？因为如果让 Whisper 自动检测，它可能在短句上猜错，导致识别质量下降。这是 SottoVoice 的一个核心设计原则：**每种语言独立配置，不依赖自动检测**。

Whisper 处理完毕后，返回一段文本，比如：

```
"today i want to talk about machine learning"
```

这是一段「原始识别文本」——没有标点、大小写可能不对、可能有口吃或重复。

> **小结**：Whisper（本地）← WAV 音频 + 语言代码 + 提示词 → 原始文本

### 步骤 5：文本基础清理

Whisper 返回的原始文本还不能直接用。流水线做几步基础清理（都在 `TranscriptionPipeline.run()` 方法中）：

1. **基础过滤**（`TranscriptionOutputFilter.filter`）—— 去除明显的乱码和无关输出。
2. **段落格式化**（`ParagraphFormatter.format`）—— 加上合理的断句和空白。
3. **个人词典替换**（`WordReplacementService.applyReplacements`）—— 如果你在设置里添加了替换规则，比如“ml” → “machine learning”，会在这里生效。
4. **大小写与标点清理**（`TranscriptionOutputFilter.applyCleanupPreferences`）—— 修正大小写，处理标点符号偏好。

此时文本变成了：

```
"Today I want to talk about machine learning."
```

这个结果同时被写入数据库的 `Transcription.text` 字段。

这里要理解一个关键设计：如果后续步骤失败，**这个文本就是最低保障**。它已经在数据库里了，不会丢失。

> **小结**：基础清理四步 → 得到「保障文本」 → 写入数据库

### 步骤 6：Qwen3 做保守整理（可选，失败可跳过）

现在文本还不够自然。比如，Whisper 可能把 “SottoVoice” 识别成了 “sotto voice”，口语中的「嗯……那个……」可能被识别为 “um uh”。

这时候需要一个「语言模型」来做轻度整理。SottoVoice 用的是 **Qwen3-0.6B**，一个非常小的语言模型（0.6B = 6 亿参数，相比之下 ChatGPT 有数千亿）。小的好处是：能在普通 Mac 上本地运行，不需要昂贵显卡。

**关键架构决策**：早期版本依赖 Ollama（一个第三方模型运行工具）。现在改成了应用内嵌一个 `llama-server` 程序，直接加载 Qwen 模型，不依赖任何外部服务。

这个内嵌运行时的代码在 `EmbeddedLLMService`（`VoiceInk/Services/AIEnhancement/EmbeddedLLMService.swift`）。

它的工作方式：

1. 应用启动时，在后台启动一个 `llama-server` 子进程（一个独立的命令行程序，嵌入在应用包里）。
2. 这个 server 只监听 `127.0.0.1:49321`——“127.0.0.1” 是本机地址，外部网络无法访问。
3. 当需要整理文本时，应用通过 HTTP 请求（类似浏览器访问网页）把文本发给这个 server，server 返回整理结果。
4. 如果 server 还没准备好、模型文件缺失、或者请求超时——**不阻塞，直接使用步骤 5 的文本**。

整理提示词（告诉 Qwen 该怎么改）是：

```
Task: Conservatively clean up English dictation.
- Correct punctuation, capitalization, spelling, paragraph breaks, and obvious recognition errors.
- Remove only fillers, repetitions, and abandoned self-corrections.
- Preserve meaning, tone, register, uncertainty, names, numbers, and technical terms.
- Preserve code, commands, URLs, and acronyms exactly.
- Do not translate, summarize, answer, expand, or make the wording more formal than the source.
- Output only the cleaned transcription. Do not add explanations, labels, or quotation marks.
```

关键点：**只做保守修正**。不改写意思、不扩展内容、不改变语气。如果你说了一个不完整的句子，它不会帮你补全。这是 SottoVoice 和 AI 写作助手的核心区别。

Qwen 的原始输出可能包含 `{think}` 思考块（模型「自言自语」的内部推理）。`AIEnhancementOutputFilter`（`VoiceInk/Services/AIEnhancement/AIEnhancementOutputFilter.swift`）负责把这些移除，只保留真正的文本。

整理成功后，文本变为：

```
"Today I want to talk about machine learning."
```

（假想中 Whisper 识别出了 “wanna” 被修正为 “want to”，标点也被加上了）

这个结果被写入数据库的 `Transcription.enhancedText` 字段。

如果整理失败（Qwen 没启动、超时、返回垃圾文本），`finalText` 保持为步骤 5 的文本，错误被记录到日志，用户不会丢失任何东西。

> **小结**：本地 Qwen 轻度整理（可跳过） → 过滤思考块 → 成功则替换，失败则保留原文

### 步骤 7：把文本送到光标位置

现在有了最终文本，需要把它「粘贴」到备忘录的光标位置。

负责这个的是 `CursorPaster`（`VoiceInk/Paste/CursorPaster.swift`）。它的操作顺序是：

1. **把文本写入系统剪贴板**（`NSPasteboard.general`）—— 就像你按了 Cmd+C。
2. **等待一小段时间**（让系统确认剪贴板已更新）。
3. **模拟按下 Cmd+V**（通过 `CGEvent`）—— 就像你手动粘贴。

SottoVoice 的默认设置是**不恢复旧剪贴板内容**。这意味着：粘贴完成后，你说的话仍然留在剪贴板里，可以再次粘贴到别处。

如果模拟粘贴失败了怎么办？最常见的原因是 macOS 的**辅助功能权限**没有授予。在这种情况下，`CGEvent` 无法模拟按键，但文本已经存在于剪贴板中。你手动按 Cmd+V 就能粘贴。应用不会因为权限问题而丢失你的文本。

> **小结**：文本写入剪贴板 → 模拟 Cmd+V → 权限不足时手动粘贴仍可恢复

### 步骤 8：保存历史

最后一步，`TranscriptionPipeline` 把完整的转录记录保存到 SwiftData 数据库。这条记录包含：

| 数据 | 含义 |
| --- | --- |
| 原始识别文本 | Whisper 的输出 |
| 整理后文本 | Qwen 的输出（如果有） |
| 实际投递文本 | 最终粘贴到光标的内容 |
| 使用的模式名 | “English Dictation” |
| ASR 模型 | ggml-large-v3-turbo-q5_0 |
| 各阶段耗时 | 识别花了多久、整理花了多久 |

这些数据存在你的电脑上，用于将来回顾、诊断问题，或者未来可能做的模型微调。

> **小结**：完整记录写入本地数据库 → 一次听写结束

### 完整流程回顾

```
你按下 Control+Option+3
    ↓
ShortcutMonitor 检测到按键
    ↓
RecordingShortcutManager 查找对应模式（英语）
    ↓
VoiceInkEngine 启动录音（状态变为 recording）
    ↓
CoreAudioRecorder 录音到 WAV 文件
    ↓
你再次按下 Control+Option+3
    ↓
VoiceInkEngine 停止录音（状态变为 transcribing）
    ↓
TranscriptionPipeline 启动
    ├─ Whisper 识别 → "today i want to talk about machine learning"
    ├─ 基础清理 → "Today I want to talk about machine learning."
    ├─ Qwen 整理 → (同上，但修正了识别错误)
    ├─ CursorPaster 投递 → 写入剪贴板 → 模拟 Cmd+V
    └─ 保存到 SwiftData
    ↓
备忘录中出现你刚才说的文字 ✓
```

---

## 第二部分：深入理解关键概念

上面的流程覆盖了「发生了什么」。接下来我们理解「为什么这样设计」，以及每个部分在代码中的位置。

### 概念 1：为什么有「模式」这个东西？

模式（Mode）的概念贯穿整个项目。一个模式不是「中文」这个语言标签，而是一张完整的「配置表」。

用生活来类比：你去咖啡店点咖啡。「拿铁」不只是「有咖啡」——它包含了：咖啡豆种类、牛奶比例、温度、杯型、加不加糖。模式也是一样：当你选择「英语听写」，你同时选择了：

| 配置项 | 值 | 作用 |
| --- | --- | --- |
| ASR 语言代码 | `en` | 告诉 Whisper 这是英语 |
| Whisper 提示词 | “Natural English dictation...” | 帮助 Whisper 更好识别 |
| 整理模型 | Qwen3-0.6B | 用哪个模型做文本整理 |
| 整理提示词 | “Conservatively clean up...” | 告诉 Qwen 怎么改 |
| 术语表 | [“SottoVoice”, “Whisper”, ...] | 这些词优先保留正确拼写 |
| 快捷键 | Control+Option+3 | 按什么键启动 |
| 输出方式 | 粘贴到光标 | 整理后的文本怎么处理 |

这个配置对象在代码中叫 `ModeConfig`，定义在 `VoiceInk/Modes/ModeConfig.swift`。

**为什么不在识别时自动检测语言？** 因为短句检测可能出错。你在说英语时夹了一个法语单词，自动检测可能切到法语模式，导致后续识别质量下降。显式选择比智能猜测更可靠。这是 SottoVoice 的原则之一。

### 概念 2：配置快照——为什么修改设置不影响正在进行的录音？

假设你正在用英语模式录音，中途去设置里把整理提示词改了。正在进行的这次录音应该用旧配置还是新配置？

答案是：**旧配置**。一次听写从开始到结束，所有参数应该保持一致。

实现方式：`ModeRuntimeResolver`（`VoiceInk/Modes/ModeRuntimeConfiguration.swift`）在录音启动时，把 `ModeConfig`（持久化配置）「冻结」为三组不可变的运行时参数：

```
ModeConfig
    │
    ├─→ TranscriptionRuntimeConfiguration  （语言、模型、ASR 提示词、术语）
    ├─→ EnhancementRuntimeConfiguration    （provider、模型、整理提示词）
    └─→ OutputRuntimeConfiguration         （输出方式）
```

之后整个流水线都读取这些快照，不再回读 `ModeConfig`。即使用户中途修改了设置，快照不变。

### 概念 3：SottoVoice 的「硬约束」——整理永远不会上云端

这是本项目与上游 VoiceInk 最重要的分歧。

上游 VoiceInk 允许用户选择各种 AI 服务做文本整理：OpenAI、Anthropic、Ollama、本地模型等等。但 SottoVoice 的定位是「本地优先」——所有数据留在本机。

代码层面如何保证这一点？在 `ModeRuntimeResolver` 中有一行：

```swift
static let cleanupProvider = AIProvider.embedded
```

无论模式的 `selectedAIProvider` 字段是什么，运行时永远使用 `AIProvider.embedded`（即 “SottoVoice Local”——内嵌的本地 Qwen）。这确保了即使旧的模式配置里残留了 Ollama 或其他云端 provider 的设置，整理请求也只走本地路径。

`AIProvider.embedded` 在 `VoiceInk/Services/AIEnhancement/AIService.swift` 中定义，它的属性是：

- `requiresAPIKey == false` —— 不需要 API 密钥
- `baseURL == ""` —— 没有外部 URL
- `defaultModel == "Qwen3-0.6B"` —— 使用内嵌模型

### 概念 4：降级机制——每一步都有备选方案

整个系统的设计哲学是：**增强功能可以失败，核心流程不能中断**。

这是 `TranscriptionPipeline.run()` 中最关键的代码逻辑（翻译成人话）：

```
finalText = ASR 文本                 // 先用 ASR 原文作为兜底
try {
    enhancedText = Qwen 整理(文本)    // 尝试整理
    finalText = enhancedText          // 成功则替换
} catch {
    记录错误
    显示提示（但不是阻断式的）
    // finalText 保持不变，仍然是 ASR 原文
}
投递(finalText)                       // 无论整理是否成功，都会执行
```

有三层保障：

1. **ASR 失败** → 音频被保留，转录记录标记为「失败」，用户可以重试。
2. **整理失败** → 不阻断，使用 ASR 原文继续投递。
3. **粘贴失败**（权限不足） → 文本在剪贴板中，用户手动粘贴即可恢复。

没有任何一步的失败会「吃掉」你的录音或识别结果。

### 概念 5：SottoVoice 与上游 VoiceInk 的关系

这个项目不是从零开始写的。它基于一个叫 VoiceInk 的开源项目（macOS 原生语音听写工具）。VoiceInk 提供了录音、全局快捷键、权限管理、模型下载、设置界面等成熟的基础设施。

SottoVoice 在上游基础上做了这些关键改动：

| SottoVoice 改动 | 对应文件 |
| --- | --- |
| 六语言预设 | `SottoVoice/SottoVoiceDefaults.swift` |
| 内嵌 Qwen（替代 Ollama） | `Services/AIEnhancement/EmbeddedLLMService.swift` |
| 硬约束本地整理 | `Modes/ModeRuntimeConfiguration.swift`（`cleanupProvider = .embedded`） |
| 思考块过滤 | `Services/AIEnhancement/AIEnhancementOutputFilter.swift` |
| 粘贴后保留剪贴板 | `Paste/CursorPaster.swift`（不恢复旧剪贴板） |
| 固定依赖版本构建 | `Makefile`（whisper.cpp 和 llama.cpp 的固定提交） |

上游 VoiceInk 的许多功能（云端 ASR provider、Ollama 集成、FluidAudio 等）在代码中仍然存在，因为它们作为编译依赖保留了下来。但它们不在 SottoVoice 的默认运行路径上。

判断一个功能是否属于 SottoVoice 核心路径的方法：**从 `VoiceInkEngine.toggleRecord` 开始，跟踪函数调用链。如果某个分支需要 API key 或外部网络，那就不在默认路径上。**

### 概念 6：SwiftData 三个数据库的设计

SottoVoice 使用 Apple 的 SwiftData 框架做数据持久化。它创建了三个独立的数据库文件（而不是一个）：

```
~/Library/Application Support/com.sottovoice.SottoVoice/
├── default.store       ← 转录历史（最大、最频繁写入）
├── dictionary.store    ← 个人词典和替换规则（可能 iCloud 同步）
└── stats.store         ← 性能指标（最小、用于统计分析）
```

为什么要分成三个？因为它们的「读写频率」和「同步需求」不同：
- 转录历史最活跃，每次听写都写入，不需要同步到其他设备。
- 词典是你在设置页面手动维护的，变化不频繁，但如果启用 iCloud 可以在多台 Mac 间同步。
- 性能指标是统计数据，用于 Dashboard 的性能分析面板，读多写少。

在 `LOCAL_BUILD` 模式下（开发构建的默认配置），iCloud 同步被禁用，所有数据完全本地。

---

## 第三部分：代码阅读指南

### 你不必读完所有代码

这个项目有 150+ 个 Swift 文件。但你只需要理解主链上的 12 个文件，就能把握整个系统的运行逻辑。

按照从「用户操作」到「结果产出」的顺序：

| 顺序 | 文件 | 它在主链中的角色 |
| --- | --- | --- |
| 1 | `VoiceInk/SottoVoice/SottoVoiceDefaults.swift` | 「说明书」：六种语言的定义、快捷键、提示词 |
| 2 | `VoiceInk/VoiceInk.swift` | 「组装车间」：应用启动时创建所有对象并连接 |
| 3 | `VoiceInk/Shortcuts/ModeShortcutManager.swift` | 「接线员」：管理哪个快捷键对应哪个模式 |
| 4 | `VoiceInk/Shortcuts/ShortcutMonitor.swift` | 「耳朵」：监听全局按键（CGEvent Tap） |
| 5 | `VoiceInk/Transcription/Engine/VoiceInkEngine.swift` | 「大脑」：主导录音状态机，协调所有操作 |
| 6 | `VoiceInk/Modes/ModeRuntimeConfiguration.swift` | 「翻译官」：把持久化配置转换成运行时参数 |
| 7 | `VoiceInk/Transcription/Engine/TranscriptionPipeline.swift` | 「流水线」：转写→清理→整理→投递→保存 |
| 8 | `VoiceInk/Transcription/Whisper/WhisperTranscriptionService.swift` | 「耳朵转文字」：调用 whisper.cpp 做 ASR |
| 9 | `VoiceInk/Services/AIEnhancement/AIEnhancementService.swift` | 「整理调度」：决定要不要整理、怎么整理 |
| 10 | `VoiceInk/Services/AIEnhancement/EmbeddedLLMService.swift` | 「本地大脑」：管理 llama-server，运行 Qwen |
| 11 | `VoiceInk/Transcription/Engine/TranscriptionDelivery.swift` | 「邮差」：决定文本怎么投递（粘贴还是显示） |
| 12 | `VoiceInk/Paste/CursorPaster.swift` | 「手」：操作剪贴板 + 模拟按键 |

**阅读技巧**：每打开一个文件，只问三个问题：
1. 这个对象从谁那里接收输入？
2. 它改变了什么状态？
3. 它把输出交给了谁？

不需要理解每个方法的每一行代码。顺着数据流走，忽略分支和异常处理，先建立「主干」的理解。

### 如何验证你理解对了

最直接的验证方式：改一个小东西。

比如，打开 `SottoVoiceDefaults.swift`，找到中文模式的 `cleanupPrompt`，在末尾加一句：

```
- Always end the output with "（听写完成）".
```

然后 `./script/build_and_run.sh`，用中文说一句话。如果整理结果末尾出现了「（听写完成）」，你就确认了这条提示词确实被用在了整理请求中。你的理解就是对的。

---

## 第四部分：遇到问题时怎么排查

不需要深入理解代码就能判断问题出在哪一层。按症状查找：

### 快捷键没反应

可能原因从外到内依次是：

1. 模式是否启用了？打开应用设置 → Modes → 检查对应模式是否勾选 “Enabled”。
2. 辅助功能权限是否授予了这个构建？
   ```bash
   # 检查当前构建的代码身份
   codesign -dr - .local-build/Build/Products/Debug/SottoVoice.app
   # 如果输出不包含 "com.sottovoice.SottoVoice"，说明签名有问题
   ```
3. 重置 TCC 权限记录：
   ```bash
   tccutil reset Accessibility com.sottovoice.SottoVoice
   ```
   然后重新启动应用，在弹出的系统授权对话框中点击允许。

### 能录音但没有文字产出

1. Whisper 模型文件是否存在？
   ```bash
   ls ~/Library/Application\ Support/com.sottovoice.SottoVoice/WhisperModels/
   ```
   如果目录为空，说明模型没有下载成功。在应用设置 → AI Models 中找到 `ggml-large-v3-turbo-q5_0` 并下载。

2. 模式是否正确选择了模型？打开模式设置，检查 `Transcription Model` 是否选中了 `Large v3 Turbo (Quantized)`。

### 有文字但很粗糙（没有整理）

出现 ASR 原文说明降级机制在工作——Qwen 整理失败了。检查：

1. 模式是否启用了 `AI Enhancement` 开关。
2. `llama-server` 是否在应用包中：
   ```bash
   ls -l .local-build/Build/Products/Debug/SottoVoice.app/Contents/Resources/LocalLLM/llama-server
   ```
   如果文件不存在，说明构建不完整。重新运行 `make setup` 和 `./script/build_and_run.sh`。

3. Qwen 模型文件是否存在：
   ```bash
   ls -l ~/Library/Application\ Support/com.sottovoice.SottoVoice/LocalLLM/qwen3-0.6b.gguf
   ```
   如果不存在，运行 `./script/install_local_model.sh` 下载。

4. 查看 `llama-server` 的日志：
   ```bash
   cat ~/Library/Application\ Support/com.sottovoice.SottoVoice/LocalLLM/llama-server.log
   ```
   常见问题：Metal 编译超时（首次启动可能较慢，重试即可）、模型文件损坏（重新下载）。

5. 如果输入非常短（小于 3 个词），检查是否触发了「短文本跳过」逻辑——这是正常行为，极短输入不需要整理。

### 文字在剪贴板但没有粘贴到输入框

识别和整理都完成了，问题在投递层。这说明辅助功能权限可能有问题。

```bash
# 快速测试辅助功能权限
osascript -e 'tell application "System Events" to return UI elements enabled'
```

如果返回 `false` 但系统设置显示已开启，说明 TCC 身份匹配出了问题。执行重置：

```bash
tccutil reset Accessibility com.sottovoice.SottoVoice
```

然后重新启动应用，再次授权。注意：**一定要启动 `.local-build` 中的 `SottoVoice.app`，而不是其他目录的副本**。从不同路径启动同一个应用会让 TCC 困惑。

---

## 核心要点

不需要记住所有细节，只需要记住这几个核心事实：

1. **这是一条流水线**：快捷键 → 录音 → Whisper 识别 → 基础清理 → Qwen 整理 → 粘贴到光标。每一步的输出是下一步的输入。

2. **每种语言是一套完整配置**：不只是语言代码，还包含 ASR 提示词、整理提示词、术语表和快捷键。通过 `ModeConfig` 统一管理。

3. **配置在录音开始时固化**：`ModeRuntimeResolver` 在录音启动时生成快照，保证一次听写全过程的参数一致。

4. **整理是可选增强，不是必需步骤**：Qwen 不可用时自动跳过，使用 ASR 原文。这是降级机制的核心。

5. **所有数据留在本机**：Whisper 在应用进程内运行，Qwen 通过本地回环地址(127.0.0.1)访问，不依赖任何外部服务或 API key。

6. **SottoVoice 的硬约束**：`ModeRuntimeResolver.cleanupProvider` 硬编码为 `.embedded`，确保任何模式下整理请求都不会被路由到云端 provider。

7. **代码阅读只需追踪主链**：从 `SottoVoiceDefaults` → `SottoVoiceApp` → `ModeShortcutManager` → `VoiceInkEngine` → `TranscriptionPipeline` → `EmbeddedLLMService` → `CursorPaster`。这是整个系统的「脊柱」。

---

## 第五部分：项目的由来——1436 个 commit 的故事

> 这一部分不是教你写代码的，而是让你理解「为什么代码长这样」。当你面对一个陌生的文件问「这个设计好奇怪，为什么没人重构它」时，答案往往藏在历史里。

### 总览

这个仓库中有 1436 个 git commit，时间从 **2025 年 2 月 22 日** 到 **2026 年 6 月 15 日**，跨度约 16 个月。作者几乎全部是 VoiceInk 的创建者 **Beingpax**（Prakash Joshi Pax，1379 个 commit，占 96%），另有 11 位社区贡献者提交了少量修复。

代码量从最初的 113 个文件、16,592 行，增长到当前约 65,588 行。但比数字更重要的是：**架构经历了多次根本性的重组**。

### 第一阶段：地基（2025 年 2-3 月，143 个 commit）

**2025 年 2 月 22 日**，一个叫 `8affd15` 的 commit 出现在 GitHub 上，标题是 “Initial commit: Open-sourcing VoiceInk”。它一次性提交了 113 个文件——这不是从零开始的第一行代码，而是一个已经私下开发了一段时间、现在决定开源的项目。

这个初始提交已经包含了听写闭环所需的一切：

```
AudioEngine.swift（录音）
→ LibWhisper.swift（whisper.cpp 桥接）
→ HotkeyManager.swift（全局快捷键）
→ CursorPaster.swift（文本注入）
→ AIEnhancementService.swift（AI 整理，当时用 Ollama）
→ TranscriptionHistoryView.swift（历史记录）
```

它还包含了一套**许可验证系统**（`PolarService.swift`、`LicenseManagementView.swift`）——这说明 VoiceInk 从一开始就计划商业化。

3 月份，项目快速迭代了 95 个 commit，主要是修 bug 和打磨体验。

### 第二阶段：爆发（2025 年 4-8 月，567 个 commit）

这是 VoiceInk 增长最疯狂的时期。**8 月达到了 200 个 commit 的峰值**——平均每天 6.5 个。

这段时间发生了什么：

- **Power Mode 系统成型**。用户可以为不同场景（写代码 vs 写邮件 vs 写日记）创建不同的「模式」，每个模式绑定不同的 AI 提示词、快捷键和输出行为。这是后来 “Modes” 系统的前身。
- **云端 provider 大量接入**。OpenAI、Anthropic、Gemini、Groq、Mistral……几乎所有主流 AI 服务都被接入作为可选的整理后端。
- **社区开始参与**。出现了第一个来自外部贡献者的 PR（键盘布局修复、媒体恢复修复等）。

这一阶段的特点：**功能快速堆叠，架构开始出现裂痕**。`WhisperState.swift` 变成了一个「上帝对象」——它在初始 commit 中只有 869 行，但后来膨胀成管理录音、模型、快捷键、UI 状态的巨型类。

### 第三阶段：偿还技术债（2025 年 9 月 - 2026 年 3 月，281 个 commit）

开发节奏放缓（从每月 200 降到每月 50-85），但 commit 质量明显提高。

**2026 年 3 月 2 日** 是整个项目最重要的重构之一：`b327219`，标题是 “Refactor: decompose WhisperState god object into focused single-responsibility classes”。

这个重构把那个膨胀的 `WhisperState.swift`（「上帝对象」）拆分成了我们今天看到的架构：

```
WhisperState (869 行巨类)
    ↓ 拆分
VoiceInkEngine        → 录音状态机
WhisperModelManager   → 模型下载和加载
Recorder              → 音频录制
TranscriptionPipeline → 转录处理流水线
```

这就是为什么你现在看到的 `VoiceInkEngine` 和 `TranscriptionPipeline` 是两个独立的文件——它们曾经是一个巨大的类。如果你在代码中看到一些奇怪的耦合或不够清晰的责任边界，很可能就是这次拆分没有彻底完成的地方。

同一时期还有另一个重要重构：`93dd6e5`——“Refactor PowerMode config to use sliding panel”，将设置界面从独立窗口改为侧滑面板。这就是你现在在设置中看到的侧边面板的来源。

### 第四阶段：架构重组（2026 年 4 月，97 个 commit）

4 月是一系列深度重构的集中爆发：

| 日期 | PR | 改动 | 为什么重要 |
| --- | --- | --- | --- |
| 4/5 | #624 | 音频文件转录改为队列模式 | 之前只能一个一个转录音频文件，现在可以批量 |
| 4/7 | #627 | Parakeet → FluidAudio 重命名 | 上游模型改名，整个代码库的命名被更新 |
| 4/8 | #628 | Speechmatics 支持 | 又一家云端 ASR provider |
| 4/10 | #630 | 本地 CLI 增强 | 允许用本地命令行工具（如 Copilot CLI）做整理 |
| 4/10 | #631 | 行内历史视图 | 在侧边栏中直接查看转录历史 |
| 4/16 | #648 | 修复 MediaRemote 适配器 CPU 飙升 | 一个重要 bug：录音时暂停音乐导致 CPU 跑满 |
| 4/20 | #653 | 流式转录开关 | 支持实时流式 ASR，不只是录完再识别 |
| 4/20 | #656 | 按 provider 重组转录代码目录 | `Transcription/Local` → `Transcription/Whisper`，新增 `Cloud/`、`Streaming/` 等 |
| 4/29 | #677 | 新增多家云端 STT provider | AssemblyAI、Deepgram、Soniox、Speechmatics、ElevenLabs |

这个月发布了 **v1.73** 和 **v1.74**。代码库的结构开始变得像今天的样子。

### 第五阶段：Power Mode → Modes 大重写（2026 年 5 月，139 个 commit）

5 月是整个项目**概念模型**发生根本变化的一个月。关键词是 `feature/power-mode-rewrite`——一个持续了近一个月的大分支，在 5 月 26 日合并回主分支。

**“Power Mode” 改名 “Modes”**（`28c9076`，5 月 26 日）。这不仅是重命名，而是一个产品哲学的改变：

- 旧概念：Power Mode 是一个「高级功能」，普通用户用默认设置就好，高级用户才需要。
- 新概念：Modes 是应用的**核心组织原则**。一切配置都围绕模式展开——语言、模型、快捷键、输出方式、触发条件。

这个月发生的其他重大变化：

| 日期 | 改动 | 意义 |
| --- | --- | --- |
| 5/7 | 选择性备份导入 (#688) | 用户可以选择只恢复词典、只恢复设置，而不是全量覆盖 |
| 5/15 | 统一快捷键处理 (#706) | 之前快捷键逻辑分散在多处，现在统一管理 |
| 5/16 | 标点清理模式 (#711) | 让用户选择是否自动清理标点 |
| 5/18 | FluidAudio 改进 (#718) | 流式 ASR 质量提升 |
| 5/20 | 录音快捷键中断处理 (#724) | 修复一个长期 bug：如果在录音时误触其他快捷键，状态可能卡死 |
| 5/20 | 录音会话生命周期 (#723) | 录音的开始/取消/完成逻辑彻底重构 |
| 5/21 | 粘贴可靠性修复 (#729) | 粘贴失败时恢复剪贴板旧内容 |
| 5/21 | 可选内置录音音效 (#731) | 开始和停止录音时播放音效 |
| 5/22 | 粘贴方法重构 (#738) | 将粘贴逻辑从各处抽取到 `Paste/` 目录，引入 `PasteMethod` 枚举 |
| 5/25 | AI 模型页面全面改造 | 新增自定义 provider 支持，重构整个模型管理界面 |
| 5/28 | 模式触发组系统 | 用户可以设置「打开 VS Code 时自动切换到编码模式」 |
| 5/31 | 助手功能 (Assistant) | 不只是听写，还可以和 AI 对话 |

这个月发布了 **v1.77、v1.78、v1.79**。

### 第六阶段：收尾打磨与 SottoVoice 分叉（2026 年 6 月，62 个 commit）

6 月上旬，VoiceInk 进入「发布前打磨」模式：

- **德语本地化** (#770)：完整翻译了整个应用
- **CloudKit 崩溃修复** (#765)：修复了 SwiftData 初始化时的致命崩溃
- **音频设备重连** (#766)：拔出/插入耳机时录音不会中断
- **最终打磨** (#759)：版本号升到 201
- **引导流程 V2**：完全重写了首次使用的引导体验

**6 月 12 日**，SottoVoice 从 VoiceInk 分叉。第一个 SottoVoice commit（`6eb5769`）修改了粘贴策略：粘贴后不再恢复旧剪贴板。

**6 月 15 日**，SottoVoice 的初始化 commit（`6d50d12`）完成了决定性变化：

> - 嵌入静态 `llama-server`，替换 Ollama 依赖
> - 六语言预设模式（zh/ja/en/fr/ko/vi）
> - `ModeRuntimeResolver.cleanupProvider` 硬编码为 `.embedded`
> - `AIEnhancementOutputFilter` 过滤思考块
> - 稳定本地签名（用于 TCC 权限连续识别）
> - 固定依赖版本（whisper.cpp 和 llama.cpp）
> - 全套项目文档

### 这段历史告诉你的几件事

1. **「上帝对象」不是一天形成的**：`WhisperState.swift` 从 869 行开始，在爆发期不断被添加功能，最后才在第三阶段被拆分。你今天看到的清晰架构，是 13 个月的迭代和多次重构的结果。

2. **Power Mode → Modes 是一次概念升维**：它不是简单的重命名。如果你不理解这一点，就可能在旧代码中看到 `powerMode` 残留时感到困惑。“Power Mode” 的遗产在代码中仍然存在（变量名、注释、UserDefaults key），因为彻底重命名所有引用是一个跨多个版本的渐进过程。

3. **上游代码保留了大量「遗产」**：SottoVoice 继承的代码库中，FluidAudio、云端 provider、assistant 功能、许可验证系统——这些在 SottoVoice 的默认路径上都不需要。它们在代码中存在是因为 VoiceInk 的历史演化，不是因为 SottoVoice 需要它们。理解这点可以避免在不需要的模块上浪费精力。

4. **96% 的代码来自一个人**：Beingpax 几乎独自完成了这个项目。这意味着代码风格高度一致，但也意味着一些「只有作者自己知道为什么」的设计决策。面对不合直觉的设计时，先检查 git log——答案往往在 commit message 里。

5. **一个月 200 个 commit 的时代**：2025 年 8 月的爆发期留下了大量快速迭代的代码。那个时期的模块可能没有经过充分的重构和测试。如果某个功能看起来像「拼上去」的，它很可能就是在那个时期快速加上的。
