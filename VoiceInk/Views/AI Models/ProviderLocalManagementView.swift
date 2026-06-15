import SwiftUI
import AppKit

private struct ProviderSectionHeader: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct LocalEnhancementProviderManagementView: View {
    @EnvironmentObject private var aiService: AIService

    @State private var isEmbeddedExpanded = false
    @State private var embeddedRefreshError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ProviderSectionHeader(
                title: "Local Cleanup Model",
                subtitle: "Qwen runs on this Mac and cleans transcripts without an external API."
            )
            .padding(.top, 8)

            VStack(spacing: 0) {
                LocalProviderDisclosureRow(
                    title: Text(verbatim: "SottoVoice Local"),
                    subtitle: Text(EmbeddedLLMService.modelName),
                    systemImage: "cpu",
                    statusTitle: embeddedStatusTitle,
                    isExpanded: $isEmbeddedExpanded
                ) {
                    embeddedConfiguration
                }

            }
            .background(AppMaterialCardBackground(cornerRadius: 11))
        }
        .onAppear {
            aiService.refreshEmbeddedLLMAvailabilityInBackground()
        }
    }

    private var embeddedStatusTitle: Text {
        if aiService.isEmbeddedLLMRefreshing {
            return Text("Checking")
        }

        if !aiService.connectedProviders.contains(.embedded) {
            return Text("Not installed")
        }

        return Text("Ready")
    }

    private var embeddedConfiguration: some View {
        LocalProviderExpandedContent {
            LocalProviderFormRow(title: "Runtime") {
                Text("Managed by SottoVoice")
                    .foregroundStyle(.secondary)
            }

            Divider()
                .padding(.leading, LocalProviderMetrics.labelWidth + 12)

            LocalProviderFormRow(title: "Model") {
                Text(EmbeddedLLMService.modelName)
                    .textSelection(.enabled)
            }

            if let embeddedRefreshError {
                Text(embeddedRefreshError)
                    .font(.caption)
                    .foregroundStyle(AppTheme.Status.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, LocalProviderMetrics.labelWidth + 12)
            }

            Button("Refresh Status") {
                Task { @MainActor in
                    let result = await aiService.refreshEmbeddedLLMAvailability()
                    embeddedRefreshError = result.errorMessage
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(aiService.isEmbeddedLLMRefreshing)
        }
    }

}

private enum LocalProviderMetrics {
    static let labelWidth: CGFloat = 72
}

private struct LocalProviderDisclosureRow<Content: View>: View {
    let title: Text
    let subtitle: Text
    let systemImage: String
    let statusTitle: Text
    @Binding var isExpanded: Bool
    let content: () -> Content

    init(
        title: Text,
        subtitle: Text,
        systemImage: String,
        statusTitle: Text,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.statusTitle = statusTitle
        self._isExpanded = isExpanded
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.smooth(duration: 0.18)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: systemImage)
                        .font(.system(size: 14, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(AppTheme.Surface.control)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(AppTheme.Border.control.opacity(0.3), lineWidth: 1)
                                )
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        title
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)

                        subtitle
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 12)

                    statusTitle
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider()
                    .padding(.leading, 58)

                content()
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 14)
                    .transition(.opacity)
            }
        }
    }
}

private struct LocalProviderExpandedContent<Content: View>: View {
    let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LocalProviderFormRow<Content: View>: View {
    let title: LocalizedStringKey
    let content: () -> Content

    init(title: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: LocalProviderMetrics.labelWidth, alignment: .leading)

            content()

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
