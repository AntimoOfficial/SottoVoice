import Foundation

struct TranscriptionRuntimeConfiguration {
    let mode: ModeConfig?
    let model: any TranscriptionModel
    let language: String
    let isRealtimeEnabled: Bool

    var metadata: (name: String?, emoji: String?) {
        guard let mode, mode.isEnabled else {
            return (nil, nil)
        }
        return (mode.name, mode.icon.value)
    }

    var requestContext: TranscriptionRequestContext {
        TranscriptionRequestContext(
            language: language,
            prompt: resolvedTranscriptionPrompt
        )
    }

    private var resolvedTranscriptionPrompt: String? {
        let globalPrompt = UserDefaults.standard.string(forKey: "TranscriptionPrompt")
        let basePrompt = mode?.transcriptionPrompt?.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = basePrompt?.isEmpty == false ? basePrompt : globalPrompt
        let terminology = mode?.terminology.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? []

        guard !terminology.isEmpty else { return prompt }

        return [prompt, "Preferred terminology: \(terminology.joined(separator: ", "))"]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}

struct TranscriptionFormattingConfiguration {
    let mode: ModeConfig?
    let isTextFormattingEnabled: Bool
    let punctuationCleanupMode: PunctuationCleanupMode
    let lowercaseTranscription: Bool
}

struct EnhancementRuntimeConfiguration {
    let mode: ModeConfig?
    let isEnabled: Bool
    let prompt: CustomPrompt?
    let provider: AIProvider?
    let modelName: String?
    let useClipboardContext: Bool
    let useSelectedTextContext: Bool
    let useScreenCaptureContext: Bool

    func replacingPrompt(_ prompt: CustomPrompt) -> EnhancementRuntimeConfiguration {
        EnhancementRuntimeConfiguration(
            mode: mode,
            isEnabled: true,
            prompt: prompt,
            provider: provider,
            modelName: modelName,
            useClipboardContext: useClipboardContext,
            useSelectedTextContext: useSelectedTextContext,
            useScreenCaptureContext: useScreenCaptureContext
        )
    }
}

struct OutputRuntimeConfiguration {
    let mode: ModeConfig?
    let outputMode: ModeOutputMode
    let autoSendKey: AutoSendKey
}

@MainActor
enum ModeRuntimeResolver {
    static let cleanupProvider = AIProvider.embedded
    static let cleanupOutputRules = [
        "- Preserve code, commands, URLs, acronyms, and words already written in another language or script exactly.",
        "- Output only the cleaned transcription. Do not add explanations, labels, or quotation marks."
    ]

    static func transcriptionConfiguration(
        mode: ModeConfig? = nil,
        transcriptionModelManager: TranscriptionModelManager
    ) -> TranscriptionRuntimeConfiguration? {
        let mode = mode ?? ModeManager.shared.currentEffectiveConfiguration
        let model = resolvedModel(
            named: mode?.selectedTranscriptionModelName,
            transcriptionModelManager: transcriptionModelManager
        )

        guard let model else { return nil }

        let language = TranscriptionLanguageSupport.validLanguageOrFallback(
            mode?.selectedLanguage,
            for: model,
            realtimeEnabled: mode?.isRealtimeTranscriptionEnabled
        )

        return TranscriptionRuntimeConfiguration(
            mode: mode,
            model: model,
            language: language,
            isRealtimeEnabled: TranscriptionRealtimeSupport.isEnabled(for: model, modeValue: mode?.isRealtimeTranscriptionEnabled)
        )
    }

    static func transcriptionFormattingConfiguration(mode: ModeConfig? = nil) -> TranscriptionFormattingConfiguration {
        let mode = mode ?? ModeManager.shared.currentEffectiveConfiguration

        return TranscriptionFormattingConfiguration(
            mode: mode,
            isTextFormattingEnabled: mode?.isTextFormattingEnabled ?? UserDefaults.standard.bool(forKey: "IsTextFormattingEnabled"),
            punctuationCleanupMode: mode?.punctuationCleanupMode ?? PunctuationCleanupMode.current(),
            lowercaseTranscription: mode?.lowercaseTranscription ?? UserDefaults.standard.bool(forKey: "LowercaseTranscription")
        )
    }

    static func currentEnhancementConfiguration(
        mode: ModeConfig? = nil,
        enhancementService: AIEnhancementService,
        aiService: AIService
    ) -> EnhancementRuntimeConfiguration {
        let mode = mode ?? ModeManager.shared.currentEffectiveConfiguration
        let prompt = resolvedPrompt(
            promptId: mode?.selectedPrompt,
            terminology: mode?.terminology ?? [],
            enhancementService: enhancementService
        )
        let provider = cleanupProvider
        let modelName = resolvedEnhancementModelName(
            provider: provider,
            configuredModelName: mode?.selectedAIModel,
            aiService: aiService
        )

        return EnhancementRuntimeConfiguration(
            mode: mode,
            isEnabled: mode?.isAIEnhancementEnabled ?? false,
            prompt: prompt,
            provider: provider,
            modelName: modelName,
            useClipboardContext: mode?.useClipboardContext ?? false,
            useSelectedTextContext: mode?.useSelectedTextContext ?? true,
            useScreenCaptureContext: mode?.useScreenCapture ?? false
        )
    }

    static func outputConfiguration(mode: ModeConfig? = nil) -> OutputRuntimeConfiguration {
        let mode = mode ?? ModeManager.shared.currentEffectiveConfiguration

        return OutputRuntimeConfiguration(
            mode: mode,
            outputMode: mode?.outputMode ?? .paste,
            autoSendKey: mode?.autoSendKey ?? .none
        )
    }

    private static func resolvedModel(
        named modelName: String?,
        transcriptionModelManager: TranscriptionModelManager
    ) -> (any TranscriptionModel)? {
        if let modelName,
           let model = transcriptionModelManager.usableModels.first(where: { $0.name == modelName }) {
            return model
        }

        return transcriptionModelManager.usableModels.first
    }

    private static func resolvedPrompt(
        promptId: String?,
        terminology: [String],
        enhancementService: AIEnhancementService
    ) -> CustomPrompt? {
        guard let promptId,
              let uuid = UUID(uuidString: promptId),
              let prompt = enhancementService.allPrompts.first(where: { $0.id == uuid }) else {
            return nil
        }

        var promptText = prompt.promptText
        for rule in cleanupOutputRules where !promptText.contains(rule) {
            promptText += "\n\(rule)"
        }

        let terms = terminology.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if !terms.isEmpty {
            promptText += "\n- Preferred terminology: \(terms.joined(separator: ", "))."
        }

        return CustomPrompt(
            id: prompt.id,
            title: prompt.title,
            promptText: promptText,
            useSystemInstructions: prompt.useSystemInstructions
        )
    }

    private static func resolvedEnhancementModelName(
        provider: AIProvider?,
        configuredModelName: String?,
        aiService: AIService
    ) -> String? {
        guard let provider else { return nil }

        if provider == .localCLI {
            return nil
        }

        let models = aiService.availableModels(for: provider)
        if let configuredModelName,
           !configuredModelName.isEmpty,
           (models.isEmpty || models.contains(configuredModelName)) {
            return configuredModelName
        }

        if let firstModel = models.first {
            return firstModel
        }

        return provider.defaultModel
    }
}
