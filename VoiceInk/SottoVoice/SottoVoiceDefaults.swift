import AppKit
import Carbon.HIToolbox
import Foundation

@MainActor
enum SottoVoiceDefaults {
    nonisolated static let transcriptionModelName = "ggml-large-v3-turbo-q5_0"
    nonisolated static let visibleLocalTranscriptionModelNames: Set<String> = [transcriptionModelName]
    nonisolated static let hiddenLegacyLocalTranscriptionModelNames: Set<String> = [
        "ggml-large-v3-turbo",
        "ggml-large-v3",
        "ggml-large-v2",
        "ggml-base",
        "ggml-base.en",
        "ggml-tiny",
        "ggml-tiny.en"
    ]
    static let cleanupProvider = AIProvider.embedded
    static let cleanupModelName = EmbeddedLLMService.modelName
    private static let legacyStarterDictationModeID = uuid("10000000-0000-0000-0000-000000000001")

    struct LanguageDefinition {
        let modeID: UUID
        let promptID: UUID
        let name: String
        let languageCode: String
        let shortcutKeyCode: Int
        let whisperPrompt: String
        let cleanupPrompt: String
        let terminology: [String]
    }

    static let languageDefinitions: [LanguageDefinition] = [
        LanguageDefinition(
            modeID: uuid("20000000-0000-0000-0000-000000000001"),
            promptID: uuid("10000000-0000-0000-0000-000000000001"),
            name: "中文听写",
            languageCode: "zh",
            shortcutKeyCode: kVK_ANSI_1,
            whisperPrompt: "以下是自然的中文听写。保留专有名词和产品名称。",
            cleanupPrompt: """
                Task: Conservatively clean up Chinese dictation.
                - Return Simplified Chinese unless the source clearly uses another Chinese writing system.
                - Add natural Chinese punctuation and paragraph breaks.
                - Correct only obvious recognition errors, fillers, repetitions, and abandoned self-corrections.
                - Preserve meaning, tone, uncertainty, names, numbers, and technical terms.
                - Preserve code, commands, URLs, acronyms, and Latin-script words exactly.
                - Do not translate, summarize, answer, expand, or make the wording more formal than the source.
                - Output only the cleaned transcription. Do not add explanations, labels, or quotation marks.
                """,
            terminology: commonTerminology
        ),
        LanguageDefinition(
            modeID: uuid("20000000-0000-0000-0000-000000000002"),
            promptID: uuid("10000000-0000-0000-0000-000000000002"),
            name: "日本語ディクテーション",
            languageCode: "ja",
            shortcutKeyCode: kVK_ANSI_2,
            whisperPrompt: "自然な日本語の音声入力です。固有名詞と敬語を保持してください。",
            cleanupPrompt: """
                Task: Conservatively clean up Japanese dictation.
                - Return Japanese and preserve the original politeness level and register.
                - Correct natural Japanese punctuation, spacing, kana, kanji, and obvious recognition errors.
                - Remove only fillers, repetitions, and abandoned self-corrections.
                - Preserve meaning, tone, uncertainty, names, numbers, and technical terms.
                - Preserve code, commands, URLs, acronyms, and Latin-script words exactly.
                - Do not translate, summarize, answer, expand, or change casual speech into formal prose.
                - Output only the cleaned transcription. Do not add explanations, labels, or quotation marks.
                """,
            terminology: commonTerminology
        ),
        LanguageDefinition(
            modeID: uuid("20000000-0000-0000-0000-000000000003"),
            promptID: uuid("10000000-0000-0000-0000-000000000003"),
            name: "English Dictation",
            languageCode: "en",
            shortcutKeyCode: kVK_ANSI_3,
            whisperPrompt: "Natural English dictation with product names and technical terminology.",
            cleanupPrompt: """
                Task: Conservatively clean up English dictation.
                - Correct punctuation, capitalization, spelling, paragraph breaks, and obvious recognition errors.
                - Remove only fillers, repetitions, and abandoned self-corrections.
                - Preserve meaning, tone, register, uncertainty, names, numbers, and technical terms.
                - Preserve code, commands, URLs, and acronyms exactly.
                - Do not translate, summarize, answer, expand, or make the wording more formal than the source.
                - Output only the cleaned transcription. Do not add explanations, labels, or quotation marks.
                """,
            terminology: commonTerminology
        ),
        LanguageDefinition(
            modeID: uuid("20000000-0000-0000-0000-000000000004"),
            promptID: uuid("10000000-0000-0000-0000-000000000004"),
            name: "Dictée française",
            languageCode: "fr",
            shortcutKeyCode: kVK_ANSI_4,
            whisperPrompt: "Dictée naturelle en français avec les accents, les noms propres et les termes techniques.",
            cleanupPrompt: """
                Task: Conservatively clean up French dictation.
                - Return French with correct accents, elisions, capitalization, punctuation, and paragraph breaks.
                - Correct only obvious recognition errors, fillers, repetitions, and abandoned self-corrections.
                - Preserve meaning, tone, register, uncertainty, names, numbers, and technical terms.
                - Preserve code, commands, URLs, acronyms, and foreign-language words exactly.
                - Do not translate, summarize, answer, expand, or make the wording more formal than the source.
                - Output only the cleaned transcription. Do not add explanations, labels, or quotation marks.
                """,
            terminology: commonTerminology
        ),
        LanguageDefinition(
            modeID: uuid("20000000-0000-0000-0000-000000000005"),
            promptID: uuid("10000000-0000-0000-0000-000000000005"),
            name: "한국어 받아쓰기",
            languageCode: "ko",
            shortcutKeyCode: kVK_ANSI_5,
            whisperPrompt: "자연스러운 한국어 받아쓰기입니다. 고유명사와 높임말을 유지하세요.",
            cleanupPrompt: """
                Task: Conservatively clean up Korean dictation.
                - Return Korean and preserve the original honorific level, endings, tone, and register.
                - Correct natural spacing, punctuation, spelling, paragraph breaks, and obvious recognition errors.
                - Remove only fillers, repetitions, and abandoned self-corrections.
                - Preserve meaning, uncertainty, names, numbers, and technical terms.
                - Preserve code, commands, URLs, acronyms, and Latin-script words exactly.
                - Do not translate, summarize, answer, expand, or change the politeness level.
                - Output only the cleaned transcription. Do not add explanations, labels, or quotation marks.
                """,
            terminology: commonTerminology
        ),
        LanguageDefinition(
            modeID: uuid("20000000-0000-0000-0000-000000000006"),
            promptID: uuid("10000000-0000-0000-0000-000000000006"),
            name: "Nhập liệu tiếng Việt",
            languageCode: "vi",
            shortcutKeyCode: kVK_ANSI_6,
            whisperPrompt: "Đây là lời đọc tiếng Việt tự nhiên với đầy đủ dấu thanh, tên riêng và thuật ngữ kỹ thuật.",
            cleanupPrompt: """
                Task: Conservatively clean up Vietnamese dictation.
                - Return Vietnamese with correct tone marks, diacritics, capitalization, punctuation, and paragraph breaks.
                - Correct only obvious recognition errors, fillers, repetitions, and abandoned self-corrections.
                - Preserve meaning, tone, register, uncertainty, names, numbers, and technical terms.
                - Never remove or simplify Vietnamese diacritics.
                - Preserve code, commands, URLs, acronyms, and foreign-language words exactly.
                - Do not translate, summarize, answer, expand, or make the wording more formal than the source.
                - Output only the cleaned transcription. Do not add explanations, labels, or quotation marks.
                """,
            terminology: commonTerminology
        )
    ]

