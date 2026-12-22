//
//  BillingIssueCard.swift
//  Tenra
//
//  On Home while the App Store cannot charge for Tenra Pro (`ProStatus.billingIssue`): the
//  payment did not go through, until when Pro stays, and "Check the card", which opens the Apple
//  Account's payment method. ✕ hides it for this payment (`hiddenKey` keeps the date it was hidden
//  for); it leaves by itself once the payment goes through. An adapter over DesignKit's
//  NoticeCard, as ICloudBackupAskCard.
//

import SwiftUI

struct BillingIssueCard: View {
    /// The `expirationDate` (seconds since 1970) of the failed payment whose card was hidden.
    nonisolated static let hiddenKey = "tenra.premium.billingIssueHidden.v1"

    let proUntil: Date
    let onCheck: () -> Void
    let onHide: () -> Void

    /// The day Pro closes when Home shows the card: a failed payment not hidden yet.
    static func shownUntil(_ status: ProStatus?, hidden: Double) -> Date? {
        guard let status, status.billingIssue, let end = status.expirationDate,
              end.timeIntervalSince1970 != hidden else { return nil }
        return end
    }

    var body: some View {
        NoticeCard(
            title: String(localized: "billingIssue.title"),
            message: String(
                format: String(localized: "billingIssue.message"),
                DateFormatters.day(proUntil, includeYear: false, abbreviated: false)
            ),
            actionTitle: String(localized: "billingIssue.action"),
            actionSystemImage: "creditcard",
            action: onCheck,
            hideLabel: String(localized: "assistant.notice.hide"),
            onHide: onHide
        ) {
            Icon(
                source: .sfSymbol("creditcard.trianglebadge.exclamationmark.fill"),
                style: .circle(
                    size: NoticeCardMetrics.leadingSize,
                    tint: .monochrome(AppColors.Status.warningText),
                    backgroundColor: AppColors.pale(AppColors.Status.warning)
                )
            )
        }
    }
}

#Preview {
    BillingIssueCard(proUntil: Date().addingTimeInterval(4 * 86_400), onCheck: {}, onHide: {})
        .screenPadding()
}
