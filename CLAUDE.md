# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Identity

SottoVoice is a personal, local-first macOS dictation tool — a fork of VoiceInk (GPL-3.0) hardened for six-language daily use. It is NOT a meeting transcriber or cloud writing assistant.

Core loop: **Language shortcut → Core Audio recording → Local whisper.cpp ASR → Embedded llama-server + Qwen3-0.6B conservative cleanup → Paste at cursor + retain on clipboard**

Six supported languages, each with its own shortcut, ASR prompt, cleanup prompt, and terminology: Chinese (`zh`), Japanese (`ja`), English (`en`), French (`fr`), Korean (`ko`), Vietnamese (`vi`).

The authoritative project spec is `docs/PROJECT_SPEC.md`. The tutorial `docs/UNDERSTANDING_SOTTOVOICE.md` walks through the full dictation lifecycle. `docs/CODEBASE_GUIDE.md` is the directory-level modification index.

## Build, Test, Run

```bash
# Primary dev workflow — builds whisper.cpp, llama.cpp, app, and launches
./script/build_and_run.sh

# Build + launch in lldb
./script/build_and_run.sh --debug

# Build + launch + stream app logs
./script/build_and_run.sh --logs

# Build + verify process is running
./script/build_and_run.sh --verify

# Unit tests (Swift Testing framework, arm64, skips UI tests)
./script/test.sh

# Makefile targets
make check         # Verify git, xcodebuild, swift, cmake are available
make setup         # Build whisper.cpp XCFramework, llama-server, and install Qwen GGUF
make build         # xcodebuild Debug with local entitlements
make dev           # build + run
make clean         # Remove .dependencies/
```

All builds use `LocalBuild.xcconfig` (unsigned, `LOCAL_BUILD` compilation flag). The `LOCAL_BUILD` flag disables iCloud/CloudKit and keychain access. The built app lands in `.local-build/Build/Products/Debug/SottoVoice.app`.

The Xcode scheme's post-build action runs `script/sign_local_app.sh`, which writes a stable designated requirement (`identifier com.sottovoice.SottoVoice`) so that macOS TCC recognizes consecutive Debug builds as the same app for accessibility permissions.

### Pinned Dependencies

The Makefile pins both native inference runtimes to verified commits:
- **whisper.cpp**: `df7638d8229a243af8a4b5a8ae557e0d74e0a0ae` — built as `whisper.xcframework`
- **llama.cpp**: `ebc10770ac5a9331824c53ef0c6adad780904dc3` — built as static `llama-server` (Release, Metal enabled, no curl/OpenSSL/UI)

Qwen3-0.6B GGUF is managed by `script/install_local_model.sh`, which validates SHA-256 and migrates from the legacy Ollama blob path if present.

### Prerequisites

macOS 14.4+, Apple Silicon, Xcode (full), Command Line Tools, Git, CMake, curl. No Apple Developer account, Ollama, Homebrew, or API keys required for the default local path.

## Architecture

### Initialization Order (SottoVoiceApp.init)

The app's `init()` is the critical boot sequence. Do not reorder these steps:

1. `AppDefaults.registerDefaults()` — seed UserDefaults, migrate old Ollama config to embedded
2. `ModelContainer` — 3 SwiftData stores (transcripts, dictionary, stats) with persistent → in-memory fallback
3. `SottoVoiceDefaults.installIfNeeded()` — seeds 6 language modes, prompts, shortcuts; migrates existing modes from Ollama to embedded provider (idempotent)
4. `WhisperModelManager` + `FluidAudioModelManager` + `TranscriptionModelManager`
5. `VoiceInkEngine` — central coordinator, owns Recorder + TranscriptionServiceRegistry + TranscriptionPipeline
6. `RecordingShortcutManager` + `MenuBarManager` — depend on engine
7. `EmbeddedLLMService.prewarm()` — background prewarming of llama-server
8. Async: `ModelPrewarmService`, shortcut registration, migration tasks

### Core Engine & Pipeline

**`VoiceInkEngine`** (`Transcription/Engine/VoiceInkEngine.swift`) is the central `ObservableObject`. State machine: `.idle` → `.starting` → `.recording` → `.transcribing` → `.enhancing` → `.idle`. The `toggleRecord(modeId:)` method is the single entry point for all recording actions.

