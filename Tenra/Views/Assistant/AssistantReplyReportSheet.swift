//
//  AssistantReplyReportSheet.swift
//  Tenra
//
//  "Не то" under one of Ten's answers (AgentReplyReport, docs/domains/assistant.md §7): what was
//  wrong, a few words if the person wants, and, before anything goes, exactly what the developer
//  gets: the question and Ten's words. The cards' figures stay on the phone.
//

import SwiftUI

struct AssistantReplyReportSheet: View {
    let exchange: AgentFeedbackMessage.Exchange
    let transport: AgentFeedbackTransport
    /// Sent: the chat marks the answer reported.
    let onSent: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var reason: AgentFeedbackMessage.ReplyReason?
    @State private var comment = ""
    @State private var isSending = false
    @State private var failed = false

    var body: some View {
        EditSheetContainer(
            title: String(localized: "assistant.report.title"),
            saveTitle: String(localized: "assistant.report.send"),
            isSaveDisabled: reason == nil,
            isSaving: isSending,
            // A reason is one tap to pick again, a typed comment is not.
            hasChanges: !comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            wrapInForm: false,
            onSave: send,
            onCancel: { dismiss() }
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    // Four long reasons: rows with a check read whole, chips would scroll off.
                    FormSection {
                        ForEach(AgentFeedbackMessage.ReplyReason.allCases) { option in
                            UniversalRow(
                                AgentReplyReport.title(of: option),
                                accessory: .checkmark(isSelected: reason == option) {
                                    HapticManager.selection()
                                    reason = option
                                }
                            )
                        }
                    }
                    .screenPadding()

                    FormSection(footer: String(localized: "assistant.report.commentFooter")) {
                        FormTextField(
                            text: $comment,
                            placeholder: String(localized: "assistant.report.commentPlaceholder"),
                            style: .row,
                            limit: AgentReplyReport.commentLimit
                        )
                    }
                    .screenPadding()

                    FormSection(
                        header: String(localized: "assistant.report.sentHeader"),
                        footer: String(localized: "assistant.report.sentFooter")
                    ) {
                        sentText(String(localized: "assistant.report.question"), exchange.question)
                        if !exchange.answer.isEmpty {
                            sentText(String(localized: "assistant.report.answer"), exchange.answer)
                        }
                    }
                    .screenPadding()

                    if failed {
                        InlineStatusText(message: String(localized: "assistant.report.failed"), type: .error)
                            .screenPadding()
                    }
                }
                .padding(.vertical, AppSpacing.lg)
            }
        }
    }

    /// One part of what is sent, as the developer will read it.
    private func sentText(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text(title)
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Text.secondary)
            // Ten's words as the chat shows them (bold and lists), the asterisks sent as they are.
            Text(Self.rendered(text))
                .font(AppTypography.bodySmall)
                .foregroundStyle(AppColors.Text.primary)
                .lineLimit(8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, AppSpacing.md)
        .accessibilityElement(children: .combine)
    }

    /// Markdown's inline marks drawn, line breaks kept; the plain text when it does not parse.
    private static func rendered(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    private func send() {
        guard let reason, !isSending else { return }
        isSending = true
        failed = false
        let message = AgentReplyReport.message(reason: reason, comment: comment, exchange: exchange)
        Task {
            do {
                try await transport.feedback(message)
                UsageEvents.shared.count(.tenNotThat(reason))
                HapticManager.success()
                AccessibilityAnnouncer.announce(String(localized: "assistant.report.sent"))
                onSent()
                dismiss()
            } catch {
                isSending = false
                failed = true
            }
        }
    }
}
