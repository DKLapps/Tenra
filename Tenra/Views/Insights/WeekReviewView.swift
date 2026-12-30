//
//  WeekReviewView.swift
//  Tenra
//
//  "The week in review" on Analytics: Ten asks about up to four purchases of last week, one at a
//  time (WeekReview). "One-off" marks the purchase at once and it leaves the forecasts, "It happens
//  often" keeps it and is remembered, Skip changes nothing. The last page says what changed and takes
//  any mark back.
//

import SwiftUI

struct WeekReviewView: View {
    @State private var questions: [WeekReview.Question]
    private let week: String
    private let currency: String

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.amountsHidden) private var amountsHidden

    @State private var index = 0
    /// The purchases marked here, for the last page.
    @State private var marked: [WeekReview.Question]
    /// The usual day before the first answer.
    @State private var paceBefore: Double?
    @State private var paceNow: Double?
    @State private var isSaving = false
    @State private var failure: String?

    private static let barHeight: CGFloat = 104
    private static let creatureSize: CGFloat = 132
    private static let barWidth: CGFloat = 44

    /// `questions` are kept from the moment the page opens: an answer changes the next pass's.
    /// - Parameter marked: purchases marked already (the last page's pictures).
    init(questions: [WeekReview.Question], week: String, currency: String, marked: [WeekReview.Question] = []) {
        _questions = State(initialValue: questions)
        _marked = State(initialValue: marked)
        self.week = week
        self.currency = currency
    }

    private var question: WeekReview.Question? {
        questions.indices.contains(index) ? questions[index] : nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                if let question {
                    progress
                    card(question)
                        .id(question.id)
                        .transition(.quickExit(.riseIn))
                } else {
                    done.transition(.riseIn)
                }
            }
            .screenPadding()
            .padding(.vertical, AppSpacing.md)
            .readableWidth()
        }
        .navigationTitle(String(localized: "analytics.week.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let question {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(String(localized: "analytics.week.skip")) { next(after: question, often: false) }
                        .disabled(isSaving)
                        .accessibilityIdentifier("weekReview.skip")
                }
            }
        }
        .safeAreaInset(edge: .bottom) { buttons }
        .messageBanner($failure, type: .error)
        .task { paceBefore = pace() }
    }

    // MARK: - Question

    private var progress: some View {
        HStack(spacing: AppSpacing.sm) {
            ForEach(questions.indices, id: \.self) { step in
                Capsule()
                    .fill(step <= index ? AnyShapeStyle(AppColors.accent) : AnyShapeStyle(AppColors.Background.containerStrong))
                    .frame(height: AppSpacing.xs)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: String(localized: "steps.position"), index + 1, questions.count))
    }

    private func card(_ question: WeekReview.Question) -> some View {
        let style = AttentionItem.style(ofCategory: question.categoryKey, in: coordinator.transactionStore.categories)
        return VStack(spacing: AppSpacing.lg) {
            Icon(source: style.icon, style: .circle(
                size: AppIconSize.Tile.xl, tint: .monochrome(style.tint), backgroundColor: AppColors.pale(style.tint)
            ))
            .accessibilityHidden(true)
            VStack(spacing: AppSpacing.xs) {
                Text(question.name)
                    .font(AppTypography.body)
                    .foregroundStyle(AppColors.Text.secondary)
                    .lineLimit(2)
                FormattedAmountText(
                    amount: question.amount, currency: currency,
                    fontSize: AppTypography.h1, fontWeight: .bold, color: AppColors.Text.primary
                )
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                Text(place(of: question))
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
            }
            if !question.visits.isEmpty {
                MiniBars(
                    values: question.visits.map(\.amount), highlighted: question.visits.count - 1, color: style.tint,
                    labels: question.visits.map { shortDay($0.day) }, height: Self.barHeight, barWidth: Self.barWidth
                )
            }
            Text(usual(question))
                .font(AppTypography.body)
                .foregroundStyle(AppColors.Text.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(AppSpacing.xl)
        .cardStyle()
        .accessibilityElement(children: .combine)
    }

    private var ask: some View {
        HStack(alignment: .center, spacing: AppSpacing.sm) {
            ParticleCreature(mood: .idle, style: .compact, accessories: coordinator.tenWardrobe.outfit())
                .frame(width: NoticeCardMetrics.leadingSize, height: NoticeCardMetrics.leadingSize)
                .accessibilityHidden(true)
            MessageBubble(String(localized: "analytics.week.ask"), role: .incoming)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "11 December, Groceries"; the category alone is the name when there is no description.
    private func place(of question: WeekReview.Question) -> String {
        let day = longDay(question.day)
        let category = InsightsService.categoryLabel(for: question.categoryKey)
        guard category != question.name, !category.isEmpty else { return day }
        return String(format: String(localized: "insights.pairFormat"), day, category)
    }

    private func usual(_ question: WeekReview.Question) -> String {
        let amount = money(question.usual)
        switch question.basis {
        case .merchant: return String(format: String(localized: "analytics.week.usual.merchant"), amount)
        case .category:
            return String(
                format: String(localized: "analytics.week.usual.category"),
                InsightsService.categoryLabel(for: question.categoryKey), amount
            )
        case .all: return String(format: String(localized: "analytics.week.usual.all"), amount)
        }
    }

    // MARK: - Answers

    private var buttons: some View {
        VStack(spacing: AppSpacing.sm) {
            if let question {
                // With the answers, not under the card: on a small phone the question is still seen.
                ask.padding(.bottom, AppSpacing.xs)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: AppSpacing.sm) { answers(question, isRow: true) }
                    VStack(spacing: AppSpacing.sm) { answers(question, isRow: false) }
                }
                .disabled(isSaving)
                Text(String(localized: "analytics.week.note"))
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.Text.secondary)
                    .multilineTextAlignment(.center)
            } else {
                DSButton(String(localized: "button.done"), fullWidth: true) { dismiss() }
                    .accessibilityIdentifier("weekReview.done")
            }
        }
        .screenPadding()
        .padding(.vertical, AppSpacing.md)
        .readableWidth()
        .background(AppColors.Background.page)
    }

    /// Side by side the longer answer keeps its own width, so on a narrow phone it stays on one line.
    @ViewBuilder
    private func answers(_ question: WeekReview.Question, isRow: Bool) -> some View {
        DSButton(String(localized: "analytics.week.oneOff"), appearance: .secondary, fullWidth: true) { markOneOff(question) }
            .accessibilityIdentifier("weekReview.oneOff")
        DSButton(String(localized: "analytics.week.often"), appearance: .secondary, fullWidth: !isRow) { next(after: question, often: true) }
            .fixedSize(horizontal: isRow, vertical: false)
            .accessibilityIdentifier("weekReview.often")
    }

    private func markOneOff(_ question: WeekReview.Question) {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await coordinator.transactionStore.setOneOff(true, transactionId: question.id)
                marked.append(question)
                next(after: question, often: false)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func next(after question: WeekReview.Question, often: Bool) {
        WeekReviewAnswers.shared.answer(question, week: week, often: often)
        HapticManager.selection()
        if index == questions.count - 1 { paceNow = pace() }
        withAnimation(AppAnimation.smooth) { index += 1 }
    }

    private func takeBack(_ question: WeekReview.Question) {
        Task {
            do {
                try await coordinator.transactionStore.setOneOff(false, transactionId: question.id)
                withAnimation(AppAnimation.smooth) {
                    marked.removeAll { $0.id == question.id }
                    paceNow = pace()
                }
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    /// The usual day every forecast is made of (`InsightsService.everydayPace`).
    private func pace() -> Double? {
        let store = coordinator.transactionStore
        return InsightsService.everydayPace(
            transactions: CountedMoney(accounts: store.accounts).transactions(store.transactions),
            baseCurrency: currency, rates: RateSnapshot()
        )
    }

    // MARK: - Done

    private var done: some View {
        VStack(spacing: AppSpacing.xl) {
            VStack(spacing: AppSpacing.md) {
                ParticleCreature(mood: .proud, accessories: coordinator.tenWardrobe.outfit())
                    .frame(width: Self.creatureSize, height: Self.creatureSize)
                    .accessibilityHidden(true)
                Text(String(localized: "analytics.week.done.title"))
                    .font(AppTypography.h2)
                    .foregroundStyle(AppColors.Text.primary)
                Text(outcome)
                    .font(AppTypography.body)
                    .foregroundStyle(AppColors.Text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            if !marked.isEmpty {
                FormSection(header: String(localized: "analytics.week.done.list")) {
                    ForEach(marked) { question in
                        HStack(spacing: AppSpacing.md) {
                            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                                Text(question.name)
                                    .font(AppTypography.body)
                                    .foregroundStyle(AppColors.Text.primary)
                                Text(String(
                                    format: String(localized: "insights.pairFormat"), longDay(question.day), money(question.amount)
                                ))
                                .font(AppTypography.bodySmall)
                                .foregroundStyle(AppColors.Text.secondary)
                            }
                            .accessibilityElement(children: .combine)
                            Spacer(minLength: 0)
                            DSButton(String(localized: "analytics.week.done.takeBack"), appearance: .secondary, size: .medium) {
                                takeBack(question)
                            }
                            .accessibilityLabel(String(
                                format: String(localized: "insights.pairFormat"),
                                String(localized: "analytics.week.done.takeBack"), question.name
                            ))
                        }
                        .padding(.vertical, AppSpacing.md)
                    }
                }
            }
        }
        .padding(.top, AppSpacing.xl)
    }

    private var outcome: String {
        guard !marked.isEmpty else { return String(localized: "analytics.week.done.same") }
        guard let paceBefore, let paceNow, paceBefore - paceNow >= 1 else {
            return String(localized: "analytics.week.done.left")
        }
        return String(format: String(localized: "analytics.week.done.pace"), money(paceNow), money(paceBefore))
    }

    // MARK: - Words

    private func money(_ amount: Double) -> String {
        AnalyticsMoney.text(amount, currency: currency, hidden: amountsHidden)
    }

    private func longDay(_ day: String) -> String {
        FastDateParser.date(from: day).map { DateFormatters.day($0, includeYear: false) } ?? day
    }

    private func shortDay(_ day: String) -> String {
        FastDateParser.date(from: day).map { DateFormatters.day($0, includeYear: false, abbreviated: true) } ?? day
    }
}

#Preview {
    NavigationStack {
        WeekReviewView(
            questions: [
                .init(
                    transactionId: "1", name: "Magnum", categoryKey: "Groceries", merchant: "magnum", day: "2026-12-11",
                    amount: 28_600, basis: .merchant, usual: 7_300,
                    visits: [("2026-11-24", 6_900), ("2026-11-28", 7_400), ("2026-12-02", 8_100), ("2026-12-07", 6_800), ("2026-12-11", 28_600)]
                        .map { .init(day: $0.0, amount: $0.1) }
                ),
            ],
            week: "2026-12-07", currency: "KZT"
        )
    }
    .environment(AppCoordinator())
}