**`TranscriptionPipeline.run()`** is the most important business method:
```
Select transcription service → ASR → Output filter → Paragraph format → Word replace → AI enhance → Deliver → Save
```
If AI enhancement fails or times out, the pipeline MUST record the error but continue with raw ASR text. `finalText` starts as ASR text and is only replaced if enhancement succeeds.

Three text variants are tracked: `text` (ASR + basic cleanup), `enhancedText` (Qwen output), `finalText` (what gets delivered).

### The Embedded LLM (No Ollama)

This is the biggest SottoVoice-specific architectural change from upstream VoiceInk.

- **`EmbeddedLLMService`** (`Services/AIEnhancement/EmbeddedLLMService.swift`): Manages a child `llama-server` process that runs Qwen3-0.6B. Listens on `127.0.0.1:49321`. Uses OpenAI-compatible JSON API. No thinking mode (`--reasoning-format none`, `enable_thinking: false`). Cold start budget: 30s. Single request timeout: 15s. Server process terminates on app exit.
- **`AIProvider.embedded`** (`AIService.swift`): The provider enum case `embedded = "SottoVoice Local"`. `requiresAPIKey == false`. `defaultModel == "Qwen3-0.6B"`. `baseURL == ""`.
- **`ModeRuntimeResolver.cleanupProvider`** is hardcoded to `.embedded` — this is the SottoVoice hard constraint that prevents modes from routing cleanup to cloud providers.
- **`AIEnhancementOutputFilter.filter()`** strips Qwen thinking blocks (`<think>...</think>`) from responses. If the filtered result is empty, it's treated as enhancement failure → falls back to ASR text.
- The `llama-server` binary is embedded in the app bundle at `Contents/Resources/LocalLLM/llama-server`. The Qwen GGUF lives at `~/Library/Application Support/com.sottovoice.SottoVoice/LocalLLM/qwen3-0.6b.gguf`.

### Mode System

A "mode" is a complete runtime configuration. `ModeConfig` carries: language code, Whisper prompt (`transcriptionPrompt`), cleanup prompt, terminology list, ASR model, cleanup provider/model, output behavior (paste/respond). The SottoVoice layer seeds 6 modes with stable UUIDs.

**`ModeRuntimeResolver`** converts persistent `ModeConfig` into three immutable runtime snapshots at recording start time: `TranscriptionRuntimeConfiguration`, `EnhancementRuntimeConfiguration`, `OutputRuntimeConfiguration`. This prevents in-flight config drift — if the user edits a mode mid-recording, the ongoing session still uses the configuration captured at toggle time.

SottoVoice modes use fixed UUIDs (`20000000-...-0001` through `0006`) and prompt UUIDs (`10000000-...-0001` through `0006`). Seeding is idempotent and includes migration logic that moves modes from `Ollama` provider to `embedded` (gated on `SottoVoiceLanguageModesLocalQwenDefaultApplied` key).

### Shortcut Architecture

```
ShortcutMonitor (CGEvent tap)
→ ModeShortcutManager (reads enabled modes)
→ RecordingShortcutManager
→ VoiceInkEngine.toggleRecord(modeId:)
```

`ShortcutStore` persists shortcuts to UserDefaults. Defaults: `Control+Option+{1..6}` for the six languages.

### Transcription Backends

Multiple backends exist (Whisper, FluidAudio, Native Apple Speech, cloud providers), but SottoVoice defaults to **local Whisper only** via `ggml-large-v3-turbo-q5_0` (~547 MB). `TranscriptionServiceRegistry` selects the service by model provider. The `Transcription/Cloud/` directory is upstream code — not part of the default SottoVoice path.

### Text Delivery

`CursorPaster`: clipboard swap → brief delay → `CGEvent` Cmd+V (or AppleScript fallback). SottoVoice defaults to **not restoring** old clipboard content — the final text remains on clipboard after pasting. If accessibility permissions are denied, text stays on clipboard with a visible notification.

### SwiftData Stores

Three separate stores under `~/Library/Application Support/com.sottovoice.SottoVoice/`:
- `default.store` — `Transcription` records
- `dictionary.store` — `VocabularyWord` + `WordReplacement` (iCloud-synced in production, local-only in `LOCAL_BUILD`)
- `stats.store` — `SessionMetric` records

