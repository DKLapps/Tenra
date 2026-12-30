//
//  WhatIfView.swift
//  Tenra
//
//  "What if…" on Analytics: the money until payday, with a daily pace under the finger and purchases
//  or income tried on. The line falls day by day with a step at each payment, against "if nothing
//  changes". Nothing is recorded; "Keep to 8 000 ₸ a day" sets the goal "Until payday" and the widget
//  show (AppSettings.spendingGoal). The figures: WhatIfForecast.
//

import SwiftUI

struct WhatIfView: View {
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.amountsHidden) private var amountsHidden
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var value: DailyAllowance.Value?
    @State private var hasLoaded = false
    /// Nil until the slider is touched: the usual day, or the goal that runs.
    @State private var perDay: Double?
    @State private var changes: [WhatIfForecast.Change] = []
    @State private var addition: Addition?
    @State private var selection: Double?

    private static let paymentLimit = 2
    private static let creatureSize: CGFloat = 132

    enum Addition: String, Identifiable {
        case purchase, income
        var id: String { rawValue }
    }

    var body: some View {
        ScrollView {
            if let value {
                content(WhatIfForecast(value: value, perDay: perDay ?? startingPace(value), changes: changes))
                    .padding(.vertical, AppSpacing.md)
                    .readableWidth()
            } else if hasLoaded {
                EmptyState(
                    icon: "wallet.bifold",
                    title: String(localized: "analytics.whatIf.empty.title"),
                    description: String(localized: "analytics.whatIf.empty.text")
                )
            }
        }
        .navigationTitle(String(localized: "analytics.whatIf.title"))
        .navigationBarTitleDisplayMode(.inline)
        // The slider and the chart are dragged sideways: a miss beside them does not close the screen.
        .backSwipeFromEdge()
        .sheet(item: $addition) { addition in
            WhatIfChangeSheet(
                isIncome: addition == .income, currency: coordinator.transactionStore.baseCurrency,
                lastDay: lastDay, appSettings: coordinator.transactionsViewModel.appSettings
            ) { change in
                withAnimation(AppAnimation.smooth) { changes.append(change) }
            }
        }
        .task {
            value = await DailyAllowance.value(
                store: coordinator.transactionStore, payday: coordinator.transactionsViewModel.appSettings.payday
            )
            hasLoaded = true
        }
    }

    private var goal: SpendingGoal? {
        let settings = coordinator.transactionsViewModel.appSettings
        guard let goal = settings.spendingGoal,
              goal.isActive(on: Date(), currency: coordinator.transactionStore.baseCurrency) else { return nil }
        return goal
    }

    /// Something differs from the usual days: there is "if nothing changes" to compare with.
    private var isChanged: Bool { perDay != nil || !changes.isEmpty || goal != nil }

    private func startingPace(_ value: DailyAllowance.Value) -> Double {
        goal?.perDay ?? value.usualPerDay ?? value.amount
    }

    /// The day before the money is counted to.
    private var lastDay: Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: max(0, (value?.days ?? 1) - 1), to: calendar.startOfDay(for: Date())) ?? Date()
    }

    private func content(_ forecast: WhatIfForecast) -> some View {
        VStack(spacing: AppSpacing.xl) {
            header(forecast)
            chart(forecast)
            pace(forecast)
            list(forecast)
            goalButton(forecast)
        }
        .screenPadding()
    }

    // MARK: - What is left

    private func header(_ forecast: WhatIfForecast) -> some View {
        let shown = selection.map { balance(on: Int($0.rounded()), of: forecast) } ?? forecast.left
        return HStack(alignment: .center, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(caption(isShort: shown < 0))
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
                FormattedAmountText(
                    amount: abs(shown), currency: forecast.value.currency,
                    fontSize: AppTypography.h1, fontWeight: .bold,
                    color: shown < 0 ? AppColors.Status.negativeText : AppColors.Status.positiveText
                )
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
                if let unchanged = forecast.value.leftAtUsualPace {
                    Text(String(
                        format: String(localized: unchanged < 0 ? "analytics.whatIf.unchanged.short" : "analytics.whatIf.unchanged.left"),
                        money(abs(unchanged))
                    ))
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
                    // The same figure until something moves; its place is kept, so nothing jumps then.
                    .opacity(isChanged ? 1 : 0)
                    .accessibilityHidden(!isChanged)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if !dynamicTypeSize.isAccessibilitySize {
                // Ten with the piggy bank: both take the figure to heart.
                ParticleCreature(mood: forecast.left < 0 ? .worried : .happy, accessories: [.piggyBank])
                    .frame(width: Self.creatureSize, height: Self.creatureSize)
                    .accessibilityHidden(true)
            }
        }
    }

    private func caption(isShort: Bool) -> String {
        if let selection {
            let day = Calendar.current.date(byAdding: .day, value: Int(selection.rounded()), to: Date()) ?? Date()
            return String(
                format: String(localized: isShort ? "analytics.whatIf.day.short" : "analytics.whatIf.day.left"),
                DateFormatters.day(day, includeYear: false)
            )
        }
        if value?.income != nil {
            return String(localized: isShort ? "analytics.whatIf.payday.short" : "analytics.whatIf.payday.left")
        }
        return String(localized: isShort ? "analytics.whatIf.monthEnd.short" : "analytics.whatIf.monthEnd.left")
    }

    private func balance(on day: Int, of forecast: WhatIfForecast) -> Double {
        forecast.line(from: Date()).last { $0.day == day }?.balance ?? forecast.left
    }

    // MARK: - The line

    private func chart(_ forecast: WhatIfForecast) -> some View {
        let today = Date()
        let points = forecast.line(from: today)
        let days = max(1, forecast.value.days)
        let showsComparison = isChanged && isApart(forecast)
        return VStack(alignment: .leading, spacing: AppSpacing.sm) {
            OverlayLineChart(
                points: points.map { .init(x: Double($0.day), y: $0.balance) },
                comparison: showsComparison
                    ? forecast.unchangedLine(from: today).map { .init(x: Double($0.day), y: $0.balance) } : [],
                length: 0...Double(days),
                color: forecast.left < 0 ? AppColors.Status.negative : AppColors.Status.positive,
                comparisonStyle: .dashed,
                axis: axis(days: days),
                marks: marks(points, forecast: forecast),
                showsZero: true,
                selection: $selection,
                accessibilityLabel: String(localized: "analytics.whatIf.chart"),
                accessibilityValue: { position in
                    let day = Int(position.rounded())
                    let date = Calendar.current.date(byAdding: .day, value: day, to: today) ?? today
                    return String(
                        format: String(localized: "insights.pairFormat"),
                        DateFormatters.day(date, includeYear: false), money(balance(on: day, of: forecast))
                    )
                }
            )
            if showsComparison {
                HStack(spacing: AppSpacing.xs) {
                    ForEach(0..<2, id: \.self) { _ in
                        Capsule().fill(AppColors.Text.tertiary).frame(width: AppSpacing.sm, height: AppSpacing.xxs)
                    }
                    Text(String(localized: "analytics.whatIf.legend"))
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.Text.secondary)
                }
                .accessibilityHidden(true)
            }
        }
    }

    /// The two lines end far enough from each other to be told apart; the header has the figure anyway.
    private func isApart(_ forecast: WhatIfForecast) -> Bool {
        guard let unchanged = forecast.value.leftAtUsualPace else { return false }
        let height = max(abs(forecast.value.startBalance), abs(forecast.left), abs(unchanged))
        return abs(forecast.left - unchanged) >= height * 0.03
    }

    private func axis(days: Int) -> [OverlayLineChart.AxisLabel] {
        let calendar = Calendar.current
        var labels: [OverlayLineChart.AxisLabel] = [.init(x: 0, text: String(localized: "chart.today"), isCurrent: true)]
        for day in Set([days / 2, days]).sorted() where day > 0 {
            guard let date = calendar.date(byAdding: .day, value: day, to: Date()) else { continue }
            labels.append(.init(x: Double(day), text: DateFormatters.day(date, includeYear: false, abbreviated: true)))
        }
        return labels
    }

    /// The names of the two largest steps, halfway down each.
    private func marks(_ points: [WhatIfForecast.Point], forecast: WhatIfForecast) -> [OverlayLineChart.Mark] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        let named = forecast.value.outflows.map { (name: $0.label, amount: $0.amount, date: $0.date) }
            + changes.map { (name: $0.name, amount: abs($0.amount), date: $0.date) }
        return named.sorted { $0.amount > $1.amount }.prefix(2).compactMap { step in
            let day = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: step.date)).day ?? 0
            let sides = points.filter { $0.day == day }.map(\.balance)
            guard let before = sides.first, let after = sides.last, sides.count == 2 else { return nil }
            return .init(x: Double(day), y: (before + after) / 2, text: step.name)
        }
    }

    // MARK: - The pace

    private func pace(_ forecast: WhatIfForecast) -> some View {
        let scale = WhatIfForecast.scale(for: forecast.value, goal: goal?.perDay)
        return FormSection {
            UniversalRow(
                String(localized: "analytics.whatIf.perDay"),
                hint: forecast.value.usualPerDay.map { String(format: String(localized: "analytics.payday.usual"), money($0)) },
                accessory: .slider(
                    Binding(
                        get: { min(forecast.perDay, scale.max) },
                        set: { perDay = $0 }
                    ),
                    in: 0...scale.max, step: scale.step, valueText: money(forecast.perDay)
                )
            )
            .accessibilityIdentifier("whatIf.perDay")
        }
    }

    // MARK: - What is counted

    private func list(_ forecast: WhatIfForecast) -> some View {
        let payments = forecast.value.outflows.enumerated().sorted { $0.element.amount > $1.element.amount }
        let store = coordinator.transactionStore
        return FormSection {
            ForEach(changes) { change in
                row(
                    icon: .sfSymbol(change.amount < 0 ? "bag" : "arrow.down.circle"), tint: AppColors.accent,
                    name: change.name, date: change.date, amount: change.amount
                ) {
                    Button {
                        HapticManager.light()
                        withAnimation(AppAnimation.smooth) { changes.removeAll { $0.id == change.id } }
                    } label: {
                        Icon("xmark", size: AppIconSize.sm)
                            .foregroundStyle(AppColors.Text.secondary)
                            .frame(width: AppIconSize.Tile.sm, height: AppIconSize.Tile.sm)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "button.delete"))
                }
            }
            ForEach(payments.prefix(Self.paymentLimit), id: \.offset) { payment in
                let item = AllowancePaymentItem.of(payment.element, index: payment.offset, store: store)
                row(icon: item.icon, tint: item.tint, name: item.label, date: item.date, amount: -item.amount) {
                    Icon("lock", size: AppIconSize.sm)
                        .foregroundStyle(AppColors.Text.tertiary)
                        .frame(width: AppIconSize.Tile.sm)
                        .accessibilityHidden(true)
                }
            }
            if payments.count > Self.paymentLimit {
                let rest = payments.dropFirst(Self.paymentLimit)
                NavigationLink {
                    UpcomingPaymentsView()
                } label: {
                    HStack(spacing: AppSpacing.md) {
                        Icon("repeat", size: AppIconSize.lg)
                            .foregroundStyle(AppColors.accent)
                            .frame(width: AppIconSize.Tile.sm)
                            .accessibilityHidden(true)
                        Text(String(
                            format: NSLocalizedString("analytics.whatIf.morePayments", comment: "Count with plural forms in Localizable.stringsdict"),
                            rest.count
                        ))
                        .font(AppTypography.body)
                        .foregroundStyle(AppColors.Text.primary)
                        Spacer(minLength: 0)
                        FormattedAmountText(
                            amount: rest.reduce(0) { $0 + $1.element.amount }, currency: forecast.value.currency,
                            color: AppColors.Text.primary
                        )
                        DisclosureChevron()
                    }
                    .padding(.vertical, AppSpacing.md)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .rowDividerInset(AppIconSize.Tile.sm + AppSpacing.md)
            }
            UniversalRow(
                String(localized: "analytics.whatIf.addPurchase"), icon: "plus.circle", titleColor: AppColors.Text.action,
                accessory: .action { addition = .purchase }
            )
            .accessibilityIdentifier("whatIf.addPurchase")
            UniversalRow(
                String(localized: "analytics.whatIf.addIncome"), icon: "plus.circle", titleColor: AppColors.Text.action,
                accessory: .action { addition = .income }
            )
        }
    }

    private func row<Trailing: View>(
        icon: IconSource?, tint: Color?, name: String, date: Date, amount: Double, @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: AppSpacing.md) {
            if let tint {
                Icon(source: icon, style: .circle(
                    size: AppIconSize.Tile.sm, tint: .monochrome(tint), backgroundColor: AppColors.pale(tint)
                ))
                .accessibilityHidden(true)
            } else {
                Icon(source: icon, size: AppIconSize.Tile.sm)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(name)
                    .font(AppTypography.body)
                    .foregroundStyle(AppColors.Text.primary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                Text(DateFormatters.day(date, includeYear: false))
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.Text.secondary)
            }
            Spacer(minLength: 0)
            FormattedAmountText(
                amount: abs(amount), currency: value?.currency ?? "", prefix: amount > 0 ? "+" : "",
                color: amount > 0 ? .incomeText : AppColors.Text.primary
            )
            .lineLimit(1)
            .layoutPriority(1)
            trailing()
        }
        .padding(.vertical, AppSpacing.sm)
        .rowDividerInset(AppIconSize.Tile.sm + AppSpacing.md)
    }

    // MARK: - The goal

    private func goalButton(_ forecast: WhatIfForecast) -> some View {
        let pace = forecast.perDay.rounded()
        return VStack(spacing: AppSpacing.sm) {
            if let goal, goal.perDay == pace {
                DSButton(String(localized: "analytics.goal.remove"), appearance: .secondary, fullWidth: true) { set(nil) }
                    .accessibilityIdentifier("whatIf.goal.remove")
            } else {
                DSButton(String(format: String(localized: "analytics.whatIf.keepTo"), money(pace)), fullWidth: true) {
                    let until = Calendar.current.date(byAdding: .day, value: 1, to: lastDay) ?? lastDay
                    set(SpendingGoal(perDay: pace, currency: forecast.value.currency, until: FastDateParser.string(from: until)))
                }
                .disabled(pace <= 0)
                .accessibilityIdentifier("whatIf.goal")
                Text(String(localized: "analytics.whatIf.goalNote"))
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.Text.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func set(_ goal: SpendingGoal?) {
        HapticManager.success()
        Task {
            await coordinator.settingsViewModel.updateSpendingGoal(goal)
            await WidgetSnapshotBuilder.refresh(coordinator: coordinator)
        }
        dismiss()
    }

    private func money(_ amount: Double) -> String {
        AnalyticsMoney.text(amount, currency: value?.currency ?? "", hidden: amountsHidden)
    }
}

/// A purchase or an income to try on: how much, which day and, if the person wants, a name.
private struct WhatIfChangeSheet: View {
    let isIncome: Bool
    let currency: String
    let lastDay: Date
    let appSettings: AppSettings
    let onAdd: (WhatIfForecast.Change) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var typedCurrency = ""
    @State private var date = Date()
    @State private var name = ""

    private var amount: Double? {
        guard let typed = AmountFormatter.parse(amountText).map({ NSDecimalNumber(decimal: $0).doubleValue }), typed > 0 else { return nil }
        return typedCurrency == currency || typedCurrency.isEmpty
            ? typed : CurrencyConverter.convertSync(amount: typed, from: typedCurrency, to: currency)
    }

    var body: some View {
        EditSheetContainer(
            title: String(localized: isIncome ? "analytics.whatIf.income" : "analytics.whatIf.purchase"),
            isSaveDisabled: amount == nil,
            hasChanges: !amountText.isEmpty || !name.isEmpty,
            wrapInForm: false,
            onSave: {
                guard let amount else { return }
                let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                onAdd(WhatIfForecast.Change(
                    name: title.isEmpty ? String(localized: isIncome ? "analytics.whatIf.income" : "analytics.whatIf.purchase") : title,
                    amount: isIncome ? amount : -amount, date: date
                ))
                dismiss()
            },
            onCancel: { dismiss() }
        ) {
            ScrollView {
                VStack(spacing: AppSpacing.lg) {
                    AmountInputView(
                        amount: $amountText,
                        selectedCurrency: $typedCurrency,
                        errorMessage: nil,
                        baseCurrency: currency,
                        accountCurrencies: [currency],
                        appSettings: appSettings
                    )
                    FormSection(footer: String(localized: "analytics.whatIf.notRecorded")) {
                        UniversalRow(
                            String(localized: "analytics.whatIf.date"), icon: "calendar",
                            accessory: .date($date, from: Date(), through: lastDay)
                        )
                        UniversalRow(
                            String(localized: "analytics.whatIf.name"), icon: "pencil",
                            accessory: .textField($name, placeholder: String(localized: isIncome ? "analytics.whatIf.income" : "analytics.whatIf.purchase"))
                        )
                    }
                }
                .screenPadding()
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            if typedCurrency.isEmpty { typedCurrency = currency }
            // Tomorrow, or today when the count ends then.
            date = min(Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date(), max(lastDay, Date()))
        }
    }
}
