import Foundation

enum AppDefaults {
    static func registerDefaults() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            // Onboarding & General
            "hasCompletedOnboardingV2": false,
            "hasPreparedOnboardingV2": false,
            "enableAnnouncements": true,

            // Clipboard
            "restoreClipboardAfterPaste": false,
            "clipboardRestoreDelay": 2.0,
            "useAppleScriptPaste": false,

            // Audio & Media
            "isSystemMuteEnabled": true,
            "audioResumptionDelay": 0.0,
            "isPauseMediaEnabled": false,
            CustomSoundManager.SoundType.start.builtInSoundKey: CustomSoundManager.SoundType.start.defaultBuiltInSound.rawValue,
            CustomSoundManager.SoundType.stop.builtInSoundKey: CustomSoundManager.SoundType.stop.defaultBuiltInSound.rawValue,

            // Recording & Transcription
            "IsTextFormattingEnabled": true,
            "IsVADEnabled": true,
            "RemovePunctuation": false,
            "LowercaseTranscription": false,
            "SelectedLanguage": "zh",
            "AppendTrailingSpace": true,
            "RecorderType": "mini",

            // Cleanup
            "IsTranscriptionCleanupEnabled": false,
            "TranscriptionRetentionMinutes": 1440,
            "IsAudioCleanupEnabled": false,
            "AudioRetentionPeriod": 7,

            // UI & Behavior
            "IsMenuBarOnly": false,
            // Shortcuts
            "isMiddleClickToggleEnabled": false,
            "middleClickActivationDelay": 200,

            // Enhancement
            "SkipShortEnhancement": false,
            "ShortEnhancementWordThreshold": 3,
            "EnhancementTimeoutSeconds": 15,
            "EnhancementRetryOnTimeout": true,
            "selectedAIProvider": AIProvider.embedded.rawValue,
            "SottoVoiceLocalSelectedModel": EmbeddedLLMService.modelName,

            // Model
            "PrewarmModelOnWake": true,

        ])

        let migrationKey = "SottoVoiceLocalQwenDefaultApplied"
        if !defaults.bool(forKey: migrationKey) {
            defaults.set(AIProvider.embedded.rawValue, forKey: "selectedAIProvider")
            defaults.set(EmbeddedLLMService.modelName, forKey: "SottoVoiceLocalSelectedModel")
            defaults.set(true, forKey: migrationKey)
        }

        if let currentModel = defaults.string(forKey: "CurrentTranscriptionModel") {
            defaults.set(
                SottoVoiceDefaults.normalizedTranscriptionModelName(currentModel),
                forKey: "CurrentTranscriptionModel"
            )
        }

        PunctuationCleanupMode.migrateLegacyUserDefaultIfNeeded()
        PasteMethod.migrateLegacyUserDefaultIfNeeded()
    }
}
