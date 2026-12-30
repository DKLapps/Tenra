//
//  ScreenMockupTests.swift
//  TenraTests
//
//  Renders screens to PNG for the owner to look at before a layout ships (CLAUDE.md, "To check
//  a layout you changed"). A UIWindow with a UIHostingController, drawn by `drawHierarchy`, so
//  glass, navigation bars and scroll views come out as on the phone (ImageRenderer leaves
//  UIKit-backed views out). Runs only where MOCKUP_DIR is set: Actions → Mockups
//  (`.github/workflows/mockups.yml`) sets it per language and uploads the folder. A screen's
//  mockup stays here while its layout is in review; drop it once approved.
//

import Testing
import SwiftUI
import UIKit
@testable import Tenra

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MOCKUP_DIR"] != nil), .serialized)
struct ScreenMockupTests {

    private var directory: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["MOCKUP_DIR"] ?? NSTemporaryDirectory())
    }

    // In review: the assets section (docs/archive/plans/plan-assets.md, phases 1 to 3): the Finances card, the
    // list with its hero, an asset's screen and its form, a car losing value by its rule and a
    // garage whose valuation is out of date; a merchant merged from two points of a brand, with a
    // payment linked by hand, and the sheet that combines points (docs/plan-charts-by-day.md,
    // after the device check); the year in review's pages, Ten's message about it and its
    // picture to share (docs/archive/plans/plan-release-1.9.md §3); Ten's trial offer on Home
    // (docs/plan-sales.md §5 D5); Home, Settings and an account's screen on glass and on the grey
    // fill (`surfaces`); Home and the add form for someone without a record (`firstEntry`);
    // Settings and its sections (`settingsSections`);
    // Analytics (docs/archive/plans/2026-12-30-analytics-screen.md). A new screen in review gets a `@Test` here
    // that calls `render(_:height:_:)`.

    // MARK: - Assets

    private static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
    }

    /// A flat that grew, a car that loses 15% a year, a garage without a purchase price valued
    /// in March (out of date), a sold country house: every look of a card.
    private func demoAssets() async -> AssetStore {
        let store = AssetStore(repository: nil)
        await store.add(Asset(
            id: "flat", name: "Flat on Abay", kind: .apartment, currency: "KZT",
            purchaseDate: Self.day(2018, 6, 12), purchasePrice: 24_000_000,
            valuations: [
                AssetValuation(date: Self.day(2021, 5, 1), value: 41_000_000),
                AssetValuation(date: Self.day(2023, 9, 1), value: 58_000_000),
                AssetValuation(date: Self.day(2026, 10, 16), value: 70_000_000, note: "Listings on krisha.kz"),
            ]
        ))
        await store.add(Asset(
            id: "car", name: "Toyota Camry", kind: .vehicle, currency: "KZT",
            purchaseDate: Self.day(2024, 3, 1), purchasePrice: 15_000_000,
            valuations: [AssetValuation(date: Self.day(2026, 9, 2), value: 12_600_000)],
            depreciationPerYear: 0.15
        ))
        await store.add(Asset(
            id: "garage", name: "Garage", kind: .commercial, currency: "KZT",
            valuations: [AssetValuation(date: Self.day(2026, 3, 3), value: 3_500_000)]
        ))
        await store.add(Asset(
            id: "dacha", name: "Country house", kind: .house, currency: "KZT",
            purchaseDate: Self.day(2015, 4, 20), purchasePrice: 6_000_000
        ))
        await store.sell(assetId: "dacha", price: 14_000_000, date: Self.day(2026, 7, 10))
        return store
    }

    @Test func assetsList() async throws {
        let store = await demoAssets()
        let coordinator = AppCoordinator()
        try await render("assets-list", height: 1400) {
            NavigationStack {
                AssetsListView(assetStore: store)
            }
            .environment(coordinator)
            .environment(PremiumManager.shared)
        }
    }

    @Test func assetDetail() async throws {
        let store = await demoAssets()
        let coordinator = AppCoordinator()
        try await render("asset-detail", height: 1500) {
            NavigationStack {
                AssetDetailView(assetStore: store, assetId: "flat")
            }
            .environment(coordinator)
            .environment(coordinator.transactionStore)
            .environment(TimeFilterManager())
            .environment(PremiumManager.shared)
        }
    }

    @Test func assetDetailCar() async throws {
        let store = await demoAssets()
        let coordinator = AppCoordinator()
        try await render("asset-detail-car", height: 1300) {
            NavigationStack {
                AssetDetailView(assetStore: store, assetId: "car")
            }
            .environment(coordinator)
            .environment(coordinator.transactionStore)
            .environment(TimeFilterManager())
            .environment(PremiumManager.shared)
        }
    }

    @Test func assetDetailOutOfDate() async throws {
        let store = await demoAssets()
        let coordinator = AppCoordinator()
        try await render("asset-detail-garage", height: 1100) {
            NavigationStack {
                AssetDetailView(assetStore: store, assetId: "garage")
            }
            .environment(coordinator)
            .environment(coordinator.transactionStore)
            .environment(TimeFilterManager())
            .environment(PremiumManager.shared)
        }
    }

    @Test func assetsCard() async throws {
        let store = await demoAssets()
        try await render("assets-card", height: 300) {
            AssetsCardView(assetStore: store, baseCurrency: "KZT", ratesVersion: 0)
                .screenPadding()
                .frame(maxHeight: .infinity)
                .background(AppColors.Background.page)
        }
    }

    @Test func assetEdit() async throws {
        let store = await demoAssets()
        let flat = try #require(store.asset(id: "flat"))
        try await render("asset-edit") {
            AssetEditView(asset: flat, loanAccounts: [], baseCurrency: "KZT", onSave: { _ in })
        }
    }

    @Test func assetEditCar() async throws {
        let store = await demoAssets()
        let car = try #require(store.asset(id: "car"))
        try await render("asset-edit-car", height: 1100) {
            AssetEditView(asset: car, loanAccounts: [], baseCurrency: "KZT", onSave: { _ in })
        }
    }

    // MARK: - Merchants (the device check of 1.8 build 62)

    /// Two points of one brand over two years, another shop, and a payment entered by hand
    /// linked to the brand; the points merged (MerchantGroupStore).
    private func demoMerchants() async throws -> TransactionStore {
        let repo = UserDefaultsRepository(userDefaults: UserDefaults(suiteName: "mockups.merchants.\(UUID().uuidString)")!)
        let balance = BalanceCoordinator(repository: repo)
        let store = TransactionStore(repository: repo, balanceCoordinator: balance, recurringStore: RecurringStore(repository: repo))
        store.accounts = [Account(id: "card", name: "Card", currency: "KZT", initialBalance: 2_000_000, balance: 2_000_000)]
        store.rebuildAccountById()
        await balance.registerAccounts(store.accounts)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        for month in 0..<20 {
            guard let day = calendar.date(byAdding: .day, value: -month * 30 - 3, to: today) else { continue }
            let date = DateFormatters.dateFormatter.string(from: day)
            let rows = [
                ("ZARA MEGA ALMATY", Double(18_000 + month * 700)),
                ("ZARA DOSTYK PLAZA", Double(9_000 + (month % 4) * 2_500)),
                ("GREENMART 12", 6_400.0)
            ]
            for (index, row) in rows.enumerated() {
                _ = try await store.add(Transaction(
                    id: "m\(month)-\(index)", date: date, description: row.0, amount: row.1,
                    currency: "KZT", type: .expense, category: "", accountId: "card"
                ))
            }
        }
        _ = try await store.add(Transaction(
            id: "manual-coat", date: DateFormatters.dateFormatter.string(from: today), description: "Coat",
            amount: 54_000, currency: "KZT", type: .expense, category: "", accountId: "card"
        ))
        let groups = MerchantGroupStore.shared
        groups.reset()
        groups.merge(["ZARA DOSTYK PLAZA"], into: "ZARA MEGA ALMATY")
        groups.link(transactionIds: ["manual-coat"], toMerchant: "ZARA MEGA ALMATY")
        return store
    }

    @Test func merchantBrand() async throws {
        let store = try await demoMerchants()
        let coordinator = AppCoordinator()
        try await render("merchant-brand", height: 1700) {
            NavigationStack {
                MerchantDetailView(
                    merchant: "ZARA MEGA ALMATY",
                    transactionsViewModel: coordinator.transactionsViewModel,
                    categoriesViewModel: coordinator.categoriesViewModel,
                    accountsViewModel: coordinator.accountsViewModel
                )
            }
            .environment(coordinator)
            .environment(store)
            .environment(TimeFilterManager())
        }
        _ = store
    }

    /// Settings → Wallet → Merchants: the brand's points folded into one row, with the search.
    @Test func merchantList() async throws {
        let store = try await demoMerchants()
        let coordinator = AppCoordinator()
        let clothes = CustomCategory(id: "mockup-clothes", name: "Clothes", iconSource: .sfSymbol("tshirt"), colorHex: "#8E7CF0", type: .expense)
        let groceries = CustomCategory(id: "mockup-groceries", name: "Groceries", iconSource: .sfSymbol("cart"), colorHex: "#34C759", type: .expense)
        coordinator.categoriesViewModel.addCategory(clothes)
        coordinator.categoriesViewModel.addCategory(groceries)
        let memory = MerchantCategoryMemory.shared
        memory.reset()
        memory.remember(categoryId: clothes.id, forMerchant: "ZARA MEGA ALMATY")
        memory.remember(categoryId: clothes.id, forMerchant: "ZARA DOSTYK PLAZA")
        memory.remember(categoryId: groceries.id, forMerchant: "GREENMART 12")
        defer { memory.reset() }
        let brandId = try #require(MerchantGroupStore.shared.groups.first?.id)
        try await render("merchant-list") {
            NavigationStack {
                MerchantCategoriesView(
                    transactionsViewModel: coordinator.transactionsViewModel,
                    categoriesViewModel: coordinator.categoriesViewModel,
                    accountsViewModel: coordinator.accountsViewModel
                )
            }
            .environment(coordinator)
            .environment(store)
        }
        try await render("merchant-brand-points") {
            NavigationStack {
                MerchantBrandView(
                    groupId: brandId,
                    transactionsViewModel: coordinator.transactionsViewModel,
                    categoriesViewModel: coordinator.categoriesViewModel,
                    accountsViewModel: coordinator.accountsViewModel
                )
            }
            .environment(coordinator)
            .environment(store)
        }
    }

    @Test func merchantMerge() async throws {
        let store = try await demoMerchants()
        MerchantGroupStore.shared.reset()
        try await render("merchant-merge") {
            MerchantMergeView(merchant: "ZARA MEGA ALMATY")
                .environment(store)
        }
        _ = store
    }

    /// The transaction form's merchant (the device check of build 64): the merchant linked,
    /// on top, "No merchant", then the history's merchants.
    @Test func merchantPicker() async throws {
        let store = try await demoMerchants()
        try await render("merchant-picker") {
            NavigationStack {
                MerchantPickerView(current: "ZARA MEGA ALMATY", canClear: true) { _ in }
            }
            .environment(store)
        }
        _ = store
    }

    // MARK: - Feedback ("Write to Ten", docs/domains/assistant.md §6)

    /// Takes the message and says yes: the mockups never reach the server.
    private nonisolated struct AcceptingFeedback: AgentFeedbackTransport {
        func feedback(_ message: AgentFeedbackMessage) async throws {}
    }

    /// Ten's message on Home, as "Ten writes" shows it.
    @Test func feedbackNotice() async throws {
        let notice = try #require(AssistantNotices.feedbackAsk(round: 1, now: Date()))
        try await render("feedback-notice", height: 300) {
            AssistantNoticeCard(notice: notice, onAsk: {}, onHide: {})
                .screenPadding()
                .frame(maxHeight: .infinity)
                .background(AppColors.Background.page)
        }
    }

    /// Ten's chat in the feedback talk, at the step the test leaves it on.
    private func feedbackChat(_ steps: (AssistantViewModel) async -> Void) async -> AssistantViewModel {
        let model = AssistantViewModel(
            conversation: AgentConversation(transport: ScriptedTransport([]), toolkit: FakeToolkit()),
            context: { "" }
        )
        AssistantViewModel.feedbackPause = .zero
        model.startFeedback(source: .notice, transport: AcceptingFeedback())
        await steps(model)
        return model
    }

    /// Where the cloud does not answer: a second message the phone could not read as a record.
    @Test func chatOutOfRegion() async throws {
        let defaults = try #require(UserDefaults(suiteName: "ScreenMockupTests.region"))
        defaults.removePersistentDomain(forName: "ScreenMockupTests.region")
        var access = AssistantViewModel.Access.unlimited
        access.region = AssistantRegion(defaults: defaults)
        access.region.markOutOfRegion(now: access.now())
        let model = AssistantViewModel(
            conversation: AgentConversation(transport: ScriptedTransport([]), toolkit: FakeToolkit()),
            context: { "" },
            access: access
        )
        await model.send("Сколько я потратил на кафе в декабре?")
        try await renderChat("chat-out-of-region", model)
    }

    private func renderChat(_ name: String, _ model: AssistantViewModel) async throws {
        let coordinator = AppCoordinator()
        try await render(name) {
            NavigationStack {
                AssistantChatView(model: model, wardrobe: coordinator.tenWardrobe)
            }
            .environment(coordinator)
            .environment(PremiumManager.shared)
            .environment(TimeFilterManager())
        }
    }

    // MARK: - Ten's moments (TenMoments, docs/plan-ten-gamification.md §6)

    /// A goal reached: Ten over the app, the screen behind dimmed and blurred.
    @Test func tenMomentGoal() async throws {
        let moment = TenMoment.make(.goalReached(name: "Велосипед"), key: "mockup")
        try await render("ten-moment-goal") {
            ZStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: AppSpacing.md) {
                        SectionHeader("Цели")
                        FormSection {
                            UniversalRow("Велосипед", icon: "bicycle", accessory: .navigation { EmptyView() })
                            UniversalRow("Отпуск", icon: "airplane", accessory: .navigation { EmptyView() })
                            UniversalRow("Подушка безопасности", icon: "umbrella", accessory: .navigation { EmptyView() })
                        }
                    }
                    .screenPadding()
                    .padding(.vertical, AppSpacing.lg)
                }
                .background(AppColors.Background.page)
                MomentOverlay(
                    title: moment.title,
                    message: moment.message,
                    celebrates: moment.celebrates,
                    dismissTitle: String(localized: "moment.dismiss")
                ) {
                    TenMomentHero(moment: moment, accessories: [], chats: true)
                }
            }
        }
    }

    /// Something opened in the wardrobe: Ten wears it, "Wear it" keeps it on.
    @Test func tenMomentWardrobe() async throws {
        let moment = TenMoment.make(.wardrobe([.scarf, .bowTie, .cape, .piggyBank]), key: "mockup")
        try await render("ten-moment-wardrobe") {
            ZStack {
                AppColors.Background.page
                MomentOverlay(
                    title: moment.title,
                    message: moment.message,
                    celebrates: moment.celebrates,
                    primary: MomentAction(String(localized: "moment.wardrobe.wear")) {},
                    dismissTitle: String(localized: "moment.wardrobe.later")
                ) {
                    TenMomentHero(moment: moment, accessories: [.beanie] + moment.opened, chats: true)
                }
            }
        }
    }

    /// The Aquarium opened: Ten in it, "Try it on" keeps it.
    @Test func tenMomentLook() async throws {
        let moment = TenMoment.make(.look(.aquarium), key: "mockup")
        try await render("ten-moment-look") {
            ZStack {
                AppColors.Background.page
                MomentOverlay(
                    title: moment.title,
                    message: moment.message,
                    celebrates: moment.celebrates,
                    primary: MomentAction(String(localized: "moment.look.wear")) {},
                    dismissTitle: String(localized: "moment.wardrobe.later")
                ) {
                    TenMomentHero(moment: moment, accessories: [.piggyBank], chats: true)
                }
            }
        }
    }

    // MARK: - Ten's wardrobe (TenWardrobeStore, docs/plan-ten-gamification.md §7)

    /// A row of things for each place, Ten in all of it at once.
    @Test func tenWardrobe() async throws {
        let store = TenWardrobeStore(defaults: UserDefaults(suiteName: "mockups.\(UUID().uuidString)")!)
        store.seedRecords { 12 }
        store.refreshUnlocks(.init(hasGoal: true, hasBudget: true))
        store.choose(.beanie, for: .head)
        store.choose(.glasses, for: .face)
        store.choose(.bowTie, for: .neck)
        store.choose(.piggyBank, for: .beside)
        // The scarf in winter and the piggy bank are new; the bow tie, worn, is not.
        store.markSeen(in: .head)
        let cards: [(name: String, shelf: WardrobePicker.Shelf, tryingOn: WardrobePicker.Option?)] = [
            ("head", .place(.head), nil), ("neck", .place(.neck), nil), ("beside", .place(.beside), nil),
            ("locked-cape", .place(.back), .thing(.cape)), ("locked-stars", .place(.face), .thing(.starGlasses)),
            ("look", .looks, nil), ("look-slime", .looks, .look(.slime)), ("look-spark", .looks, .look(.spark)),
            ("look-aquarium", .looks, .look(.aquarium)),
        ]
        for card in cards {
            try await render("ten-wardrobe-\(card.name)") {
                NavigationStack {
                    WardrobePicker(wardrobe: store, shelf: card.shelf, tryingOn: card.tryingOn)
                        .background(AppColors.Background.baseAlt)
                        .navigationTitle(String(localized: "assistant.wardrobe.title"))
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
    }

    // MARK: - "Не то" under an answer (AgentReplyReport, docs/domains/assistant.md §7)

    /// An answer of Ten's with "Не то" under it.
    @Test func replyReportButton() async throws {
        let model = AssistantViewModel(
            conversation: AgentConversation(
                transport: ScriptedTransport([[AgentScript.done([AgentScript.render("toolu_1", source: "r1")])]]),
                toolkit: FakeToolkit()
            ),
            context: { "" }
        )
        await model.send("Сколько у меня денег?")
        let coordinator = AppCoordinator()
        try await render("reply-report-button") {
            NavigationStack {
                AssistantChatView(model: model, wardrobe: coordinator.tenWardrobe, reportTransport: AcceptingFeedback())
            }
            .environment(coordinator)
            .environment(PremiumManager.shared)
        }
    }

    /// The sheet: what was wrong, a few words, and what the developer gets.
    @Test func replyReportSheet() async throws {
        let reply = AgentReply(
            blocks: [
                .text("Траты на **кафе выросли** на треть по сравнению с сентябрём."),
                .metric(label: "Кафе, октябрь", source: "r1", path: "total", trendPath: nil),
                .text("Можно поставить лимит на ноябрь."),
            ],
            mood: .concerned,
            suggestions: []
        )
        let exchange = AgentReplyReport.exchange(question: "Почему я так много трачу на кафе?", reply: reply)
        try await render("reply-report-sheet") {
            AssistantReplyReportSheet(exchange: exchange, transport: AcceptingFeedback()) {}
        }
    }

    /// "Write" opens Ten's chat: Ten asks, the two answers sit over the field.
    @Test func feedbackChatAsks() async throws {
        let model = await feedbackChat { _ in }
        try await renderChat("feedback-chat-1-asks", model)
    }

    /// "I like it": Ten asks what else to add.
    @Test func feedbackChatLikes() async throws {
        let model = await feedbackChat { model in
            await model.send(AssistantViewModel.feedbackLike)
        }
        try await renderChat("feedback-chat-2-likes", model)
    }

    /// "Not really", the person's words, and Ten's thanks once they are sent.
    @Test func feedbackChatSent() async throws {
        let model = await feedbackChat { model in
            await model.send(AssistantViewModel.feedbackDislike)
            await model.send("The loan screen is confusing: I cannot find where to add a payment.")
        }
        try await renderChat("feedback-chat-3-sent", model)
    }

    // MARK: - Year in review (docs/archive/plans/plan-release-1.9.md §3)

    /// An invented year: income, twelve months with the busiest in July, five categories, three
    /// merchants, subscriptions, a habit and a holiday as the biggest one-off expense.
    private static let demoReview = YearReview(
        year: 2026,
        currency: "KZT",
        expenses: 4_870_000,
        income: 6_200_000,
        monthlyExpenses: [380_000, 350_000, 420_000, 395_000, 410_000, 520_000,
                          610_000, 390_000, 360_000, 400_000, 335_000, 300_000],
        lastCompleteMonth: 11,
        topCategories: [
            .init(key: "Groceries", label: "Groceries", amount: 1_460_000, share: 0.30),
            .init(key: "Rent", label: "Rent", amount: 1_200_000, share: 0.246),
            .init(key: "Restaurants", label: "Restaurants", amount: 610_000, share: 0.125),
            .init(key: "Transport", label: "Transport", amount: 420_000, share: 0.086),
            .init(key: "Shopping", label: "Shopping", amount: 390_000, share: 0.08),
        ],
        topMerchants: [
            .init(key: "magnum", name: "Magnum", description: "MAGNUM CASH&CARRY", amount: 980_000, visits: 112, usualCategory: "Groceries"),
            .init(key: "small", name: "Small", description: "SMALL 24", amount: 310_000, visits: 64, usualCategory: "Groceries"),
            .init(key: "coffee boom", name: "Coffee Boom", description: "COFFEE BOOM", amount: 145_000, visits: 58, usualCategory: "Restaurants"),
        ],
        subscriptionsTotal: 142_000,
        subscriptions: [
            .init(seriesId: "music", amount: 54_000),
            .init(seriesId: "video", amount: 48_000),
            .init(seriesId: "cloud", amount: 24_000),
            .init(seriesId: "news", amount: 16_000),
        ],
        habit: .init(records: 1_284, days: 301, longestStreak: 47),
        recordsByDay: demoRecordsByDay,
        biggestExpense: .init(amount: 640_000, title: "Air Astana", categoryKey: "Transport", date: "2026-07-14"),
        usedStaleFallback: false
    )

    /// Records on most days of 2026, more on weekends, a quiet week in August.
    private static let demoRecordsByDay: [String: Int] = {
        var days: [String: Int] = [:]
        let calendar = FastDateParser.calendar
        guard var day = FastDateParser.date(from: "2026-01-01") else { return days }
        for index in 0..<334 {
            if index % 9 != 4, !(212...218).contains(index) {
                days[FastDateParser.string(from: day)] = 1 + (index * 7) % 5
            }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        }
        return days
    }()

    private static let demoSeries = [
        RecurringSeries(id: "music", amount: 4_500, currency: "KZT", category: "Shopping", description: "Music",
                        frequency: .monthly, startDate: "2026-01-05", kind: .subscription, iconSource: .sfSymbol("music.note")),
        RecurringSeries(id: "video", amount: 4_000, currency: "KZT", category: "Restaurants", description: "Video",
                        frequency: .monthly, startDate: "2026-01-10", kind: .subscription, iconSource: .sfSymbol("play.tv.fill")),
        RecurringSeries(id: "cloud", amount: 2_000, currency: "KZT", category: "Transport", description: "Cloud",
                        frequency: .monthly, startDate: "2026-01-12", kind: .subscription, iconSource: .sfSymbol("icloud.fill")),
        RecurringSeries(id: "news", amount: 1_400, currency: "KZT", category: "Rent", description: "News",
                        frequency: .monthly, startDate: "2026-02-01", kind: .subscription, iconSource: .sfSymbol("newspaper.fill")),
    ]

    private static let demoCategories = [
        CustomCategory(name: "Groceries", iconSource: .sfSymbol("cart.fill"), colorHex: "#34C759", type: .expense),
        CustomCategory(name: "Rent", iconSource: .sfSymbol("house.fill"), colorHex: "#5856D6", type: .expense),
        CustomCategory(name: "Restaurants", iconSource: .sfSymbol("fork.knife"), colorHex: "#FF9500", type: .expense),
        CustomCategory(name: "Transport", iconSource: .sfSymbol("car.fill"), colorHex: "#007AFF", type: .expense),
        CustomCategory(name: "Shopping", iconSource: .sfSymbol("bag.fill"), colorHex: "#FF2D55", type: .expense),
    ]

    /// Every page of the review, one picture each.
    @Test func yearReviewPages() async throws {
        let pages = YearReviewPage.pages(for: Self.demoReview)
        for (index, page) in pages.enumerated() {
            try await render("year-review-\(index + 1)-\(page.rawValue)") {
                YearReviewView(review: Self.demoReview, categories: Self.demoCategories, series: Self.demoSeries, onPlan: {}, initialPage: index)
            }
        }
    }

    /// Ten's message on Home in the first days of January: the plan for January.
    @Test func januaryPlanNotice() async throws {
        let notice = AssistantNotices.januaryPlan(year: 2027, now: Date())
        try await render("january-plan-notice", height: 300) {
            AssistantNoticeCard(notice: notice, onAsk: {}, onHide: {})
                .screenPadding()
                .frame(maxHeight: .infinity)
                .background(AppColors.Background.page)
        }
    }

    /// Ten's message on Home (Analytics' card is the same NoticeCard with its own words).
    @Test func yearReviewNotice() async throws {
        let notice = AssistantNotices.yearReview(year: 2026, now: Date())
        try await render("year-review-notice", height: 300) {
            AssistantNoticeCard(notice: notice, onAsk: {}, onHide: {})
                .screenPadding()
                .frame(maxHeight: .infinity)
                .background(AppColors.Background.page)
        }
    }

    /// Ten's trial offer on Home, once the app is in use (TrialOfferCard).
    @Test func trialOfferCard() async throws {
        try await render("trial-offer-card", height: 300) {
            TrialOfferCard(onTry: {}, onHide: {})
                .screenPadding()
                .frame(maxHeight: .infinity)
                .background(AppColors.Background.page)
        }
    }

    /// Recurring income saved as expenses by an earlier version: Home's card and its list
    /// (IncomeRepairCard, IncomeRepairView).
    @Test func incomeRepair() async throws {
        try await render("income-repair-card", height: 300) {
            IncomeRepairCard(onShow: {}, onHide: {})
                .screenPadding()
                .frame(maxHeight: .infinity)
                .background(AppColors.Background.page)
        }
        let graph = await TransactionFlowTestGraph.make()
        graph.store.addCategory(CustomCategory(name: "Зарплата", iconSource: .sfSymbol("banknote"), colorHex: "#22c55e", type: .income))
        let formatter = DateFormatters.dateFormatter
        func day(_ months: Int) -> String {
            formatter.string(from: Calendar.current.date(byAdding: .month, value: months, to: Date().addingTimeInterval(-5 * 86_400))!)
        }
        try await graph.store.createSeries(RecurringSeries(
            id: "pay", isActive: false, amount: 650_000, currency: "KZT", category: "Зарплата", description: "Зарплата",
            accountId: "a1", frequency: .monthly, startDate: day(-2)
        ))
        for (index, months) in [-2, -1, 0, 1].enumerated() {
            _ = try await graph.store.add(Transaction(
                id: "pay-\(index)", date: day(months), description: "Зарплата", amount: 650_000, currency: "KZT",
                type: .expense, category: "Зарплата", accountId: "a1", recurringSeriesId: "pay"
            ))
        }
        try await render("income-repair-list") {
            IncomeRepairView()
                .environment(graph.store)
        }
    }

    /// The payment for Tenra Pro did not go through, on Home (BillingIssueCard).
    @Test func billingIssueCard() async throws {
        try await render("billing-issue-card", height: 300) {
            BillingIssueCard(proUntil: Self.day(2026, 12, 30), onCheck: {}, onHide: {})
                .screenPadding()
                .frame(maxHeight: .infinity)
                .background(AppColors.Background.page)
        }
    }

    /// The picture to share, without amounts (the default) and with them.
    @Test func yearReviewShareCard() async throws {
        for showsAmounts in [false, true] {
            try await render("year-review-share-\(showsAmounts ? "amounts" : "plain")", height: 700) {
                YearReviewShareCard(review: Self.demoReview, showsAmounts: showsAmounts, categories: Self.demoCategories)
                    .environment(\.colorScheme, .dark)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppColors.Background.page)
            }
        }
    }

    // MARK: - Ten as a full agent (docs/plans/2026-12-10-ten-full-agent.md §3)

    /// Ten at work: Ten in his glass circle in the middle of the bar, the step he is on in the
    /// capsule under him, the steps coming in under the question.
    @Test func tenAgentWorking() async throws {
        try await render("ten-agent-working") {
            TenAgentChatMockup(label: "Сравнивает продавцов", mood: .searching) {
                MessageBubble("Наведи порядок в категориях, сделай удобнее")
                ActionLog([
                    .init(id: "audit", "Посмотрел категории за год", detail: "23 категории, 2 140 записей", systemImage: "square.grid.2x2"),
                    .init(id: "merchants", "Сравниваю продавцов по категориям", systemImage: "storefront", status: .running),
                ])
            }
        }
    }

    /// The reply in a grey bubble, the steps folded over it, the change set with checkboxes.
    @Test func tenAgentProposal() async throws {
        try await render("ten-agent-proposal", height: 1300) {
            TenAgentChatMockup(label: "Тэн", mood: .happy) {
                MessageBubble("Наведи порядок в категориях, сделай удобнее")
                ActionLog(TenAgentMockData.doneSteps)
                MessageBubble(
                    markdown: "Из 23 категорий расходов живут 14. Предлагаю **4 изменения**: категорий станет 18, а похожие траты окажутся рядом.",
                    role: .incoming
                )
                TenAgentChangeSetCard(applied: false)
            }
        }
    }

    /// After "Apply": one line with Undo, the conversation goes on.
    @Test func tenAgentApplied() async throws {
        try await render("ten-agent-applied", height: 1000) {
            TenAgentChatMockup(label: "Тэн", mood: .proud) {
                MessageBubble("Наведи порядок в категориях, сделай удобнее")
                TenAgentChangeSetCard(applied: true)
                MessageBubble(
                    markdown: "Готово, теперь у вас 18 категорий расходов.\n\nПоставить бюджеты на новые категории по тратам последних трёх месяцев?",
                    role: .incoming
                )
            }
        }
    }

    /// "Find every MAGNUM and attach them to Magnum": the first three and how many more.
    @Test func tenAgentMerchant() async throws {
        try await render("ten-agent-merchant", height: 1100) {
            TenAgentChatMockup(label: "Тэн", mood: .happy) {
                MessageBubble("Найди все операции MAGNUM и привяжи их к Magnum")
                ActionLog([
                    .init(id: "search", "Нашёл операции", detail: "14 записей с MAGNUM в названии", systemImage: "magnifyingglass"),
                    .init(id: "brand", "Проверил продавца Magnum", detail: "3 точки, 112 записей", systemImage: "storefront"),
                ])
                MessageBubble(
                    markdown: "Нашёл **14 операций**, которые ещё не привязаны к Magnum. Привяжу их, и они попадут в его историю и сумму.",
                    role: .incoming
                )
                FormSection(header: "Привязать к Magnum · 14") {
                    UniversalRow("MAGNUM CASH&CARRY", icon: "cart", hint: "8 декабря · Kaspi Gold", accessory: .amount(8_450, currency: "KZT", prefix: "−"))
                    UniversalRow("MAGNUM SUPER 24", icon: "cart", hint: "5 декабря · Kaspi Gold", accessory: .amount(3_120, currency: "KZT", prefix: "−"))
                    UniversalRow("MAGNUM CASH&CARRY", icon: "cart", hint: "1 декабря · Halyk", accessory: .amount(12_900, currency: "KZT", prefix: "−"))
                    UniversalRow("Ещё 11", icon: "ellipsis", accessory: .navigation { EmptyView() })
                }
                HStack(spacing: AppSpacing.sm) {
                    DSButton("Привязать 14", systemImage: "link", size: .medium) {}
                    DSButton("Изменить", appearance: .secondary, size: .medium) {}
                }
            }
        }
    }

    // MARK: - Analytics (docs/archive/plans/2026-12-30-analytics-screen.md)

    /// A coordinator with a life to analyse, up to today: a salary of 650 000 ₸ on the 10th, rent on
    /// the 1st, two subscriptions, food, transport and cafés that grew this month; or a first week.
    private func analyticsCoordinator(days: Int, longNames: Bool = false, salary: Int = 650_000) async throws -> AppCoordinator {
        let repo = UserDefaultsRepository(userDefaults: UserDefaults(suiteName: "mockups.analytics.\(UUID().uuidString)")!)
        let coordinator = AppCoordinator(repository: repo)
        await coordinator.initialize()
        await coordinator.settingsViewModel.updateBaseCurrency("KZT")
        await coordinator.accountsViewModel.addAccount(
            name: "Kaspi Gold", initialBalance: 684_000, currency: "KZT", iconSource: .sfSymbol("creditcard")
        )
        let store = coordinator.transactionStore
        let account = try #require(store.accounts.first?.id)
        let food = longNames ? "Продукты и хозяйственные товары для всей семьи" : "Продукты"
        for (index, category) in [
            (food, "cart", "#34C759", TransactionType.expense), ("Кафе", "cup.and.saucer", "#FF9500", .expense),
            ("Транспорт", "car", "#0A84FF", .expense), ("Жильё", "house", "#8E7CF0", .expense),
            ("Подписки", "play.rectangle", "#FF2D55", .expense), ("Зарплата", "banknote", "#22c55e", .income),
        ].enumerated() {
            store.addCategory(CustomCategory(
                id: "analytics-\(index)", name: category.0, iconSource: .sfSymbol(category.1), colorHex: category.2, type: category.3
            ))
        }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let month = try #require(calendar.dateInterval(of: .month, for: today)).start
        if days > 31 {
            for (id, name, category, amount, first) in [
                ("salary", "Зарплата", "Зарплата", salary, 10), ("rent", "Аренда", "Жильё", 180_000, 1),
                ("music", "Яндекс Плюс", "Подписки", 2_990, 12),
            ] {
                let start = calendar.date(byAdding: .day, value: first - 1, to: calendar.date(byAdding: .month, value: -4, to: month)!)!
                try await store.createSeries(RecurringSeries(
                    id: id, amount: Decimal(amount), currency: "KZT", category: category, description: name,
                    accountId: account, frequency: .monthly, startDate: DateFormatters.dateFormatter.string(from: start)
                ))
            }
        }
        for offset in stride(from: days - 1, through: 0, by: -1) {
            let day = calendar.date(byAdding: .day, value: -offset, to: today)!
            let text = DateFormatters.dateFormatter.string(from: day)
            var rows: [(String, String, Double)] = [(food, ["Magnum", "Small", "Galmart"][offset % 3], Double(3_200 + offset * 1_370 % 5_100))]
            if offset % 2 == 0 { rows.append(("Кафе", ["Coffee Boom", "Traveler's"][offset / 2 % 2], day >= month ? 5_200 : 2_400)) }
            if offset % 3 == 0 { rows.append(("Транспорт", "Yandex Go", Double(1_300 + offset * 710 % 1_900))) }
            for (index, row) in rows.enumerated() {
                _ = try await store.add(Transaction(
                    id: "a\(offset)-\(index)", date: text, description: row.1, amount: row.2, currency: "KZT",
                    type: .expense, category: row.0, accountId: account
                ))
            }
        }
        await coordinator.insightsViewModel.refreshInsightsAndWait()
        return coordinator
    }

    private func analyticsScreen(_ coordinator: AppCoordinator) -> some View {
        NavigationStack { InsightsView(insightsViewModel: coordinator.insightsViewModel) }
            .mockupEnvironment(coordinator)
            .environment(coordinator.formatSettings)
    }

    /// The whole screen on today's date, a small iPhone, large text, hidden amounts, long names.
    @Test func analytics() async throws {
        let coordinator = try await analyticsCoordinator(days: 130)
        try await render("analytics", height: 2700) { analyticsScreen(coordinator) }
        try await render("analytics-small", width: 375, height: 667) { analyticsScreen(coordinator) }
        try await render("analytics-large-text", width: 375, height: 2700) {
            analyticsScreen(coordinator).environment(\.dynamicTypeSize, .accessibility2)
        }
        try await render("analytics-hidden", height: 1500) {
            analyticsScreen(coordinator).environment(\.amountsHidden, true)
        }
        try await render("analytics-payday", height: 874) {
            Color.clear.background(AppColors.Background.page)
                .sheet(isPresented: .constant(true)) { PaydaySheet().mockupEnvironment(coordinator) }
        }
        // Little is left until payday: the rent and the usual days take more.
        let short = try await analyticsCoordinator(days: 130, salary: 308_000)
        try await render("analytics-short", height: 874) { analyticsScreen(short) }
        let long = try await analyticsCoordinator(days: 130, longNames: true)
        try await render("analytics-long", width: 375, height: 2300) { analyticsScreen(long) }
    }

    /// "What if…": today's plan, and "Until payday" with a goal.
    @Test func analyticsWhatIf() async throws {
        let coordinator = try await analyticsCoordinator(days: 130)
        try await render("analytics-what-if", height: 1200) {
            PushedMockup { WhatIfView() }.mockupEnvironment(coordinator)
        }
        try await render("analytics-what-if-small", width: 375, height: 667) {
            PushedMockup { WhatIfView() }.mockupEnvironment(coordinator)
        }
        // The usual days take more than there is, and a goal that lasts.
        let short = try await analyticsCoordinator(days: 130, salary: 308_000)
        try await render("analytics-what-if-short", height: 1200) {
            PushedMockup { WhatIfView() }.mockupEnvironment(short)
        }
        await short.settingsViewModel.updateSpendingGoal(SpendingGoal(perDay: 6_000, currency: "KZT", until: "2099-01-01"))
        try await render("analytics-what-if-goal", height: 1200) {
            PushedMockup { WhatIfView() }.mockupEnvironment(short)
        }
        try await render("analytics-goal", height: 420) {
            NavigationStack {
                ScrollView { UntilPaydayCard().screenPadding() }
            }
            .mockupEnvironment(short)
        }
    }

    /// "The week in review": a question, a long name, and the last page.
    @Test func analyticsWeekReview() async throws {
        let coordinator = try await analyticsCoordinator(days: 130)
        let category = coordinator.transactionStore.categories.first { $0.type == .expense }?.name ?? ""
        func question(_ id: String, _ name: String, _ amount: Double, basis: WeekReview.Basis = .merchant, visits: Bool = true) -> WeekReview.Question {
            let days = [("2026-11-24", 6_900.0), ("2026-11-28", 7_400), ("2026-12-02", 7_200), ("2026-12-07", 7_300), ("2026-12-11", amount)]
            return WeekReview.Question(
                transactionId: id, name: name, categoryKey: category, merchant: id, day: "2026-12-11", amount: amount,
                basis: basis, usual: 7_300, visits: visits ? days.map { .init(day: $0.0, amount: $0.1) } : []
            )
        }
        let questions = [
            question("1", "Magnum", 28_600), question("2", "Строительный гипермаркет «Леруа Мерлен», Алматы", 1_284_600, basis: .category),
            question("3", "Wildberries", 64_000, basis: .all, visits: false),
        ]
        func page(_ questions: [WeekReview.Question], marked: [WeekReview.Question] = []) -> some View {
            PushedMockup { WeekReviewView(questions: questions, week: "2026-12-07", currency: "KZT", marked: marked) }
                .mockupEnvironment(coordinator)
        }
        try await render("analytics-week-review", height: 874) { page(questions) }
        try await render("analytics-week-review-small", width: 375, height: 667) { page([questions[1], questions[0]]) }
        try await render("analytics-week-review-large-text", width: 375, height: 1400) {
            page(questions).environment(\.dynamicTypeSize, .accessibility2)
        }
        try await render("analytics-week-review-all", height: 874) { page([questions[2]]) }
        try await render("analytics-week-review-done", height: 874) { page([], marked: questions) }
        try await render("analytics-week-review-card", height: 420) {
            NavigationStack { ScrollView { AttentionSection(items: [], reviewQuestions: 4) } }
                .mockupEnvironment(coordinator)
        }
    }

    /// The first days, before any conclusion.
    @Test func analyticsFirstDays() async throws {
        let coordinator = try await analyticsCoordinator(days: 3)
        try await render("analytics-first-days", height: 1100) { analyticsScreen(coordinator) }
        try await render("analytics-first-days-small", width: 375, height: 667) { analyticsScreen(coordinator) }
    }

    /// The chart in the middle of a month (16 December), each side, with Ten's questions, and the
    /// attention cards of every kind.
    @Test func analyticsChart() async throws {
        let coordinator = try await analyticsCoordinator(days: 1)
        let calendar = Calendar.current
        let now = Self.day(2026, 12, 16)
        let rows = (0..<77).flatMap { offset -> [Tenra.Transaction] in
            let day = calendar.date(byAdding: .day, value: -offset, to: now)!
            let text = DateFormatters.dateFormatter.string(from: day)
            func row(_ amount: Double, _ category: String, _ type: TransactionType = .expense) -> Tenra.Transaction {
                Tenra.Transaction(
                    id: "\(offset)-\(category)", date: text, description: category, amount: amount, currency: "KZT",
                    type: type, category: category, accountId: "a"
                )
            }
            let isDecember = calendar.component(.month, from: day) == 12
            var rows = [row(Double(4_800 + offset * 3_170 % 9_000) * (isDecember ? 0.85 : 1), "Food")]
            if calendar.component(.day, from: day) == 1 { rows.append(row(180_000, "Home")) }
            if calendar.component(.day, from: day) == 10 { rows.append(row(650_000, "Salary", .income)) }
            return rows
        }
        let overview = try #require(PeriodOverview.build(
            granularity: .month, transactions: rows, firstRecord: Self.day(2026, 9, 1), baseCurrency: "KZT",
            rates: RateSnapshot(),
            projection: MonthProjection(spentSoFar: 306_000, pace: 9_100, daysLeft: 15, planned: 34_000, incomeToCome: 0),
            now: now
        ))
        func insight(_ kind: InsightType, _ now: Double, _ before: Double, name: String, perYear: Double? = nil) -> Insight {
            Insight(
                id: "\(kind)", type: kind, title: "", subtitle: name,
                metric: InsightMetric(value: now, formattedValue: "", currency: "KZT", unit: nil),
                trend: nil, severity: .warning, category: .spending, detailData: nil,
                subject: InsightSubject(key: name, before: before, perYear: perYear)
            )
        }
        let items = AttentionItem.items(
            from: [
                insight(.spendingSpike, 48_300, 30_200, name: "Кафе"),
                insight(.subscriptionPriceIncrease, 7_000, 6_000, name: "Яндекс Плюс", perYear: 12_000),
                insight(.averageCheckGrowth, 9_400, 7_300, name: "Magnum"),
            ],
            categories: [CustomCategory(name: "Кафе", iconSource: .sfSymbol("cup.and.saucer"), colorHex: "#FF9500", type: .expense)],
            series: [], baseCurrency: "KZT"
        )
        try await render("analytics-chart", height: 1500) {
            NavigationStack {
                ScrollView {
                    VStack(spacing: AppSpacing.xxl) {
                        PeriodOverviewSection(overview: overview, totals: overview.now, months: [], currency: "KZT", onAsk: { _ in })
                        AttentionSection(items: items)
                        AttentionSection(items: [])
                    }
                    .padding(.vertical, AppSpacing.lg)
                }
            }
            .mockupEnvironment(coordinator)
        }
    }

    // MARK: - Surfaces: Liquid Glass or a grey fill (the owner's review, 2026-12-21)

    /// A coordinator on its own store with three accounts, five categories and a month of
    /// records, loaded (`initialize()` runs first, so Home's own call is a no-op).
    private func demoCoordinator() async throws -> AppCoordinator {
        let repo = UserDefaultsRepository(userDefaults: UserDefaults(suiteName: "mockups.surfaces.\(UUID().uuidString)")!)
        let coordinator = AppCoordinator(repository: repo)
        await coordinator.initialize()
        FeatureTourState.markSeen(.homeCategories)
        let currency = coordinator.settingsViewModel.settings.baseCurrency
        let accounts = coordinator.accountsViewModel
        await accounts.addAccount(name: "Kaspi Gold", initialBalance: 480_000, currency: currency, iconSource: .sfSymbol("creditcard"))
        await accounts.addAccount(name: "Cash", initialBalance: 35_000, currency: currency, iconSource: .sfSymbol("banknote"))
        await accounts.addAccount(name: "Savings", initialBalance: 1_250_000, currency: currency, iconSource: .sfSymbol("building.columns"))
        let categories: [(String, String, String)] = [
            ("Groceries", "cart", "#34C759"), ("Cafe", "cup.and.saucer", "#FF9500"),
            ("Transport", "car", "#0A84FF"), ("Home", "house", "#8E7CF0"), ("Fun", "gamecontroller", "#FF2D55"),
        ]
        for (index, category) in categories.enumerated() {
            coordinator.categoriesViewModel.addCategory(CustomCategory(
                id: "surface-\(index)", name: category.0, iconSource: .sfSymbol(category.1),
                colorHex: category.2, type: .expense
            ))
        }
        let store = coordinator.transactionStore
        let accountId = try #require(store.accounts.first?.id)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        for offset in 0..<24 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let category = categories[offset % categories.count]
            _ = try await store.add(Transaction(
                id: "s\(offset)", date: DateFormatters.dateFormatter.string(from: day),
                description: category.0, amount: Double(2_500 + (offset * 1_700) % 14_000),
                currency: currency, type: .expense, category: category.0, accountId: accountId
            ))
        }
        return coordinator
    }

    /// Home, Settings and an account's screen, each on glass and on the grey fill.
    @Test func surfaces() async throws {
        let coordinator = try await demoCoordinator()
        let account = try #require(coordinator.transactionStore.accounts.first)
        // Home over the spending gradient: glass, and frosted (what an app of grey cards draws there).
        await coordinator.settingsViewModel.updateBackgroundMode(.gradient)
        for style in [SurfaceStyle.glass, .frosted] {
            let suffix = style == .glass ? "glass" : "frosted"
            try await render("surface-home-gradient-\(suffix)", height: 1500) {
                ContentView()
                    .environment(TimeFilterManager())
                    .environment(coordinator)
                    .environment(coordinator.transactionStore)
                    .environment(HomePersistentState())
                    .environment(PremiumManager.shared)
                    .environment(coordinator.formatSettings)
                    .surfaceStyle(style)
            }
        }
        // Over a wallpaper: a landscape, and the two ends a photo can reach behind a card.
        await coordinator.settingsViewModel.updateBackgroundMode(.wallpaper)
        for (name, image) in [("photo", Self.landscape()), ("white", Self.plain(.white)), ("black", Self.plain(.black))] {
            let homeState = HomePersistentState()
            homeState.wallpaperImage = image
            try await render("surface-home-wallpaper-\(name)", height: 1500) {
                ContentView()
                    .environment(TimeFilterManager())
                    .environment(coordinator)
                    .environment(coordinator.transactionStore)
                    .environment(homeState)
                    .environment(PremiumManager.shared)
                    .environment(coordinator.formatSettings)
                    .surfaceStyle(.frosted)
            }
        }
        await coordinator.settingsViewModel.updateBackgroundMode(.none)
        // The grey at every level: a card on the page, a card in it, the same in a sheet.
        try await render("surface-levels", height: 874) {
            Color.clear.background(AppColors.Background.page)
                .overlay(alignment: .top) { SurfaceLevels().padding(.top, 72) }
                .sheet(isPresented: .constant(true)) {
                    SurfaceLevels().padding(.top, 24).presentationDetents([.medium])
                }
                .surfaceStyle(.fill)
        }
        for style in [SurfaceStyle.glass, .fill] {
            let suffix = style == .glass ? "glass" : "fill"
            try await render("surface-home-\(suffix)", height: 1500) {
                ContentView()
                    .environment(TimeFilterManager())
                    .environment(coordinator)
                    .environment(coordinator.transactionStore)
                    .environment(HomePersistentState())
                    .environment(PremiumManager.shared)
                    .environment(coordinator.formatSettings)
                    .surfaceStyle(style)
            }
            try await render("surface-settings-\(suffix)", height: 1500) {
                NavigationStack {
                    SettingsView(
                        settingsViewModel: coordinator.settingsViewModel,
                        transactionsViewModel: coordinator.transactionsViewModel,
                        accountsViewModel: coordinator.accountsViewModel,
                        categoriesViewModel: coordinator.categoriesViewModel,
                        transactionStore: coordinator.transactionStore,
                        cloudSyncViewModel: coordinator.cloudSyncViewModel
                    )
                }
                .environment(coordinator)
                .environment(PremiumManager.shared)
                .environment(coordinator.formatSettings)
                .surfaceStyle(style)
            }
            try await render("surface-account-\(suffix)", height: 1500) {
                NavigationStack {
                    AccountDetailView(
                        transactionStore: coordinator.transactionStore,
                        transactionsViewModel: coordinator.transactionsViewModel,
                        accountsViewModel: coordinator.accountsViewModel,
                        categoriesViewModel: coordinator.categoriesViewModel,
                        account: account
                    )
                }
                .environment(coordinator)
                .environment(coordinator.transactionStore)
                .environment(TimeFilterManager())
                .environment(PremiumManager.shared)
                .surfaceStyle(style)
            }
        }
    }

    /// The budget's pace on a category, "Upcoming payments", its card in Finances (the DesignKit
    /// components' round, 2026-12-24).
    @Test func paceAndUpcomingPayments() async throws {
        let coordinator = try await demoCoordinator()
        let store = coordinator.transactionStore
        let currency = coordinator.settingsViewModel.settings.baseCurrency
        let account = try #require(store.accounts.first)
        let today = Calendar.current.startOfDay(for: Date())
        func key(_ offset: Int) -> String {
            DateFormatters.dateFormatter.string(from: Calendar.current.date(byAdding: .day, value: offset, to: today) ?? today)
        }
        var category = try #require(store.categories.first { $0.name == "Groceries" })
        category.budgetAmount = 90_000
        coordinator.categoriesViewModel.updateCategory(category)
        for (index, subscription) in [("Netflix", "netflix.com", 4_990.0), ("Spotify", "spotify.com", 2_490.0), ("iCloud", "icloud.com", 1_290.0)].enumerated() {
            try await store.createSeries(RecurringSeries(
                amount: Decimal(subscription.2), currency: currency, category: "Fun", description: subscription.0,
                accountId: account.id, frequency: .monthly, startDate: key(index * 2 + 1),
                kind: .subscription, iconSource: .brandService(subscription.1), status: .active
            ))
        }
        store.addAccount(Account(
            id: "mockup-loan", name: "Car loan", currency: currency, iconSource: .brandService("halykbank.kz"),
            loanInfo: LoanInfo(
                bankName: "Halyk Bank", loanType: .annuity, originalPrincipal: 5_000_000, remainingPrincipal: 3_500_000,
                interestRateAnnual: 18.5, termMonths: 48, startDate: "2025-10-01",
                paymentDay: Calendar.current.component(.day, from: today), paymentsMade: 13
            ),
            initialBalance: 3_500_000
        ))
        try await render("budget-pace", height: 1500) {
            NavigationStack {
                CategoryDetailView(
                    transactionStore: store,
                    transactionsViewModel: coordinator.transactionsViewModel,
                    categoriesViewModel: coordinator.categoriesViewModel,
                    accountsViewModel: coordinator.accountsViewModel,
                    category: category
                )
            }
            .environment(coordinator)
            .environment(store)
            .environment(TimeFilterManager())
            .environment(PremiumManager.shared)
        }
        try await render("upcoming-payments", height: 874) {
            NavigationStack { UpcomingPaymentsView() }
                .environment(coordinator)
                .environment(store)
                .environment(TimeFilterManager())
                .environment(PremiumManager.shared)
        }
        try await render("upcoming-finances", height: 1500) {
            FinancesView()
                .environment(coordinator)
                .environment(store)
                .environment(TimeFilterManager())
                .environment(PremiumManager.shared)
        }
    }

    /// The accounts as a stack and an account's screen with its card (the DesignKit components' round, 2026-12-24).
    @Test func accountsStackAndCard() async throws {
        let coordinator = try await demoCoordinator()
        let store = coordinator.transactionStore
        await coordinator.accountsViewModel.addAccount(
            name: "Travel", initialBalance: 1_240, currency: "USD", iconSource: .sfSymbol("airplane")
        )
        let accounts = store.accounts.sortedByOrder()
        let account = try #require(accounts.first)
        try await render("accounts-stack", height: 874) {
            NavigationStack {
                AccountsManagementView(
                    accountsViewModel: coordinator.accountsViewModel,
                    depositsViewModel: coordinator.depositsViewModel,
                    loansViewModel: coordinator.loansViewModel,
                    transactionsViewModel: coordinator.transactionsViewModel
                )
            }
            .environment(coordinator)
            .environment(store)
            .environment(TimeFilterManager())
            .environment(PremiumManager.shared)
        }
        for (name, shown) in [("account-card", account), ("account-card-usd", accounts.last ?? account)] {
            try await render(name, height: 874) {
                NavigationStack {
                    AccountDetailView(
                        transactionStore: store,
                        transactionsViewModel: coordinator.transactionsViewModel,
                        accountsViewModel: coordinator.accountsViewModel,
                        categoriesViewModel: coordinator.categoriesViewModel,
                        account: shown
                    )
                }
                .environment(coordinator)
                .environment(store)
                .environment(TimeFilterManager())
                .environment(PremiumManager.shared)
            }
        }
    }

    /// The transfer and the top-up on the iPhones they have to fit (440, 402 and 375 pt wide, SE): empty,
    /// with an amount, two currencies, long names and sums, subcategories, large text.
    @Test func transferForm() async throws {
        let coordinator = try await demoCoordinator()
        CurrencyRateStore.shared.updateCurrentRates(ExchangeRates(
            pivot: "KZT", rates: ["USD": 520], date: Date(), providerName: "mockup"
        ))
        let accounts = coordinator.accountsViewModel
        let currency = coordinator.settingsViewModel.settings.baseCurrency
        await accounts.addAccount(name: "Travel", initialBalance: 1_240, currency: "USD", iconSource: .sfSymbol("airplane"))
        await accounts.addAccount(name: "Joint savings for the house in Almaty", initialBalance: 125_320_000,
                                  currency: currency, iconSource: .sfSymbol("house"))
        let categories = coordinator.categoriesViewModel
        for (id, name) in [("salary", "Salary"), ("side", "Side jobs")] {
            categories.addCategory(CustomCategory(id: id, name: name, iconSource: .sfSymbol("briefcase"),
                                                  colorHex: "#34C759", type: .income))
        }
        func id(_ name: String) throws -> String {
            try #require(coordinator.transactionStore.accounts.first { $0.name.hasPrefix(name) }).id
        }
        func form(_ from: String, _ to: String?, _ amount: String, swapped: Bool = false) throws -> AccountActionViewModel {
            let account = try #require(coordinator.transactionStore.accounts.first { $0.name.hasPrefix(from) })
            let form = AccountActionViewModel(
                account: account, accountsViewModel: accounts,
                transactionsViewModel: coordinator.transactionsViewModel, categoriesViewModel: categories,
                defaultAction: to == nil ? .income : .transfer
            )
            if let to {
                form.selectedTargetAccountId = try id(to)
                form.handleTargetSelectionChange()
            }
            form.amountText = amount
            if swapped { form.swapTransferEnds() }
            return form
        }
        let big = CGSize(width: 440, height: 956), usual = CGSize(width: 402, height: 874)
        let small = CGSize(width: 375, height: 812)
        let screens: [(String, CGSize, AccountActionViewModel, DynamicTypeSize)] = [
            ("transfer-empty-402", usual, try form("Kaspi", "Savings", ""), .large),
            ("transfer-440", big, try form("Kaspi", "Savings", "10000"), .large),
            ("transfer-402", usual, try form("Kaspi", "Savings", "10000"), .large),
            ("transfer-fx-402", usual, try form("Kaspi", "Travel", "10000"), .large),
            ("transfer-text-402", usual, try form("Kaspi", "Savings", "10000"), .xxxLarge),
            ("transfer-access-402", usual, try form("Kaspi", "Savings", "10000"), .accessibility2),
            ("transfer-375", small, try form("Kaspi", "Savings", "10000"), .large),
            ("transfer-long-375", small, try form("Joint", "Savings", "1250000"), .large),
            ("transfer-se", CGSize(width: 375, height: 667), try form("Kaspi", "Savings", "10000"), .large),
            ("top-up-402", usual, try form("Kaspi", nil, "10000"), .large),
            ("top-up-375", small, try form("Kaspi", nil, "10000"), .large),
        ]
        for (name, size, form, text) in screens {
            try await render(name, width: size.width, height: size.height, homeIndicator: true) {
                PushedMockup { TransferMockup(coordinator: coordinator, form: form) }
                    .environment(coordinator)
                    .environment(coordinator.transactionStore)
                    .environment(TimeFilterManager())
                    .environment(PremiumManager.shared)
                    .dynamicTypeSize(text)
            }
        }
    }

    /// A new expense (an amount, a sum in millions, another currency) and an entry being edited: the
    /// amount in the middle, its currency after it, what will be left on the account's card.
    @Test func entryForms() async throws {
        let coordinator = try await demoCoordinator()
        CurrencyRateStore.shared.updateCurrentRates(ExchangeRates(
            pivot: "KZT", rates: ["USD": 520], date: Date(), providerName: "mockup"
        ))
        let store = coordinator.transactionStore
        let base = coordinator.settingsViewModel.settings.baseCurrency
        let usual = CGSize(width: 402, height: 874), small = CGSize(width: 375, height: 812)
        let entries: [(String, CGSize, Double, String)] = [
            ("expense-402", usual, 4_500, base), ("expense-millions-402", usual, 1_250_000, base),
            ("expense-fx-402", usual, 25, "USD"), ("expense-375", small, 4_500, base),
        ]
        for (name, size, amount, currency) in entries {
            try await render(name, width: size.width, height: size.height, homeIndicator: true) {
                PushedMockup {
                    TransactionAddModal(
                        category: "Groceries", type: .expense, currency: currency, accounts: store.accounts,
                        transactionsViewModel: coordinator.transactionsViewModel,
                        categoriesViewModel: coordinator.categoriesViewModel,
                        accountsViewModel: coordinator.accountsViewModel, transactionStore: store,
                        prefill: .init(amount: amount, date: Date(), description: ""), onDismiss: {}
                    )
                }
                .mockupEnvironment(coordinator)
            }
        }
        let entry = try #require(store.transactions.first { $0.category == "Groceries" })
        try await render("edit-402", homeIndicator: true) {
            TransactionEditView(
                transaction: entry, transactionsViewModel: coordinator.transactionsViewModel,
                categoriesViewModel: coordinator.categoriesViewModel,
                accountsViewModel: coordinator.accountsViewModel, transactionStore: store,
                accounts: store.accounts, customCategories: coordinator.categoriesViewModel.customCategories,
                balanceCoordinator: coordinator.balanceCoordinator
            )
            .mockupEnvironment(coordinator)
        }
    }

    /// A wallpaper of one colour.
    /// Someone without a record, right after onboarding: Home with Ten's first-entry card, and the
    /// add form that saves with "Save", on the usual iPhone, a small one and the smallest.
    @Test func firstEntry() async throws {
        let defaults = UserDefaults.standard
        let kept = [EntrySaveStyle.key, FirstEntryCard.hiddenKey].map { ($0, defaults.object(forKey: $0)) }
        defer { for (key, value) in kept { defaults.set(value, forKey: key) } }
        defaults.removeObject(forKey: FirstEntryCard.hiddenKey)
        defaults.set(true, forKey: EntrySaveStyle.key)

        let repo = UserDefaultsRepository(userDefaults: UserDefaults(suiteName: "mockups.firstEntry.\(UUID().uuidString)")!)
        let coordinator = AppCoordinator(repository: repo)
        await coordinator.initialize()
        let base = coordinator.settingsViewModel.settings.baseCurrency
        await coordinator.accountsViewModel.addAccount(name: "Kaspi Gold", initialBalance: 150_000, currency: base, iconSource: .sfSymbol("creditcard"))
        for (index, preset) in CategoryPreset.defaultExpense.enumerated() {
            coordinator.categoriesViewModel.addCategory(CustomCategory(
                id: "first-\(index)", name: String(localized: String.LocalizationValue(preset.nameKey)),
                iconSource: preset.iconSource, colorHex: preset.colorHex, type: .expense, order: index
            ))
        }
        let store = coordinator.transactionStore
        let category = try #require(coordinator.categoriesViewModel.customCategories.first { $0.id == "first-0" })
        let sizes = [CGSize(width: 402, height: 874), CGSize(width: 375, height: 812), CGSize(width: 375, height: 667)]
        for size in sizes {
            let suffix = "\(Int(size.width))x\(Int(size.height))"
            try await render("first-entry-home-\(suffix)", width: size.width, height: size.height, homeIndicator: size.height > 700) {
                ContentView()
                    .mockupEnvironment(coordinator)
                    .environment(HomePersistentState())
                    .environment(coordinator.formatSettings)
            }
            try await render("first-entry-form-\(suffix)", width: size.width, height: size.height, homeIndicator: size.height > 700) {
                PushedMockup {
                    TransactionAddModal(
                        category: category.name, type: .expense, currency: base, accounts: store.accounts,
                        transactionsViewModel: coordinator.transactionsViewModel,
                        categoriesViewModel: coordinator.categoriesViewModel,
                        accountsViewModel: coordinator.accountsViewModel, transactionStore: store,
                        prefill: .init(amount: 4_500, date: Date(), description: ""), onDismiss: {}
                    )
                }
                .mockupEnvironment(coordinator)
            }
        }
    }

    /// Settings and its eight sections with payments to check, remembered merchants and a backup,
    /// on the usual iPhone; the main page on the smallest one and at a large text size too; and
    /// Tenra Pro's card in each of its states.
    @Test func settingsSections() async throws {
        let coordinator = try await demoCoordinator()
        let currency = coordinator.settingsViewModel.settings.baseCurrency
        let (captures, cards, merchants) = (WalletCaptureStore.shared, CardAccountMemory.shared, MerchantCategoryMemory.shared)
        defer { captures.reset(); cards.reset(); merchants.reset() }
        for (index, name) in ["Starbucks", "Magnum", "Yandex Go"].enumerated() {
            captures.record(
                transactionId: "s\(index)",
                payment: WalletPayment(
                    id: "mockup-\(index)", amount: 2_500, currencyCode: currency, merchant: name,
                    card: "Kaspi Gold", accountId: nil, date: Date()
                ),
                guesses: index < 2 ? [.category] : []
            )
            merchants.remember(categoryId: "surface-\(index)", forMerchant: name)
        }
        if let account = coordinator.transactionStore.accounts.first {
            cards.remember(accountId: account.id, forCard: "Kaspi Gold")
        }
        func backups() {
            coordinator.cloudSyncViewModel.backups = [BackupMetadata(
                id: "mockup", date: Date(), transactionCount: 1_240, accountCount: 3, categoryCount: 18,
                modelVersion: "v9", fileSize: 4_300_000, appVersion: "1.13"
            )]
            coordinator.cloudSyncViewModel.storageUsed = 4_300_000
        }
        func page<Page: View>(
            _ name: String, width: CGFloat = 402, height: CGFloat = 874,
            @ViewBuilder _ content: @escaping () -> Page
        ) async throws {
            backups()
            try await render("settings-\(name)", width: width, height: height, homeIndicator: height > 700) {
                PushedMockup(content: content)
                    .mockupEnvironment(coordinator)
                    .environment(coordinator.formatSettings)
            }
        }
        func main() -> SettingsView {
            SettingsView(
                settingsViewModel: coordinator.settingsViewModel,
                transactionsViewModel: coordinator.transactionsViewModel,
                accountsViewModel: coordinator.accountsViewModel,
                categoriesViewModel: coordinator.categoriesViewModel,
                transactionStore: coordinator.transactionStore,
                cloudSyncViewModel: coordinator.cloudSyncViewModel,
                showsTen: true
            )
        }
        try await page("main") { main() }
        try await page("main-375", width: 375, height: 667) { main() }
        try await page("main-large", height: 1500) { main().dynamicTypeSize(.accessibility2) }
        try await page("appearance") {
            SettingsAppearanceView(
                settingsViewModel: coordinator.settingsViewModel,
                transactionsViewModel: coordinator.transactionsViewModel,
                categoriesViewModel: coordinator.categoriesViewModel,
                transactionStore: coordinator.transactionStore
            )
        }
        try await page("notifications", width: 375) { SettingsNotificationsView() }
        try await page("autocapture", width: 375) {
            SettingsAutoCaptureView(
                transactionsViewModel: coordinator.transactionsViewModel,
                categoriesViewModel: coordinator.categoriesViewModel,
                accountsViewModel: coordinator.accountsViewModel,
                transactionStore: coordinator.transactionStore
            )
        }
        try await page("assistant", width: 375) { SettingsAssistantView(showsTen: true) }
        try await page("privacy") { SettingsPrivacyView(showsTen: true) }
        try await page("data", width: 375) {
            SettingsDataView(
                settingsViewModel: coordinator.settingsViewModel,
                transactionsViewModel: coordinator.transactionsViewModel,
                accountsViewModel: coordinator.accountsViewModel,
                categoriesViewModel: coordinator.categoriesViewModel,
                cloudSyncViewModel: coordinator.cloudSyncViewModel
            )
        }
        try await page("help") { SettingsHelpView(showsTen: true) }
        try await page("about") { SettingsAboutView() }

        func status(_ plan: ProStatus.Plan, billingIssue: Bool = false) -> ProStatus {
            ProStatus(
                plan: plan, expirationDate: plan == .lifetime ? nil : Self.day(2027, 8, 12),
                willRenew: !billingIssue, managementURL: nil, billingIssue: billingIssue
            )
        }
        try await render("settings-pro-card", width: 375, height: 620) {
            VStack(spacing: AppSpacing.lg) {
                SettingsProCard(shown: .free)
                SettingsProCard(shown: .subscriber(status(.annual)))
                SettingsProCard(shown: .subscriber(status(.annual, billingIssue: true)))
                SettingsProCard(shown: .subscriber(status(.lifetime)))
                SettingsProCard(shown: .founder)
            }
            .screenPadding()
            .frame(maxHeight: .infinity)
            .background(AppColors.Background.page)
            .mockupEnvironment(coordinator)
        }
    }

    private static func plain(_ color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 402, height: 874)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 402, height: 874))
        }
    }

    /// A wallpaper with light and dark in it: a sunset sky over dark hills and water.
    private static func landscape() -> UIImage {
        let size = CGSize(width: 402, height: 874)
        return UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            let sky = [UIColor(red: 0.16, green: 0.32, blue: 0.62, alpha: 1), UIColor(red: 0.98, green: 0.72, blue: 0.52, alpha: 1)]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sky.map(\.cgColor) as CFArray, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 420), options: .drawsAfterEndLocation)
            }
            UIColor(red: 1, green: 0.93, blue: 0.75, alpha: 1).setFill()
            cg.fillEllipse(in: CGRect(x: 250, y: 250, width: 90, height: 90))
            for (color, top) in [(UIColor(red: 0.35, green: 0.3, blue: 0.42, alpha: 1), 360.0), (UIColor(red: 0.09, green: 0.16, blue: 0.14, alpha: 1), 440.0)] {
                color.setFill()
                cg.move(to: CGPoint(x: 0, y: size.height))
                for x in stride(from: 0.0, through: 402.0, by: 6) {
                    cg.addLine(to: CGPoint(x: x, y: top + 34 * sin(x / 47 + top) + 16 * sin(x / 19)))
                }
                cg.addLine(to: CGPoint(x: size.width, y: size.height))
                cg.fillPath()
            }
            UIColor(red: 0.2, green: 0.45, blue: 0.5, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 620, width: size.width, height: 254))
        }
    }

    // MARK: - Rendering

    /// Draws `content` in an iPhone-sized window, in the light and the dark theme, into
    /// `<name>-light.png` and `<name>-dark.png`.
    private func render<Content: View>(
        _ name: String,
        width: CGFloat = 402,
        height: CGFloat = 874,
        homeIndicator: Bool = false,
        @ViewBuilder _ content: () -> Content
    ) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for style in [UIUserInterfaceStyle.light, .dark] {
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
            window.frame = CGRect(x: 0, y: 0, width: width, height: height)
            window.overrideUserInterfaceStyle = style
            let controller = UIHostingController(rootView: content())
            window.rootViewController = controller
            window.isHidden = false
            // A window that is not the screen's size has no home indicator's inset of its own.
            if homeIndicator { controller.additionalSafeAreaInsets.bottom = max(0, 34 - window.safeAreaInsets.bottom) }
            // Lay out, load fonts and let entrance animations settle: polls, not a deadline
            // (CLAUDE.md, Testing).
            for _ in 0..<40 { try await Task.sleep(for: .milliseconds(50)) }
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let file = directory.appendingPathComponent("\(name)-\(style == .dark ? "dark" : "light").png")
            try #require(image.pngData()).write(to: file)
            window.isHidden = true
            window.rootViewController = nil
        }
    }
}

