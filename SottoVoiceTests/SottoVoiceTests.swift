//
//  SottoVoiceTests.swift
//  SottoVoiceTests
//
//  Created by Prakash Joshi on 15/10/2024.
//

import Foundation
import Testing
@testable import SottoVoice

struct SottoVoiceTests {

    @MainActor
    @Test func sottoVoiceLanguageDefinitionsCoverInitialScope() {
        let definitions = SottoVoiceDefaults.languageDefinitions

        #expect(Set(definitions.map(\.languageCode)) == Set(["zh", "ja", "en", "fr", "ko", "vi"]))
        #expect(Set(definitions.map(\.shortcutKeyCode)).count == definitions.count)
        #expect(definitions.allSatisfy { !$0.whisperPrompt.isEmpty && !$0.cleanupPrompt.isEmpty })
    }

    @MainActor
    @Test func sottoVoiceVisibleLocalModelsAreMinimal() {
        let localModelNames = Set(
            TranscriptionModelRegistry.models
                .filter { $0.provider == .whisper }
                .map(\.name)
        )

        #expect(localModelNames == SottoVoiceDefaults.visibleLocalTranscriptionModelNames)
    }

    @MainActor
    @Test func legacyWhisperModelNamesNormalizeToSottoVoiceDefault() {
        #expect(SottoVoiceDefaults.normalizedTranscriptionModelName("ggml-large-v3-turbo") == "ggml-large-v3-turbo-q5_0")
        #expect(SottoVoiceDefaults.normalizedTranscriptionModelName("custom-domain-model") == "custom-domain-model")
    }

    @Test func appLanguageSelectionSupportsSystemEnglishAndSimplifiedChinese() {
        #expect(AppLanguage.system.locale == nil)
        #expect(AppLanguage.english.locale?.identifier == "en")
        #expect(AppLanguage.simplifiedChinese.locale?.identifier == "zh-Hans")
        #expect(AppLanguage.system.appleLanguages == nil)
        #expect(AppLanguage.english.appleLanguages == ["en"])
        #expect(AppLanguage.simplifiedChinese.appleLanguages == ["zh-Hans"])
    }

    @Test func appLanguagePreferenceWritesAppleLanguagesOverride() throws {
        let suiteName = "SottoVoiceTests.AppLanguagePreference.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        AppLanguage.applyLanguagePreference(rawValue: AppLanguage.simplifiedChinese.rawValue, defaults: defaults)
        #expect(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"] as? [String] == ["zh-Hans"])

        AppLanguage.applyLanguagePreference(rawValue: AppLanguage.system.rawValue, defaults: defaults)
        #expect(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"] == nil)
    }

    @Test func modeConfigurationPreservesLanguagePromptAndTerminology() throws {
        let original = ModeConfig(
            name: "Vietnamese",
            isAIEnhancementEnabled: true,
            selectedLanguage: "vi",
            transcriptionPrompt: "Vietnamese prompt",
            terminology: ["SottoVoice", "Qwen"]
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(ModeConfig.self, from: data)

        #expect(decoded.transcriptionPrompt == original.transcriptionPrompt)
        #expect(decoded.terminology == original.terminology)
    }

    @Test func embeddedProviderHasNoExternalCredentialOrServiceRequirement() {
        #expect(AIProvider.embedded.requiresAPIKey == false)
        #expect(AIProvider.embedded.defaultModel == EmbeddedLLMService.modelName)
        #expect(AIProvider.embedded.baseURL.isEmpty)
        #expect(EmbeddedLLMService.startupTimeout >= 30)
    }

    @MainActor
    @Test func localQwenIsTheDefaultCleanupProvider() {
        #expect(SottoVoiceDefaults.cleanupProvider == .embedded)
        #expect(SottoVoiceDefaults.cleanupModelName == EmbeddedLLMService.modelName)
        #expect(SottoVoiceDefaults.cleanupProvider.requiresAPIKey == false)
        #expect(ModeRuntimeResolver.cleanupProvider == .embedded)
        #expect(ModeRuntimeResolver.cleanupOutputRules.count == 2)
        #expect(!OnboardingStage.allCases.contains { $0.rawValue == "api" })
        #expect(OnboardingStage.baseStepCount == 2)
    }

    @Test func enhancementOutputFilterRemovesQwenThinkingBlocks() {
        let response = """
        <think>
        internal reasoning
        </think>

        Xin chào, hôm nay tôi muốn học tiếng Việt.
        """

        #expect(
            AIEnhancementOutputFilter.filter(response)
                == "Xin chào, hôm nay tôi muốn học tiếng Việt."
        )
    }

    @MainActor
    @Test func permissionRecheckPublishesBusyStateAndCanBeCancelled() {
        let suiteName = "SottoVoiceTests.permissionRecheck"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let coordinator = OnboardingCoordinator(defaults: defaults)
        coordinator.permissions.recheckPermissionStatuses()

        #expect(coordinator.isRecheckingPermissions)

        coordinator.permissions.cancelRefreshTask()

        #expect(!coordinator.isRecheckingPermissions)
    }

}