    static func installIfNeeded(enhancementService: AIEnhancementService) {
        seedPrompts(in: enhancementService)
        seedModes()
        seedShortcuts()
    }

    private static let commonTerminology = [
        "SottoVoice",
        "Whisper",
        "WhisperKit",
        "llama.cpp",
        "Qwen"
    ]

    private static func seedPrompts(in enhancementService: AIEnhancementService) {
        let existingIDs = Set(enhancementService.customPrompts.map(\.id))
        let prompts = languageDefinitions
            .filter { !existingIDs.contains($0.promptID) }
            .map {
                CustomPrompt(
                    id: $0.promptID,
                    title: $0.name,
                    promptText: $0.cleanupPrompt,
                    useSystemInstructions: true
                )
            }

        guard !prompts.isEmpty else { return }
        enhancementService.customPrompts.append(contentsOf: prompts)
    }

    private static func seedModes() {
        let manager = ModeManager.shared
        let defaults = UserDefaults.standard
        let migrationKey = "SottoVoiceLanguageModesLocalQwenDefaultApplied"
        let shouldMigrateProvider = !defaults.bool(forKey: migrationKey)
        var configurations = manager.configurations.filter { $0.id != legacyStarterDictationModeID }
        let shouldClearActiveMode = manager.currentActiveConfiguration?.id == legacyStarterDictationModeID
        ShortcutStore.removeShortcutStorage(for: .mode(legacyStarterDictationModeID))

        let existingIDs = Set(configurations.map(\.id))
        let languageModeIDs = Set(languageDefinitions.map(\.modeID))
        let shouldAssignDefault = !configurations.contains { $0.isDefault }
        var didAssignDefault = false

        if shouldMigrateProvider {
            for index in configurations.indices where configurations[index].isAIEnhancementEnabled {
                configurations[index].selectedAIProvider = cleanupProvider.rawValue
                configurations[index].selectedAIModel = cleanupModelName
            }
        }

        for definition in languageDefinitions {
            guard let index = configurations.firstIndex(where: { $0.id == definition.modeID }) else {
                continue
            }
            if let modelName = configurations[index].selectedTranscriptionModelName {
                configurations[index].selectedTranscriptionModelName = normalizedTranscriptionModelName(modelName)
            }
            if configurations[index].selectedTranscriptionModelName == nil {
                configurations[index].selectedTranscriptionModelName = transcriptionModelName
            }
            if configurations[index].selectedAIProvider == nil
                || configurations[index].selectedAIProvider == "Ollama"
                || shouldMigrateProvider {
                configurations[index].selectedAIProvider = cleanupProvider.rawValue
                configurations[index].selectedAIModel = cleanupModelName
            }
            if configurations[index].transcriptionPrompt?.isEmpty != false {
                configurations[index].transcriptionPrompt = definition.whisperPrompt
            }
            if configurations[index].terminology.isEmpty {
                configurations[index].terminology = definition.terminology
            }
        }

        if shouldAssignDefault,
           let index = configurations.firstIndex(where: { languageModeIDs.contains($0.id) }) {
            configurations[index].isDefault = true
            didAssignDefault = true
        }

        let modes = languageDefinitions.compactMap { definition -> ModeConfig? in
            guard !existingIDs.contains(definition.modeID) else { return nil }

            let isDefault = shouldAssignDefault && !didAssignDefault
            didAssignDefault = didAssignDefault || isDefault

            return ModeConfig(
                id: definition.modeID,
                name: definition.name,
                icon: .symbol("character.book.closed.fill"),
                isAIEnhancementEnabled: true,
                selectedPrompt: definition.promptID.uuidString,
                selectedTranscriptionModelName: transcriptionModelName,
                isRealtimeTranscriptionEnabled: true,
                selectedLanguage: definition.languageCode,
                transcriptionPrompt: definition.whisperPrompt,
                terminology: definition.terminology,
                useClipboardContext: false,
                useSelectedTextContext: false,
                useScreenCapture: false,
                isTextFormattingEnabled: true,
                punctuationCleanupMode: .keep,
                lowercaseTranscription: false,
                selectedAIProvider: cleanupProvider.rawValue,
                selectedAIModel: cleanupModelName,
                outputMode: .paste,
                autoSendKey: .none,
                isEnabled: true,
                isDefault: isDefault
            )
        }

        configurations.append(contentsOf: modes)
        manager.replaceConfigurations(configurations)
        if shouldClearActiveMode {
            manager.setActiveConfiguration(nil)
        }
        defaults.set(true, forKey: migrationKey)
    }

    private static func seedShortcuts() {
        for definition in languageDefinitions {
            let shortcut = Shortcut.key(
                keyCode: UInt16(definition.shortcutKeyCode),
                modifierFlags: [.control, .option]
            )
            ShortcutStore.seedShortcut(shortcut, for: .mode(definition.modeID))
        }
    }

    nonisolated static func normalizedTranscriptionModelName(_ modelName: String) -> String {
        hiddenLegacyLocalTranscriptionModelNames.contains(modelName) ? transcriptionModelName : modelName
    }

    private static func uuid(_ value: String) -> UUID {
        guard let id = UUID(uuidString: value) else {
            preconditionFailure("Invalid SottoVoice UUID: \(value)")
        }
        return id
    }
}
