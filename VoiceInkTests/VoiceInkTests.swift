//
//  VoiceInkTests.swift
//  VoiceInkTests
//
//  Created by Prakash Joshi on 15/10/2024.
//

import Foundation
import Testing
@testable import VoiceInk

struct VoiceInkTests {

    @MainActor
    @Test func sottoVoiceLanguageDefinitionsCoverInitialScope() {
        let definitions = SottoVoiceDefaults.languageDefinitions

        #expect(Set(definitions.map(\.languageCode)) == Set(["zh", "ja", "en", "fr", "ko", "vi"]))
        #expect(Set(definitions.map(\.shortcutKeyCode)).count == definitions.count)
        #expect(definitions.allSatisfy { !$0.whisperPrompt.isEmpty && !$0.cleanupPrompt.isEmpty })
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
        let suiteName = "VoiceInkTests.permissionRecheck"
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
