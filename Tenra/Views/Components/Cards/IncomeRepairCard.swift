//
//  IncomeRepairCard.swift
//  Tenra
//
//  On Home while recurring income saved as an expense by a version before 1.13 is left
//  (TransactionStore.incomeSavedAsExpense): "Show the list" opens IncomeRepairView, ✕ hides the
//  card for good. It leaves by itself once nothing is left to fix. An adapter over DesignKit's
//  NoticeCard, as ICloudBackupAskCard.
//

import SwiftUI

struct IncomeRepairCard: View {
    /// ✕ on the card: never shown again.
    static let hiddenKey = "tenra.incomeRepair.hidden.v1"

    let onShow: () -> Void
    let onHide: () -> Void

    var body: some View {
        NoticeCard(
            title: String(localized: "incomeRepair.card.title"),
            message: String(localized: "incomeRepair.card.message"),
            actionTitle: String(localized: "incomeRepair.card.action"),
            actionSystemImage: "list.bullet",
            action: onShow,
            hideLabel: String(localized: "assistant.notice.hide"),
            onHide: onHide
        ) {
            Icon(
                source: .sfSymbol("arrow.down.left"),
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
    IncomeRepairCard(onShow: {}, onHide: {})
        .screenPadding()
}