/// A screen pushed onto a stack, so the bar has its real back button.
private struct PushedMockup<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack(path: .constant([1])) {
            Color.clear.navigationDestination(for: Int.self) { _ in content() }
        }
    }
}

private extension View {
    func mockupEnvironment(_ coordinator: AppCoordinator) -> some View {
        environment(coordinator)
            .environment(coordinator.transactionStore)
            .environment(TimeFilterManager())
            .environment(PremiumManager.shared)
    }
}

/// The transfer screen with the namespace it takes from the screen that pushes it.
private struct TransferMockup: View {
    let coordinator: AppCoordinator
    let form: AccountActionViewModel
    @Namespace private var namespace

    var body: some View {
        AccountActionView(
            transactionsViewModel: coordinator.transactionsViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            account: form.account,
            namespace: namespace,
            categoriesViewModel: coordinator.categoriesViewModel,
            viewModel: form
        )
    }
}

/// A grey card with a card and a track in it, and a line of secondary text.
private struct SurfaceLevels: View {
    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text(verbatim: "Карточка").font(AppTypography.h4)
            Text(verbatim: "Второстепенный текст").font(AppTypography.bodySmall)
                .foregroundStyle(AppColors.Text.secondary)
            LinearProgressBar(value: 0.6, animatesOnAppear: false)
            Text(verbatim: "Карточка в карточке")
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardContentPadding()
                .cardStyle()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardContentPadding()
        .cardStyle()
        .screenPadding()
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Mock views for Ten as a full agent (in review; not app code)

/// A chat pushed onto a stack (so the bar has its real back button): Ten large in a glass
/// circle in the middle of the bar, hanging a little below it, a capsule with his name or the
/// step he is on over the circle's bottom edge (the owner's references, 2026-12-11), the thread
/// scrolling under him, the field at the bottom.
private struct TenAgentChatMockup<Thread: View>: View {
    let label: String
    let mood: ParticleCreature.Mood
    @ViewBuilder let thread: Thread
    @State private var draft = ""

