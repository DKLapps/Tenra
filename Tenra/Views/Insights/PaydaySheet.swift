//
//  PaydaySheet.swift
//  Tenra
//
//  "When is your payday?" on Analytics: a day of the month, for someone whose income is not a
//  repeating entry. "Until payday", the For today widget and nothing else read it
//  (`AppSettings.payday`, DailyAllowance.horizon); no income is recorded by it.
//

import SwiftUI

struct PaydaySheet: View {
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss

    @State private var day: Int?
    @State private var baseline = FormBaseline<Int?>()

    var body: some View {
        EditSheetContainer(
            title: String(localized: "analytics.payday.ask"),
            isSaveDisabled: day == nil,
            hasChanges: baseline.isChanged(day),
            wrapInForm: false,
            onSave: { save(day) },
            onCancel: { dismiss() }
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: AppSpacing.xs), count: 7),
                        spacing: AppSpacing.sm
                    ) {
                        ForEach(1...31, id: \.self) { number in
                            dayButton(number)
                        }
                    }
                    Text(String(localized: "analytics.payday.footnote"))
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.Text.secondary)
                    if coordinator.transactionsViewModel.appSettings.payday != nil {
                        DSButton(String(localized: "analytics.payday.remove"), appearance: .secondary, fullWidth: true) { save(nil) }
                            .accessibilityIdentifier("payday.remove")
                    }
                }
                .screenPadding()
                .padding(.vertical, AppSpacing.md)
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            guard day == nil else { return }
            day = coordinator.transactionsViewModel.appSettings.payday
            baseline.set(day)
        }
    }

    private func dayButton(_ number: Int) -> some View {
        let isSelected = day == number
        return Button {
            HapticManager.selection()
            day = number
        } label: {
            Text(String(number))
                .font(AppTypography.numbers(AppTypography.body))
                .foregroundStyle(isSelected ? AppColors.Text.onAccent : AppColors.Text.primary)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: AppIconSize.Tile.sm)
                .background {
                    if isSelected {
                        Circle().fill(AppColors.accentFill)
                    } else {
                        Circle().fill(AppColors.Background.container)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func save(_ chosen: Int?) {
        Task {
            await coordinator.settingsViewModel.updatePayday(chosen)
            await WidgetSnapshotBuilder.refresh(coordinator: coordinator)
        }
        dismiss()
    }
}
