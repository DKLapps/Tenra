//
//  GoalDetailView.swift
//  Tenra
//
//  One savings goal (docs/domains/goals-and-debts.md), on EntityDetailScaffold: the saved
//  amount with the share of the target in the hero; "Add money" (a goal without an account)
//  and "Edit"; the target, what is left, the deadline, what to put aside each month and the
//  account it follows; then the contributions, newest first, in a card of AmountRows (a long
//  press deletes one, which breaks into dust). When the goal is reached (a contribution, an
//  edit, or the linked account's balance growing), confetti bursts once.
//

import SwiftUI

struct GoalDetailView: View {
    let goalStore: GoalStore
    let goalId: String

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.amountsHidden) private var amountsHidden
    @State private var showingEdit = false
    @State private var showingContribution = false
    @State private var showingDelete = false
    /// Bumped when the goal is reached: one confetti burst each time.
    @State private var celebrations = 0
    /// Bumped by each contribution that does not reach the goal (`.sparkleBurst`).
    @State private var contributionSparkles = 0
    /// Months left, what to put aside and overdue depend on the day: moved at midnight.
    @State private var today = Date()

    private var appSettings: AppSettings { coordinator.transactionsViewModel.appSettings }

    var body: some View {
        Group {
            if let goal = goalStore.goal(id: goalId) {
                scaffold(for: goal)
            } else {
                EmptyState(
                    icon: "target",
                    title: String(localized: "goal.notFound"),
                    description: String(localized: "goal.notFoundDescription")
                )
                .navigationTitle(String(localized: "goal.listTitle"))
            }
        }
        .usageFeature(.goal)
    }

    @ViewBuilder
    private func scaffold(for goal: SavingsGoal) -> some View {
        // A goal in another currency converts at the cached rates: drawn again when they change.
        let _ = coordinator.transactionStore.currencyRatesVersion
        let status = goalStore.status(for: goal, today: today)
        let follows = goalStore.followsAccount(goal)
        EntityDetailScaffold(
            navigationTitle: goal.name,
            navigationAmount: status.saved,
            navigationCurrency: goal.currency,
            primaryAction: follows ? nil : ActionConfig(
                title: String(localized: "goal.contribute"),
                systemImage: "plus",
                action: {
                    HapticManager.light()
                    showingContribution = true
                }
            ),
            secondaryAction: ActionConfig(
                title: String(localized: "button.edit"),
                systemImage: "pencil",
                action: {
                    HapticManager.selection()
                    showingEdit = true
                }
            ),
            infoRows: infoRows(for: goal, status: status, follows: follows),
            hero: {
                HeroSection(
                    icon: goal.iconSource ?? SavingsGoal.defaultIcon,
                    title: goal.name,
                    primaryAmount: status.saved,
                    primaryCurrency: goal.currency,
                    subtitle: String(format: String(localized: "goal.ofTarget"), amountText(goal.targetAmount, goal.currency)),
                    // HeroSection draws "label · NN%": the label is a word, not the share.
                    progress: ProgressConfig(
                        current: status.saved,
                        total: goal.targetAmount,
                        label: String(localized: "goal.savedShare"),
                        color: Color.income
                    )
                )
                // Money put towards the goal: a small burst of sparkles over it (DesignKit);
                // reaching the goal celebrates instead.
                .sparkleBurst(trigger: contributionSparkles, tint: Color.income)
            },
            customSections: {
                if !follows, !goal.contributions.isEmpty {
                    contributionsSection(for: goal)
                }
            },
            toolbarMenu: {
                AskAssistantMenuItem(topic: .goal(name: goal.name))
                Button {
                    HapticManager.selection()
                    showingEdit = true
                } label: {
                    Label(String(localized: "button.edit"), symbol: "pencil")
                }
                Divider()
                Button(role: .destructive) {
                    HapticManager.warning()
                    showingDelete = true
                } label: {
                    Label(String(localized: "button.delete"), symbol: "trash")
                }
            }
        )
        .heroAccentGlow(icon: goal.iconSource ?? SavingsGoal.defaultIcon)
        // The money sheet already played the success haptic.
        .celebration(trigger: celebrations, playsHaptic: false)
        .sheet(isPresented: $showingEdit) {
            GoalEditView(
                goal: goal,
                accounts: coordinator.transactionStore.accounts.filter { $0.loanInfo == nil },
                baseCurrency: appSettings.baseCurrency
            ) { updated in
                Task {
                    await goalStore.update(updated)
                    await checkReached()
                }
            }
        }
        .sheet(isPresented: $showingContribution) {
            MoneyEntrySheet(
                title: goal.name,
                icon: goal.iconSource ?? SavingsGoal.defaultIcon,
                subtitle: status.isReached ? nil : String(format: String(localized: "goal.leftAmount"), amountText(status.left, goal.currency)),
                currency: goal.currency,
                appSettings: appSettings
            ) { amount, date, note in
                Task {
                    await goalStore.addContribution(GoalContribution(amount: amount, date: date, note: note), to: goal.id)
                    if !(await checkReached()) { contributionSparkles += 1 }
                }
            }
        }
        .alert(String(localized: "goal.deleteTitle"), isPresented: $showingDelete) {
            Button(String(localized: "button.delete"), role: .destructive) {
                HapticManager.warning()
                Task { await goalStore.delete(id: goal.id) }
                dismiss()
            }
            Button(String(localized: "button.cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "goal.deleteMessage"))
        }
        // A linked account's balance can reach the target while the screen is open.
        .task(id: status.isReached) {
            await checkReached()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            today = Date()
        }
    }

    // MARK: - Sections

    private func infoRows(for goal: SavingsGoal, status: GoalProgress.Status, follows: Bool) -> [InfoRowConfig] {
        var rows = [
            InfoRowConfig(icon: "flag.checkered", label: String(localized: "goal.target"), amount: goal.targetAmount, currency: goal.currency)
        ]
        if !status.isReached {
            rows.append(InfoRowConfig(icon: "hourglass", label: String(localized: "goal.left"), amount: status.left, currency: goal.currency))
        }
        if let deadline = goal.deadline {
            rows.append(InfoRowConfig(
                icon: "calendar",
                label: String(localized: "goal.deadline"),
                value: status.isOverdue
                    ? String(localized: "goal.overdue")
                    : DateFormatters.displayDateOmittingCurrentYear(deadline),
                iconColor: status.isOverdue ? AppColors.Status.negative : AppColors.accent
            ))
        }
        if let monthly = status.monthly {
            rows.append(InfoRowConfig(icon: "calendar.badge.plus", label: String(localized: "goal.monthly"), amount: monthly, currency: goal.currency))
        }
        if follows, let account = coordinator.transactionStore.accounts.first(where: { $0.id == goal.linkedAccountId }) {
            rows.append(InfoRowConfig(icon: "building.columns", label: String(localized: "goal.account"), value: account.name))
        }
        if status.isReached, let reachedAt = goal.reachedAt {
            rows.append(InfoRowConfig(
                icon: "checkmark.seal",
                label: String(localized: "goal.reached"),
                value: DateFormatters.displayDateOmittingCurrentYear(reachedAt),
                iconColor: Color.income
            ))
        }
        return rows
    }

    private func contributionsSection(for goal: SavingsGoal) -> some View {
        let contributions = Array(goal.contributions.reversed())
        // The header 12 pt above the card; the card padded only at the sides, the rows' own 12 pt
        // above and below each (DesignKit 8.6.0).
        return VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(String(localized: "goal.contributions"))
            VStack(spacing: 0) {
                ForEach(contributions) { contribution in
                    VStack(spacing: 0) {
                        HistoryEntryRow(
                            date: contribution.date,
                            note: contribution.note,
                            amount: contribution.amount,
                            currency: goal.currency,
                            symbol: "plus"
                        )
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button(role: .destructive) {
                                HapticManager.warning()
                                Task {
                                    await goalStore.deleteContribution(id: contribution.id, from: goal.id)
                                    await checkReached()
                                }
                            } label: {
                                Label(String(localized: "button.delete"), symbol: "trash")
                            }
                        }
                        if contribution.id != contributions.last?.id {
                            RowDivider(inset: AppIconSize.Tile.sm + AppSpacing.md)
                        }
                    }
                    // A deleted entry breaks into dust, as a deleted transaction does.
                    .transition(AsymmetricTransition(insertion: OpacityTransition(), removal: DissolveTransition()))
                }
            }
            .padding(.horizontal, AppSpacing.lg)
            .cardStyle()
            .animation(AppAnimation.gentleSpring, value: contributions.map(\.id))
        }
        .screenPadding()
    }

    // MARK: - Helpers

    /// Celebrates a goal that has just been reached: Ten's moment over the app, or the
    /// confetti where Ten is not (TenMoments); true when it was reached.
    @discardableResult
    private func checkReached() async -> Bool {
        guard await goalStore.refreshReached(goalId: goalId) else { return false }
        let name = goalStore.goal(id: goalId)?.name ?? ""
        if !TenMoments.shared.celebrate(.goalReached(name: name), key: "goal:\(goalId)") {
            celebrations += 1
        }
        return true
    }

    private func amountText(_ amount: Double, _ currency: String) -> String {
        amountsHidden
            ? Formatting.hiddenAmount(currency: currency)
            : Formatting.formatCurrencySmart(amount, currency: currency)
    }
}

#Preview("Goal Detail") {
    let coordinator = AppCoordinator()
    NavigationStack {
        GoalDetailView(goalStore: coordinator.goalStore, goalId: "missing")
    }
    .environment(coordinator)
    .environment(coordinator.transactionStore)
    .environment(TimeFilterManager())
}