    var body: some View {
        NavigationStack(path: .constant([1])) {
            Color.clear
                .navigationDestination(for: Int.self) { _ in chat }
        }
    }

    private var chat: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                thread
            }
            .screenPadding()
            .padding(.vertical, AppSpacing.lg)
        }
        .background(AppColors.Background.page)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Image(symbol: "square.and.pencil")
            }
        }
        .safeAreaBar(edge: .top) { badge }
        .safeAreaInset(edge: .bottom) {
            MessageComposer(text: $draft, placeholder: "Спросить Тэна", onVoice: {}, onSend: {})
                .screenPadding()
                .padding(.bottom, AppSpacing.sm)
        }
    }

    /// Ten in his circle with the capsule over its bottom edge, lifted into the bar.
    private var badge: some View {
        VStack(spacing: -TenAgentMockMetrics.labelOverlap) {
            ParticleCreature(mood: mood, style: .compact)
                .frame(width: TenAgentMockMetrics.creature, height: TenAgentMockMetrics.creature)
                .frame(width: TenAgentMockMetrics.circle, height: TenAgentMockMetrics.circle)
                .glassEffect(.regular, in: Circle())
            Text(label)
                .font(AppTypography.caption.weight(.semibold))
                .foregroundStyle(AppColors.Text.primary)
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.xs)
                .glassEffect(.regular, in: Capsule())
        }
        .padding(.top, -TenAgentMockMetrics.lift)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
    }
}

