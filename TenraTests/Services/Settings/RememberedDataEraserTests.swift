//
//  RememberedDataEraserTests.swift
//  TenraTests
//
//  "Delete all data" leaves nothing of the person's: every store of its own that keeps something
//  about their money is filled here, erased, and its defaults come out empty, with the pictures
//  and the files of an export or an import. A new store that remembers something is added to
//  RememberedDataEraser and to `fill` below.
//

import Testing
import Foundation
@testable import Tenra

@MainActor
@Suite(.sharedProcessState)
struct RememberedDataEraserTests {

    /// A suite of defaults with the folders of one test, and every store on them.
    private struct Fixture {
        let suite = "reset.\(UUID().uuidString)"
        let defaults: UserDefaults
        let logos: URL
        let temporary: URL
        let captures: WalletCaptureStore
        let cards: CardAccountMemory
        let categories: MerchantCategoryMemory
        let groups: MerchantGroupStore
        let merchantLogos: MerchantLogoStore
        let subscriptions: SubscriptionMerchantMemory
        let learned: VoiceLearningStore
        let order: AccountOrderManager
        let inbox: AssistantInbox
        let dismissals: AttentionDismissals
        let weekAnswers: WeekReviewAnswers

        @MainActor
        init() throws {
            defaults = try #require(UserDefaults(suiteName: suite))
            let root = FileManager.default.temporaryDirectory.appending(path: suite)
            logos = root.appending(path: "logos")
            temporary = root.appending(path: "tmp")
            captures = WalletCaptureStore(defaults: defaults)
            cards = CardAccountMemory(defaults: defaults)
            categories = MerchantCategoryMemory(defaults: defaults)
            groups = MerchantGroupStore(defaults: defaults)
            merchantLogos = MerchantLogoStore(defaults: defaults)
            subscriptions = SubscriptionMerchantMemory(defaults: defaults)
            learned = VoiceLearningStore(defaults: defaults)
            order = AccountOrderManager(userDefaults: defaults)
            inbox = AssistantInbox(defaults: defaults)
            dismissals = AttentionDismissals(defaults: defaults)
            weekAnswers = WeekReviewAnswers(defaults: defaults)
            for folder in [logos, temporary] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
        }

        /// What is left in the suite.
        var left: [String: Any] { defaults.persistentDomain(forName: suite) ?? [:] }

        @MainActor
        var eraser: RememberedDataEraser {
            RememberedDataEraser(
                defaults: defaults, captures: captures, cards: cards, merchantCategories: categories,
                merchantGroups: groups, merchantLogos: merchantLogos, subscriptionMerchants: subscriptions,
                learnedAccounts: learned, accountOrder: order, inbox: inbox,
                dismissals: dismissals, weekAnswers: weekAnswers,
                logosDirectory: logos, temporaryDirectory: temporary
            )
        }

        /// Something in every store and every loose key.
        @MainActor
        func fill() throws {
            let payment = WalletPayment(
                id: "payment", amount: 3_500, currencyCode: "KZT", merchant: "STARBUCKS 12",
                card: "Gold Card", accountId: nil, date: Date()
            )
            captures.record(transactionId: "tx", payment: payment, guesses: [.category], accountId: "account")
            captures.enqueue(payment)
            captures.rememberOwnNames(["Aidana K."])
            cards.remember(accountId: "account", forCard: "Gold Card")
            categories.remember(categoryId: "cafe", forMerchant: "STARBUCKS 12")
            groups.merge(["STARBUCKS MEGA"], into: "STARBUCKS 12")
            groups.link(transactionIds: ["tx"], toMerchant: "STARBUCKS 12")
            merchantLogos.setCustomIcon(.sfSymbol("cup.and.saucer"), forMerchant: "STARBUCKS 12")
            merchantLogos.setCustomName("Coffee", forMerchant: "STARBUCKS 12")
            subscriptions.remember(seriesId: "netflix", forMerchant: "NETFLIX.COM")
            learned.recordSave(category: "Cafe", accountId: "account")
            order.setOrder(1, for: "account")
            inbox.markPosted("signal:cafe")
            dismissals.dismiss(AttentionItem(
                kind: .overLimit, subject: "Cafe", name: "Cafe", icon: nil, tint: nil, now: 120, before: 100,
                currency: "KZT", periodStart: nil,
                insight: Insight(
                    id: "limit", type: .budgetOverspend, title: "", subtitle: "",
                    metric: InsightMetric(value: 120, formattedValue: "", currency: "KZT", unit: nil),
                    trend: nil, severity: .critical, category: .budget, detailData: nil
                )
            ))
            weekAnswers.answer(
                WeekReview.Question(
                    transactionId: "tx", name: "STARBUCKS 12", categoryKey: "Cafe", merchant: "starbucks",
                    day: "2026-12-10", amount: 3_500, basis: .merchant, usual: 1_200, visits: []
                ),
                week: "2026-12-07", often: true
            )
            for key in RememberedDataEraser.looseKeys { defaults.set("something", forKey: key) }
            for file in ["transactions.csv", "statement.PDF"] {
                try Data("1".utf8).write(to: temporary.appending(path: file))
            }
            try Data("1".utf8).write(to: logos.appending(path: "photo.jpg"))
        }

