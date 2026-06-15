# 构建 SottoVoice

本文描述当前仓库的真实构建流程。上游 VoiceInk 曾使用 `~/VoiceInk-Dependencies`，本项目已经改为仓库内依赖目录，不再读取该路径。

## 环境要求

- macOS 14.4 或更高版本
- Apple Silicon Mac
- 完整版 Xcode
- Xcode Command Line Tools
- Git
- CMake
- curl

检查基础工具：

```bash
make check
```

Debug 构建不需要 Apple Developer 账户或额外钥匙串。共享 scheme 会在构建结束后写入基于 Bundle ID 的显式 designated requirement，使 macOS TCC 能够识别连续构建，同时保留 LLDB 所需的调试 entitlement。

## 统一构建入口

日常开发、安装本地推理运行时和启动应用统一使用：

```bash
./script/build_and_run.sh
```

脚本按顺序执行：

1. 终止正在运行的 `VoiceInk` 进程。
2. 在 `.dependencies` 中准备固定版本的 `whisper.cpp` 与 `llama.cpp`。
3. 使用 `xcodebuild` 编译 Debug 版本。
4. 将 `llama-server` 装配到应用资源目录并签名。
5. 启动刚构建的应用。

构建并确认进程成功启动：

```bash
./script/build_and_run.sh --verify
```

其他诊断入口：

```bash
./script/build_and_run.sh --debug
./script/build_and_run.sh --logs
./script/build_and_run.sh --telemetry
```

Codex 桌面端的 `Run` 动作由 `.codex/environments/environment.toml` 指向同一脚本。

## 在 Xcode 中构建

打开 `VoiceInk.xcodeproj`，选择共享的 `VoiceInk` scheme 与 `My Mac`，即可使用 Command 加 B 构建或 Command 加 R 运行。Xcode 先完成正常 Debug 构建，scheme 的 `Apply Stable Local Signature` 后置动作再写入稳定 designated requirement。

Xcode target 内包含两个构建阶段：

1. `Prepare Local Inference Dependencies` 调用 `make setup`。
2. `Embed Local LLM Runtime` 将 `llama-server` 放入应用资源并签名。

因此 Xcode 直接构建与 `script/build_and_run.sh` 使用同一套仓库内依赖和稳定签名。Release 配置仍保留上游正式签名设置，用于将来独立处理分发。

## 测试

```bash
./script/test.sh
```

测试脚本复用同一套本地依赖，在 macOS arm64 目标上运行 `VoiceInkTests`。

## 构建产物

| 内容 | 路径 |
| --- | --- |
| Whisper 源码与 XCFramework | `.dependencies/whisper.cpp` |
| llama.cpp 源码与构建目录 | `.dependencies/llama.cpp` |
| Xcode Derived Data | `.local-build` |
| Debug 应用 | `.local-build/Build/Products/Debug/VoiceInk.app` |
| Whisper 模型 | `~/Library/Application Support/com.prakashjoshipax.VoiceInk/WhisperModels` |
| Qwen 模型与本地服务日志 | `~/Library/Application Support/com.prakashjoshipax.VoiceInk/LocalLLM` |
| 录音文件 | `~/Library/Application Support/com.prakashjoshipax.VoiceInk/Recordings` |

当前应用名和 bundle identifier 仍沿用上游 VoiceInk。

## 依赖如何准备

`Makefile` 将原生推理依赖固定在已验证提交：

- `whisper.cpp`：构建为 `whisper.xcframework`
- `llama.cpp`：构建为静态 `llama-server`

普通构建准备 Whisper 与 `llama-server`。本地服务关闭 Web UI、curl 和 OpenSSL，不要求 Ollama、Homebrew 模型服务或其他常驻守护进程。Swift Package 依赖由 Xcode 解析。

Qwen 权重由 `script/install_local_model.sh` 管理。脚本先校验现有文件；若没有可用模型，则下载官方 GGUF 并验证 SHA-256。

## 清理

删除仓库内原生依赖：

```bash
make clean
```

删除本地 Xcode 构建产物：

```bash
rm -rf .local-build
```

上游遗留的空目录 `~/VoiceInk-Dependencies` 已不被当前代码、脚本或 Xcode 工程引用，可以安全删除：

```bash
rmdir ~/VoiceInk-Dependencies
```

用户所写的 `~/VoiceInk-Depedencies` 在当前机器上并不存在；实际存在的是上述正确拼写目录。

## 常见问题

### 首次构建较慢

首次运行需要拉取并编译 `whisper.cpp` 与 `llama.cpp`，同时解析 Swift Package。后续构建会复用 `.dependencies` 与 `.local-build`。Qwen 已安装且校验通过时不会重复下载。

### 模型整理不可用

默认整理使用本地 Qwen。检查 `LocalLLM/qwen3-0.6b.gguf` 与应用包内 `Contents/Resources/LocalLLM/llama-server`。整理失败不会阻断听写，流水线会回退到 Whisper 原文。

### 无法录音或粘贴

录音需要麦克风权限；全局快捷键和模拟粘贴需要辅助功能权限。权限由 macOS TCC 管理，必须在系统设置中授予。

若曾使用普通 ad-hoc 签名构建，系统设置可能保留一个只匹配旧构建哈希的 `VoiceInk.app` 条目，表现为开关已经打开但 `AXIsProcessTrusted()` 仍返回未授权。使用当前 scheme 重新构建后，执行一次：

```bash
tccutil reset Accessibility com.prakashjoshipax.VoiceInk
```

重新启动应用并再次授予辅助功能权限。此后普通 Debug 重编译不会再改变应用的 designated requirement。

### 需要理解构建之外的代码

先阅读 [理解 SottoVoice 教程](docs/UNDERSTANDING_SOTTOVOICE.md)，再将 [代码结构与技术栈](docs/CODEBASE_GUIDE.md) 作为查阅索引。