/// The change set of the category audit v2: each change with its reason and a checkbox, then
/// "Apply 3" and "Change"; once applied, one line with Undo.
private struct TenAgentChangeSetCard: View {
    let applied: Bool

    var body: some View {
        if applied {
            StatusBanner("Применено 3 изменения в категориях", status: .positive, systemImage: "checkmark.circle.fill")
            DSButton("Отменить", systemImage: "arrow.uturn.backward", appearance: .flat, role: .neutral, size: .small) {}
        } else {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                FormSection(header: "Новый порядок категорий · 4") {
                    UniversalRow("Кафе + Рестораны → Еда вне дома", icon: "fork.knife",
                                 hint: "Одни и те же места: 92% записей у общих продавцов",
                                 accessory: .checkmark(isSelected: true) {})
                    UniversalRow("Такси → подкатегория в «Транспорт»", icon: "car",
                                 hint: "Один продавец, 38 записей",
                                 accessory: .checkmark(isSelected: true) {})
                    UniversalRow("Glovo и Wolt → новая подкатегория «Доставка»", icon: "bag",
                                 hint: "46 записей сейчас лежат в «Продуктах» и «Другом»",
                                 accessory: .checkmark(isSelected: true) {})
                    UniversalRow("Удалить пустую «Хобби 2»", icon: "trash",
                                 hint: "Ни одной записи за год",
                                 accessory: .checkmark(isSelected: false) {})
                }
                HStack(spacing: AppSpacing.sm) {
                    DSButton("Применить 3", systemImage: "checkmark", size: .medium) {}
                    DSButton("Изменить", appearance: .secondary, size: .medium) {}
                }
            }
        }
    }
}

private enum TenAgentMockData {
    static let doneSteps: [ActionLog.Step] = [
        .init(id: "audit", "Посмотрел категории за год", detail: "23 категории, 2 140 записей", systemImage: "square.grid.2x2"),
        .init(id: "merchants", "Сравнил продавцов по категориям", detail: "Кафе и Рестораны: одни и те же места", systemImage: "storefront"),
        .init(id: "idle", "Нашёл пустые и редкие", detail: "1 пустая, 4 реже раза в месяц", systemImage: "tray"),
        .init(id: "plan", "Собрал новый порядок", detail: "4 изменения", systemImage: "wand.and.stars"),
    ]
}

private enum TenAgentMockMetrics {
    /// The glass circle in the middle of the bar, as in the references.
    static let circle: CGFloat = 64
    /// Ten inside it.
    static let creature: CGFloat = 52
    /// How far the capsule rides over the circle's bottom edge.
    static let labelOverlap: CGFloat = 12
    /// How far the badge rises into the navigation bar: the circle's middle on the bar's.
    static let lift: CGFloat = 54
}