        func remove() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: logos.deletingLastPathComponent())
        }
    }

    @Test("Erasing leaves nothing in the defaults, the logos' folder or the files made for an export")
    func erasesEverything() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.fill()
        // One key per store, two for the merchants' logos and names, and the loose ones: a store
        // that wrote nothing would make the check below pass for nothing.
        #expect(fixture.left.count == 12 + RememberedDataEraser.looseKeys.count)

        fixture.eraser.erase()

        #expect(fixture.left.isEmpty, "Left behind: \(fixture.left.keys.sorted())")
        #expect(!FileManager.default.fileExists(atPath: fixture.logos.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.temporary.path).isEmpty)
        // And in memory, which the open screens read.
        #expect(fixture.captures.capture(forTransactionId: "tx") == nil)
        #expect(fixture.captures.pending.isEmpty)
        #expect(fixture.captures.firstCaptureAt == nil)
        #expect(fixture.cards.cards.isEmpty)
        #expect(fixture.categories.merchants.isEmpty)
        #expect(fixture.groups.groups.isEmpty)
        #expect(fixture.groups.links.isEmpty)
        #expect(fixture.subscriptions.seriesId(forMerchant: "NETFLIX.COM") == nil)
        #expect(fixture.merchantLogos.customName(forDescription: "STARBUCKS 12") == nil)
    }

    @Test("What the dialog says stays: a setting, and a file that is not a statement")
    func keepsTheRest() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        fixture.defaults.set(true, forKey: SpendingReminder.enabledKey)
        let picture = fixture.temporary.appending(path: "share.png")
        try Data("1".utf8).write(to: picture)

        fixture.eraser.erase()

        #expect(fixture.defaults.bool(forKey: SpendingReminder.enabledKey))
        #expect(FileManager.default.fileExists(atPath: picture.path))
    }

    @Test("Deleting all data empties the store, then what was remembered and the notifications")
    func resetCoversBoth() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.fill()
        let records = "reset.records.\(UUID().uuidString)"
        let repository = UserDefaultsRepository(userDefaults: try #require(UserDefaults(suiteName: records)))
        defer { UserDefaults(suiteName: records)?.removePersistentDomain(forName: records) }
        let app = AppCoordinator(repository: repository)
        await app.initialize()
        await app.accountsViewModel.addAccount(
            name: "Kaspi Gold", initialBalance: 480_000, currency: "KZT", iconSource: .sfSymbol("creditcard")
        )
        app.categoriesViewModel.addCategory(CustomCategory(
            id: "cafe", name: "Cafe", iconSource: .sfSymbol("cup.and.saucer"), colorHex: "#FF9500", type: .expense
        ))
        let accountId = try #require(app.transactionStore.accounts.first?.id)
        _ = try await app.transactionStore.add(Transaction(
            id: "tx", date: DateFormatters.dateFormatter.string(from: Date()), description: "Starbucks",
            amount: 3_500, currency: "KZT", type: .expense, category: "Cafe", accountId: accountId
        ))
        #expect(!app.transactionStore.transactions.isEmpty)

        var notificationsErased = false
        let reset = DataResetCoordinator(
            transactionsViewModel: app.transactionsViewModel,
            accountsViewModel: app.accountsViewModel,
            categoriesViewModel: app.categoriesViewModel,
            transactionStore: app.transactionStore,
            depositsViewModel: app.depositsViewModel,
            eraser: fixture.eraser,
            eraseNotifications: { notificationsErased = true }
        )
        try await reset.resetAllData()

        #expect(app.transactionStore.transactions.isEmpty)
        #expect(app.transactionStore.accounts.isEmpty)
        #expect(!app.transactionStore.categories.contains { $0.id == "cafe" })
        #expect(fixture.left.isEmpty, "Left behind: \(fixture.left.keys.sorted())")
        #expect(notificationsErased)
    }
}
