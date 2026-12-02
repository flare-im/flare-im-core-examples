import FlareCoreAppleSDK
import FlareIMUI
import SwiftUI

struct StartConversationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var messaging: MessagingViewModel
    var onConversationOpened: ((AppConversation) -> Void)?
    @State private var kind: StartConversationKind = .single
    @State private var peerUserId = ""
    @State private var groupUserIds = ""
    @State private var isOpening = false
    @State private var localError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Open conversation")
                    .font(.headline.weight(.bold))
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: FlareSizes.fontSize2xl, weight: .medium))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, FlareDesign.Spacing.xl)
            .padding(.top, FlareDesign.Spacing.xl)
            .padding(.bottom, FlareDesign.Spacing.xl)

            VStack(alignment: .leading, spacing: FlareDesign.Spacing.lg) {
                VStack(alignment: .leading, spacing: FlareDesign.Spacing.sm) {
                    FormFieldView(label: kind == .single ? String(localized: "Peer ID") : String(localized: "Member IDs")) {
                        if kind == .single {
                            InputView(text: $peerUserId, placeholder: String(localized: "Enter the peer's real userId"))
                                .identifierInput()
                        } else {
                            InputView(text: $groupUserIds, placeholder: String(localized: "Enter member userIds separated by commas"))
                                .identifierInput()
                        }
                    }
                    Text(kind == .single ? "The conversation ID is generated automatically by the SDK via getOrCreateConversation" : "The group conversation is generated automatically by the SDK via getOrCreateGroupConversationByUserIds")
                        .font(.caption)
                        .foregroundStyle(FlareDesign.textTertiary)
                }

                VStack(alignment: .leading, spacing: FlareDesign.Spacing.sm) {
                    FormFieldView(label: String(localized: "Conversation type")) {
                        SegmentedControlView(
                            options: StartConversationKind.allCases.map(\.title),
                            selectedIndex: StartConversationKind.allCases.firstIndex(of: kind) ?? 0,
                            onSelect: { i in kind = StartConversationKind.allCases[i] }
                        )
                    }
                }
            }
            .padding(.horizontal, FlareDesign.Spacing.xl)

            if let validationMessage {
                InlineSheetBanner(
                    symbol: "info.circle.fill",
                    title: String(localized: "Needs adjustment"),
                    message: validationMessage,
                    tone: .warning
                )
                .padding(.horizontal, FlareDesign.Spacing.xl)
                .padding(.top, FlareDesign.Spacing.md)
            } else if let localError {
                InlineSheetBanner(
                    symbol: "exclamationmark.triangle.fill",
                    title: String(localized: "Couldn't open conversation"),
                    message: localError,
                    tone: .danger
                )
                .padding(.horizontal, FlareDesign.Spacing.xl)
                .padding(.top, FlareDesign.Spacing.md)
            }

            Spacer(minLength: 16)

            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(.plain)
                    .foregroundStyle(FlareDesign.textSecondary)
                Button("Open") {
                    openConversation()
                }
                .font(.subheadline.weight(.bold))
                .buttonStyle(.borderedProminent)
                .tint(FlareDesign.brand)
                .disabled(!canOpen)
                .overlay {
                    if isOpening {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    }
                }
                .opacity(isOpening ? 0.72 : 1)
                Spacer()
            }
            .padding(FlareDesign.Spacing.xl)
            .background(FlareDesign.surfaceAlt.opacity(0.55))
        }
        .background(FlareDesign.surface)
        .onAppear {
            peerUserId = messaging.startConversationDraft.peerUserId
            groupUserIds = messaging.startConversationDraft.groupUserIds
        }
    }

    private var trimmedPeer: String {
        peerUserId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var groupIds: [String] {
        groupUserIds
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var validationMessage: String? {
        switch kind {
        case .single:
            guard !trimmedPeer.isEmpty else { return nil }
            if trimmedPeer == messaging.currentUserId {
                return String(localized: "You can't start a direct chat with your own account; enter the peer's real userId.")
            }
            return nil
        case .group:
            if groupIds.contains(where: { $0 == messaging.currentUserId }) {
                return String(localized: "Only enter the other members' IDs; your own account is resolved from the server context.")
            }
            return nil
        }
    }

    private var canOpen: Bool {
        guard !isOpening, validationMessage == nil else { return false }
        switch kind {
        case .single:
            return !trimmedPeer.isEmpty
        case .group:
            return !groupIds.isEmpty
        }
    }

    private func openConversation() {
        localError = nil
        isOpening = true
        messaging.startConversationDraft.peerUserId = trimmedPeer
        messaging.startConversationDraft.groupUserIds = groupIds.joined(separator: ",")
        Task {
            let conversation: AppConversation?
            switch kind {
            case .single:
                conversation = await messaging.openPeerConversation()
            case .group:
                conversation = await messaging.openGroupConversation()
            }
            isOpening = false
            if let conversation {
                onConversationOpened?(conversation)
                dismiss()
            } else {
                localError = environment.lastError ?? String(localized: "Make sure the peer account exists, the local service is running, and the current protocol address is reachable.")
            }
        }
    }
}

private struct InlineSheetBanner: View {
    let symbol: String
    let title: String
    let message: String
    let tone: RuntimeTone

    var body: some View {
        HStack(alignment: .top, spacing: FlareDesign.Spacing.md) {
            Image(systemName: symbol)
                .font(.system(size: FlareSizes.fontSize2xl, weight: .bold))
                .foregroundStyle(iconColor)
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: FlareDesign.Spacing.xs) {
                Text(title)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(FlareDesign.textPrimary)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(FlareDesign.textSecondary)
                    .lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .padding(FlareDesign.Spacing.md)
        .background(backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: FlareDesign.radius, style: .continuous))
    }

    private var iconColor: Color {
        switch tone {
        case .danger: return FlareDesign.danger
        case .warning: return FlareDesign.warning
        case .success: return FlareDesign.success
        default: return FlareDesign.brand
        }
    }

    private var backgroundColor: Color {
        switch tone {
        case .danger: return FlareDesign.danger.opacity(0.10)
        case .warning: return FlareDesign.warning.opacity(0.12)
        case .success: return FlareDesign.success.opacity(0.12)
        default: return FlareDesign.brandSoft
        }
    }
}