### Window & Menu Bar

`WindowManager` (singleton) manages the main settings window. `MenuBarManager` controls menu bar icon and activation policy. `MenuBarExtra` renders `MenuBarView`.

## SottoVoice vs. Upstream Boundary

**SottoVoice owns**: `SottoVoice/SottoVoiceDefaults.swift`, `EmbeddedLLMService`, `ModeRuntimeResolver` (hardcoded `.embedded` provider), `AIEnhancementOutputFilter`, conservative-cleanup prompts, degradation strategy, and data-portability design.

**Upstream VoiceInk owns**: Recording infrastructure, global shortcuts, permissions UI, model management, settings UI, history, cloud provider integrations (unused in default SottoVoice config), FluidAudio, LLMkit, Sparkle.

Add SottoVoice-specific logic to files in `SottoVoice/` or the AI enhancement layer. Extend `ModeConfig` fields rather than building parallel systems. The product identity has migrated to SottoVoice; retained `VoiceInk` paths and type names mark inherited upstream code.

## Key Design Rules

1. **Degradation over failure**: Qwen unavailable → deliver raw ASR. Paste denied → keep on clipboard. ASR fails → preserve audio, show retryable. The pipeline never blocks on optional steps.
2. **Conservative cleanup only**: Fix dictation artifacts (punctuation, capitalization, fillers, recognition errors). Never expand, summarize, change tone, or add content. The `AIEnhancementOutputFilter` rejects thinking blocks, empty output, and likely embellishment.
3. **Explicit language by shortcut**: Each language has its own shortcut. No auto-detection. Each mode carries independent prompts and terminology.
4. **Local-first**: No external API keys or network services in the default path. The embedded `llama-server` listens only on `127.0.0.1:49321`.
5. **Pinned models**: ASR is `ggml-large-v3-turbo-q5_0`, cleanup is `Qwen3-0.6B` via embedded `llama-server`. Don't change without testing all six languages on real dictation.
6. **SottoVoice mode UUIDs are stable**: `20000000-...-0001` through `0006`, prompt UUIDs `10000000-...-0001` through `0006`. Seeding is idempotent; existing modes are never overwritten, only migrated (Ollama → embedded).
7. **Config immutability during recording**: `ModeRuntimeResolver` snapshots config at `toggleRecord` time. Mid-recording mode edits don't affect the in-flight session.

## Tests

Tests use **Swift Testing** (`import Testing`, `@Test`, `#expect`), not XCTest. Located in `SottoVoiceTests/SottoVoiceTests.swift`. Run via `./script/test.sh`.

Current test coverage:
- Six-language definition completeness (language codes, unique shortcuts, non-empty prompts)
- ModeConfig JSON encode/decode round-trip preserving `transcriptionPrompt` and `terminology`
- Embedded provider has no external credential requirement, startup timeout ≥ 30s
- `SottoVoiceDefaults.cleanupProvider` is `.embedded`, `ModeRuntimeResolver.cleanupProvider` is `.embedded`
- `AIEnhancementOutputFilter` strips Qwen `<think>` blocks
- `OnboardingCoordinator` permission recheck publishes busy state and supports cancellation

UI tests exist in `SottoVoiceUITests/` but are not suitable for headless CI (require manual macOS permission grants).

## Troubleshooting Quick Reference

From `docs/UNDERSTANDING_SOTTOVOICE.md` (Lesson 12):

| Symptom | Check order |
|---|---|
| Shortcut no response | Mode enabled? Shortcut saved? Accessibility permission for current code identity? Event Tap error in logs? |
| Records but no text | Whisper model in `WhisperModels`? `ModeRuntimeResolver` resolved model? Model loaded? WAV valid? |
| ASR text, no cleanup | AI enhancement enabled? Provider is `SottoVoice Local`? `llama-server` in app bundle? `qwen3-0.6b.gguf` in `LocalLLM`? `llama-server.log` errors? |
| Text on clipboard, not pasted | `AXIsProcessTrusted`? Correct app identity? Stable designated requirement applied? |
| Accessibility "on" but `AXIsProcessTrusted` false | Old ad-hoc signature cached by TCC. Run `tccutil reset Accessibility com.sottovoice.SottoVoice` and re-grant. |
