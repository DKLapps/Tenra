//
//  ScreenshotDemoSeeder.swift
//  Tenra
//
//  DEBUG-only: seeds a deterministic, realistic dataset into the (wiped)
//  CoreData store for automated App Store screenshot capture. Runs from
//  `TenraApp.task` BEFORE `AppCoordinator` is constructed, so the normal
//  startup path loads the demo data exactly like real user data.
//
//  Localization: category names resolve through the app's own
//  `String(localized:)` (driven by `-AppleLanguages`); account names and
//  transaction descriptions come from the small per-language lexicon below —
//  they are user data in production, so they never touch Localizable.strings.
//
//  Balances: seeded `Account.balance` values are placeholders. AppCoordinator
//  runs the canonical full recalculation at the end of `initialize()` when
//  ScreenshotDemoMode is active, so displayed balances derive from the seeded
//  transactions via the one true `BalanceCalculationEngine` path.
//
//  Auto-capture (frames 20-21): some expenses are Apple Pay payments the Wallet
//  automation recorded, journaled in WalletCaptureStore as LogWalletPaymentIntent
//  does, with the merchant and card memories and the merchants' logos. Those live
//  in UserDefaults, outside the store, so they are wiped with it.
//

import Foundation

#if DEBUG

enum ScreenshotDemoSeeder {

    /// Wipes the store and seeds the demo dataset. Idempotent per launch —
    /// each capture run starts from the same state.
    static func seed() async {
        guard ScreenshotDemoMode.isActive else { return }

        try? CoreDataStack.shared.resetAllData()
        // What the Wallet automation journaled and learned, kept in UserDefaults: wiped too, so
        // every run starts from the same captures, memories and logos.
        WalletCaptureStore.shared.reset()
        MerchantCategoryMemory.shared.reset()
        CardAccountMemory.shared.reset()
        MerchantLogoStore.shared.reset()

        let dataset = ScreenshotDemoDataset(currency: ScreenshotDemoMode.currencyCode)
        let repository = CoreDataRepository()

        try? repository.saveAccountsSync(dataset.accounts)
        try? repository.saveCategoriesSync(dataset.categories)
        // The grid's order lives in UserDefaults (CategoryOrderManager), not the store: without
        // it Home sorted the categories by name, which put Kazakh's empty "Басқа" and "Білім"
        // first. The presets' order, as onboarding gives a real person.
        CategoryOrderManager.shared.saveOrders(from: dataset.categories)
        try? repository.saveTransactionsSync(dataset.transactions)

        // Recurring saves are fire-and-forget background tasks — poll until
        // they land so the coordinator's first load sees the subscriptions.
        repository.saveRecurringSeries(dataset.series)
        repository.saveRecurringOccurrences(dataset.occurrences)
        for _ in 0..<30 {
            let seriesCount = repository.loadRecurringSeries().count
            let occurrenceCount = repository.loadRecurringOccurrences().count
            if seriesCount >= dataset.series.count,
               occurrenceCount >= dataset.occurrences.count {
                break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }

        // Goals and debts (CoreData v15), and an empty inbox for Ten's notice on Home: the
        // subscription charged tomorrow posts it once the coordinator has loaded.
        let goals = GoalRepository()
        for goal in dataset.goals { await goals.save(goal) }
        let debts = DebtRepository()
        for debt in dataset.debts { await debts.save(debt) }
        // The apartment (CoreData v17), its rent among the transactions above.
        let assets = AssetRepository()
        for asset in dataset.assets { await assets.save(asset) }
        AssistantInbox.shared.clear()

        // The Apple Pay payments, as the Wallet automation leaves them (frames 20-21). With them
        // `WalletCaptureStore.hasEverCaptured` is true, as on a phone where auto-capture works.
        seedWalletCaptures(dataset)
    }

    /// What LogWalletPaymentIntent leaves behind: each payment journaled with what Tenra guessed
    /// (To review), the merchant and card the person confirmed earlier, and the logos
    /// MerchantLogoResolver finds for the merchants (recorded here, so no lookup races the
    /// capture).
    private static func seedWalletCaptures(_ dataset: ScreenshotDemoDataset) {
        for logo in dataset.merchantLogos {
            MerchantLogoStore.shared.record(.found(logo.key), merchant: logo.merchant)
        }
        for remembered in dataset.rememberedMerchants {
            MerchantCategoryMemory.shared.remember(categoryId: remembered.categoryId, forMerchant: remembered.merchant)
        }
        for remembered in dataset.rememberedCards {
            CardAccountMemory.shared.remember(accountId: remembered.accountId, forCard: remembered.card)
        }
        // Oldest first, each at its own moment: the journal's 90 days and its first capture
        // follow the payments, not the moment of seeding.
        for capture in dataset.captures.sorted(by: { $0.payment.date < $1.payment.date }) {
            WalletCaptureStore.shared.record(
                transactionId: capture.transactionId,
                payment: capture.payment,
                guesses: capture.guesses,
                now: capture.payment.date
            )
        }
    }
}

// MARK: - Dataset

struct ScreenshotDemoDataset {

    /// The day of the month the demo's salary comes ("Until payday" on Analytics runs to it).
    static let payday = 5

    let accounts: [Account]
    let categories: [CustomCategory]
    let transactions: [Transaction]
    let series: [RecurringSeries]
    let occurrences: [RecurringOccurrence]
    let goals: [SavingsGoal]
    let debts: [PersonalDebt]
    /// An apartment rented out: valued by hand and from listings, its rent an income category.
    let assets: [Asset]
    /// Apple Pay payments among `transactions`, as the Wallet automation journaled them.
    let captures: [ScreenshotDemoCapture]
    /// What the person confirmed before: a merchant's category, a card's account.
    let rememberedMerchants: [(merchant: String, categoryId: String)]
    let rememberedCards: [(card: String, accountId: String)]
    /// The logo key MerchantLogoResolver finds for each captured merchant.
    let merchantLogos: [(merchant: String, key: String)]

    init(currency: String) {
        var builder = Builder(currency: currency)
        builder.build()
        self.accounts = builder.accounts
        self.categories = builder.categories
        self.transactions = builder.transactions
        self.series = builder.series
        self.occurrences = builder.occurrences
        self.goals = builder.goals
        self.debts = builder.debts
        self.assets = builder.assets
        self.captures = builder.captures
        self.rememberedMerchants = builder.rememberedMerchants
        self.rememberedCards = builder.rememberedCards
        self.merchantLogos = builder.merchantLogos
    }

    // MARK: Builder

    private struct Builder {
        let currency: String
        let savingsCurrency: String
        let lexicon: ScreenshotDemoLexicon
        let calendar = Calendar.current
        var rng = DeterministicRandom(seed: 20260714)

        var accounts: [Account] = []
        var categories: [CustomCategory] = []
        var transactions: [Transaction] = []
        var series: [RecurringSeries] = []
        var occurrences: [RecurringOccurrence] = []
        var goals: [SavingsGoal] = []
        var debts: [PersonalDebt] = []
        var assets: [Asset] = []
        var captures: [ScreenshotDemoCapture] = []
        var rememberedMerchants: [(merchant: String, categoryId: String)] = []
        var rememberedCards: [(card: String, accountId: String)] = []
        var merchantLogos: [(merchant: String, key: String)] = []

        // Stable ids so re-runs produce identical data.
        let cardId = "demo-account-card"
        let cashId = "demo-account-cash"
        let savingsId = "demo-account-savings"
        let depositId = "demo-account-deposit"
        let loanId = "demo-account-loan"
        let apartmentId = "demo-asset-apartment"
        let rentIncomeCategoryId = "demo-category-rent-income"

        /// Wallet's "Card or Pass" texts: the card the automation knows (its account confirmed
        /// once), and one it has not seen, whose payment gets a guessed account.
        let knownCard = "Visa 4821"
        let newCard = "Mastercard 3307"

        init(currency: String) {
            self.currency = currency
            self.savingsCurrency = currency == "USD" ? "EUR" : "USD"
            self.lexicon = ScreenshotDemoLexicon.current()
        }

        // MARK: Amount helpers

        func local(_ eurBase: Double) -> Double {
            ScreenshotDemoCurrency.amount(eurBase, in: currency)
        }

        /// Subscription-style price: keeps the ".99" look for 2-decimal currencies.
        func subscriptionPrice(_ eurBase: Double) -> Double {
            let profile = ScreenshotDemoCurrency.profile(for: currency)
            let raw = eurBase * profile.perEUR
            if profile.decimals > 0 {
                return max(0.99, raw.rounded(.down) + 0.99)
            }
            return ScreenshotDemoCurrency.niceRound(raw, decimals: 0)
        }

        func dateString(daysAgo: Int) -> String {
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
            return DateFormatters.dateFormatter.string(from: date)
        }

        func dayOfMonth(daysAgo: Int) -> Int {
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
            return calendar.component(.day, from: date)
        }

        func createdAt(daysAgo: Int, hour: Int = 12) -> TimeInterval {
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
            let anchored = calendar.date(bySettingHour: hour, minute: 30, second: 0, of: date) ?? date
            return anchored.timeIntervalSince1970
        }

        func presetName(_ presetId: String) -> String {
            guard let preset = CategoryPreset.defaultExpense.first(where: { $0.id == presetId }) else {
                return presetId
            }
            return String(localized: String.LocalizationValue(preset.nameKey))
        }

        // MARK: Build

        mutating func build() {
            buildCategories()
            buildAccounts()
            buildTransactionHistory()
            buildSubscriptions()
            buildApplePay()
            buildPlans()
            buildApartment()
            buildSavingsTransfer()
        }

        /// An apartment bought about five years ago and rented out (the Threads video v-assets,
        /// Finances' assets card, net worth in Analytics): valued by hand two years ago and from
        /// listings this month, with the characteristics an estimate asks for; its rent an income
        /// category of its own, paid on the 1st for the last year (the tenant's year, longer than
        /// the history above, so the yield over 12 months is a whole year's).
        mutating func buildApartment() {
            let lines = ScreenshotDemoAssetLines.current()
            func rounded(_ eurBase: Double) -> Double {
                ScreenshotDemoCurrency.niceRound(local(eurBase), decimals: 0)
            }
            categories.append(CustomCategory(
                id: rentIncomeCategoryId,
                name: lines.rentIncome,
                iconSource: .sfSymbol("house.fill"),
                colorHex: "#0ea5e9",
                type: .income,
                order: 1
            ))
            let today = calendar.startOfDay(for: Date())
            let thisMonth = calendar.dateInterval(of: .month, for: today)?.start ?? today
            for back in 0..<12 {
                guard let day = calendar.date(byAdding: .month, value: -back, to: thisMonth),
                      let daysAgo = calendar.dateComponents([.day], from: day, to: today).day else { continue }
                addIncome(daysAgo: daysAgo, eurBase: 500, description: lines.apartment, category: lines.rentIncome)
            }

            // About 71 million tenge, 1.1 million a square metre: a two-room flat in Almaty.
            let value = rounded(120_000)
            let estimateNote = String(
                format: String(localized: "asset.estimate.note"),
                14,
                lines.listingSites.joined(separator: ", ")
            )
            assets = [Asset(
                id: apartmentId,
                name: lines.apartment,
                kind: .apartment,
                currency: currency,
                purchaseDate: calendar.startOfDay(for: date(daysAgo: 1_900)),
                purchasePrice: rounded(82_000),
                valuations: [
                    AssetValuation(id: "\(apartmentId)-1", date: calendar.startOfDay(for: date(daysAgo: 760)),
                                   value: rounded(101_000), source: .manual),
                    AssetValuation(id: "\(apartmentId)-2", date: calendar.startOfDay(for: date(daysAgo: 12)),
                                   value: value, source: .assistant, note: estimateNote,
                                   listings: AssetValuation.Listings(low: rounded(112_000), high: rounded(128_000),
                                                                     count: 14, sites: lines.listingSites)),
                ],
                incomeLink: AssetCategoryLink(categoryId: rentIncomeCategoryId),
                order: 0,
                createdAt: date(daysAgo: 400),
                attributes: AssetAttributes([
                    AssetAttributes.Field.areaM2.rawValue: .number(64),
                    AssetAttributes.Field.rooms.rawValue: .number(2),
                    AssetAttributes.Field.yearBuilt.rawValue: .number(2016),
                ])
            )]
        }

        /// "For today" in the locale's money (Analytics frame): what a day comes to.
        static let allowanceTargetEUR = 38.0

        /// What is left after the salary goes to the deposit, as a saver keeps it: one transfer
        /// from the card after the last salary, sized from the card's and the cash's balance
        /// (BalanceCalculationEngine, the app's own rule) so they hold about
        /// `allowanceTargetEUR` a day until the next salary, on any capture date. Without it
        /// three months of surplus sat on the card. Never below a small rest on the card.
        mutating func buildSavingsTransfer() {
            let engine = BalanceCalculationEngine()
            func balance(_ id: String) -> Double {
                guard let account = accounts.first(where: { $0.id == id }) else { return 0 }
                return engine.calculateBalance(account: AccountBalance.from(account), transactions: transactions)
            }
            let today = calendar.startOfDay(for: Date())
            guard let payday = DailyAllowance.nextPayday(ScreenshotDemoDataset.payday, after: today, calendar: calendar),
                  let daysLeft = calendar.dateComponents([.day], from: today, to: payday).day else { return }
            let card = balance(cardId)
            let everyday = card + balance(cashId)
            let target = local(Self.allowanceTargetEUR) * Double(max(daysLeft, 1))
            let amount = min(everyday - target, card - local(50))
            guard amount > 0 else { return }
            // The day after the salary, or the salary's own day when that is today.
            guard let daysAgo = (0...31).first(where: { [ScreenshotDemoDataset.payday, ScreenshotDemoDataset.payday + 1].contains(dayOfMonth(daysAgo: $0)) }) else { return }
            let rounded = ScreenshotDemoCurrency.niceRound(amount, decimals: 0)
            transactions.append(Transaction(
                id: "demo-tx-\(transactions.count)",
                date: dateString(daysAgo: daysAgo),
                description: lexicon.deposit,
                amount: rounded,
                currency: currency,
                type: .internalTransfer,
                category: TransactionType.transferCategoryName,
                accountId: cardId,
                targetAccountId: depositId,
                targetCurrency: currency,
                targetAmount: rounded,
                createdAt: createdAt(daysAgo: daysAgo, hour: 11)
            ))
        }

        /// Apple Pay payments the Wallet automation recorded (frames 20-21): coffee at Starbucks
        /// every few days, whose merchant screen frame 21 shows; and over the last days, places
        /// Tenra had not seen, whose category it guessed, and a payment from a card it did not
        /// know, whose account it guessed: frame 20's To review. Brands with a logo
        /// (tenra-assets, or the brand's site through logo.dev), the same in every language.
        mutating func buildApplePay() {
            // Its own sequence, so the amounts of the history above stay as they were.
            var random = DeterministicRandom(seed: 20261022)
            for daysAgo in stride(from: 89, through: 5, by: -4) {
                addApplePay("Starbucks", daysAgo: daysAgo, hour: 8 + daysAgo % 3,
                            eurBase: 4.2 + random.next(upTo: 2.6), presetId: "dining")
            }
            addApplePay("KFC", daysAgo: 1, hour: 13, eurBase: 11.5, presetId: "dining", guesses: [.category])
            addApplePay("Shell", daysAgo: 2, hour: 18, eurBase: 48, presetId: "transport", guesses: [.category])
            addApplePay("Starbucks", daysAgo: 3, hour: 8, eurBase: 5.6, presetId: "dining",
                        card: newCard, guesses: [.account])
            addApplePay("McDonald's", daysAgo: 4, hour: 20, eurBase: 9.4, presetId: "dining", guesses: [.category])
            // Zara's latest monthly purchase (the history above), the first one paid with Apple Pay.
            // Journaled rather than added: a fourth Zara charge would break the monthly run that
            // "Looks like a subscription" finds (SubscriptionCandidateDetector).
            if let zara = transactions
                .filter({ $0.description == "Zara" })
                .max(by: { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) }) {
                journal(zara, guesses: [.category])
            }

            rememberedMerchants = [(merchant: "Starbucks", categoryId: "demo-category-dining")]
            rememberedCards = [(card: knownCard, accountId: cardId)]
            // What MerchantLogoResolver.lookUp finds: tenra-assets files ("McDonald's" through its
            // knownBrands), Shell's site through knownBrands.
            merchantLogos = [
                (merchant: "Starbucks", key: "starbucks"),
                (merchant: "KFC", key: "kfc"),
                (merchant: "Zara", key: "zara"),
                (merchant: "McDonald's", key: "mcdonalds"),
                (merchant: "Shell", key: "shell.com")
            ]
        }

        /// Savings goals (one following the savings account, one with money put in by hand,
        /// one reached) and personal debts (a friend overdue, family with a date ahead).
        mutating func buildPlans() {
            func monthsAhead(_ months: Int) -> Date {
                calendar.startOfDay(for: calendar.date(byAdding: .month, value: months, to: Date()) ?? Date())
            }
            goals = [
                SavingsGoal(
                    id: "demo-goal-trip", name: lexicon.goalTrip, iconSource: .sfSymbol("airplane"),
                    targetAmount: ScreenshotDemoCurrency.amount(2500, in: savingsCurrency),
                    currency: savingsCurrency, deadline: monthsAhead(7), linkedAccountId: savingsId,
                    createdAt: date(daysAgo: 120), order: 0
                ),
                SavingsGoal(
                    id: "demo-goal-phone", name: lexicon.goalPhone, iconSource: .sfSymbol("iphone"),
                    targetAmount: local(1200), currency: currency, deadline: monthsAhead(4),
                    contributions: [
                        GoalContribution(id: "demo-goal-phone-1", amount: local(300), date: date(daysAgo: 60)),
                        GoalContribution(id: "demo-goal-phone-2", amount: local(250), date: date(daysAgo: 25)),
                    ],
                    createdAt: date(daysAgo: 70), order: 1
                ),
                SavingsGoal(
                    id: "demo-goal-bike", name: lexicon.goalBike, iconSource: .sfSymbol("bicycle"),
                    targetAmount: local(400), currency: currency,
                    contributions: [GoalContribution(id: "demo-goal-bike-1", amount: local(400), date: date(daysAgo: 30))],
                    createdAt: date(daysAgo: 90), reachedAt: date(daysAgo: 30), order: 2
                ),
            ]
            debts = [
                PersonalDebt(
                    id: "demo-debt-friend", direction: .owedToMe, person: lexicon.debtFriend,
                    amount: local(300), currency: currency, date: date(daysAgo: 45),
                    dueDate: calendar.startOfDay(for: date(daysAgo: 5)),
                    repayments: [DebtRepayment(id: "demo-debt-friend-1", amount: local(100), date: date(daysAgo: 20))]
                ),
                PersonalDebt(
                    id: "demo-debt-family", direction: .iOwe, person: lexicon.debtFamily,
                    amount: local(500), currency: currency, date: date(daysAgo: 20),
                    dueDate: calendar.startOfDay(for: date(daysAgo: -25))
                ),
            ]
        }

        mutating func buildCategories() {
            // EUR-base monthly budgets by preset id; scaled into the demo currency.
            let budgets: [String: Double] = [
                "groceries": 500, "dining": 250, "transport": 150,
                "entertainment": 120, "clothing": 150, "utilities": 200,
                "housing": 900, "health": 100
            ]
            categories = CategoryPreset.defaultExpense.enumerated().map { index, preset in
                var category = CustomCategory(
                    id: "demo-category-\(preset.id)",
                    name: String(localized: String.LocalizationValue(preset.nameKey)),
                    iconSource: preset.iconSource,
                    colorHex: preset.colorHex,
                    type: preset.type,
                    order: index
                )
                if let budget = budgets[preset.id] {
                    category.budgetAmount = local(budget)
                    category.budgetPeriod = .monthly
                    category.budgetResetDay = 1
                    category.budgetStartDate = calendar.date(byAdding: .month, value: -6, to: Date())
                }
                return category
            }
            categories.append(CustomCategory(
                id: "demo-category-salary",
                name: lexicon.salary,
                iconSource: .sfSymbol("banknote.fill"),
                colorHex: "#10b981",
                type: .income,
                order: 0
            ))
        }

        mutating func buildAccounts() {
            let profile = ScreenshotDemoCurrency.profile(for: currency)
            let today = DateFormatters.dateFormatter.string(from: Date())
            _ = today

            let depositStart = dateString(daysAgo: 98)
            let depositInfo = DepositInfo(
                bankName: lexicon.bank,
                initialPrincipal: Decimal(local(3000)),
                capitalizationEnabled: true,
                interestRateAnnual: Decimal(profile.depositRatePercent),
                interestPostingDay: 1,
                lastInterestCalculationDate: depositStart,
                lastInterestPostingMonth: monthStartString(daysAgo: 98),
                startDate: depositStart
            )

            let loanStart = monthStartString(daysAgo: 240)
            var loanInfo = LoanInfo(
                bankName: lexicon.bank,
                loanType: .annuity,
                originalPrincipal: Decimal(local(6000)),
                remainingPrincipal: Decimal(local(4200)),
                interestRateAnnual: Decimal(profile.loanRatePercent),
                termMonths: 24,
                startDate: loanStart,
                paymentDay: 15,
                paymentsMade: 8,
                lastPaymentDate: lastDateString(withDayOfMonth: 15)
            )
            // The interest the payments made took, as the schedule splits them: the loan's
            // "Interest paid" read 0 after eight payments.
            loanInfo.totalInterestPaid = LoanPaymentService.generateAmortizationSchedule(loanInfo: loanInfo)
                .prefix(loanInfo.paymentsMade)
                .reduce(Decimal(0)) { $0 + $1.interest }

            accounts = [
                Account(
                    id: cardId, name: lexicon.card, currency: currency,
                    iconSource: .sfSymbol("creditcard.fill"),
                    createdDate: date(daysAgo: 400),
                    initialBalance: local(1200), order: 0
                ),
                Account(
                    id: cashId, name: lexicon.cash, currency: currency,
                    iconSource: .sfSymbol("banknote"),
                    createdDate: date(daysAgo: 400),
                    initialBalance: local(150), order: 1
                ),
                Account(
                    id: savingsId,
                    name: lexicon.savings.replacingOccurrences(of: "USD", with: savingsCurrency),
                    currency: savingsCurrency,
                    iconSource: .sfSymbol("dollarsign.circle.fill"),
                    createdDate: date(daysAgo: 300),
                    initialBalance: ScreenshotDemoCurrency.amount(800, in: savingsCurrency),
                    order: 2,
                    // Savings, not money to spend: out of the total balance, so "For today"
                    // (DailyAllowance, everyday accounts only) counts the card and the cash.
                    includeInBalance: false
                ),
                Account(
                    id: depositId, name: lexicon.deposit, currency: currency,
                    iconSource: .sfSymbol("percent"),
                    depositInfo: depositInfo,
                    createdDate: date(daysAgo: 98),
                    initialBalance: local(3000), order: 3
                ),
                Account(
                    id: loanId, name: lexicon.loan, currency: currency,
                    iconSource: .sfSymbol("building.columns.fill"),
                    loanInfo: loanInfo,
                    createdDate: date(daysAgo: 240),
                    initialBalance: 0, order: 4
                )
            ]
        }

        mutating func buildTransactionHistory() {
            let monthlyLoanPayment = (accounts.first { $0.id == loanId }?.loanInfo?.monthlyPayment)
                .map { NSDecimalNumber(decimal: $0).doubleValue } ?? local(280)
            let lastMonth = calendar.date(byAdding: .month, value: -1, to: Date()) ?? Date()

            for daysAgo in stride(from: 95, through: 0, by: -1) {
                let dom = dayOfMonth(daysAgo: daysAgo)

                switch dom {
                case ScreenshotDemoDataset.payday:
                    addIncome(daysAgo: daysAgo, eurBase: 2800, description: lexicon.salary, category: lexicon.salary)
                case 3:
                    addExpense(daysAgo: daysAgo, eurBase: 850, description: lexicon.rent, presetId: "housing")
                case 10:
                    addExpense(daysAgo: daysAgo, eurBase: 120, description: lexicon.utilities, presetId: "utilities")
                case 12:
                    addExpense(daysAgo: daysAgo, eurBase: 80, description: "Zara", presetId: "clothing")
                case 15:
                    // The payment to the cent, as the bank takes it: a rounded one left a few
                    // units unpaid, so the month read "Not paid" (frame 12, the Threads videos).
                    addLoanPayment(daysAgo: daysAgo, amount: (monthlyLoanPayment * 100).rounded() / 100)
                case 8:
                    // About what the cash coffee takes in a month, so the wallet does not pile up.
                    addTransfer(daysAgo: daysAgo, eurBase: 60, targetId: cashId,
                                targetCurrency: currency, description: lexicon.cash)
                case 20:
                    addTransfer(daysAgo: daysAgo, eurBase: 220, targetId: savingsId,
                                targetCurrency: savingsCurrency, description: lexicon.savingsTransfer)
                case 17 where calendar.isDate(date(daysAgo: daysAgo), equalTo: lastMonth, toGranularity: .month):
                    // Last month's one bigger expense (travel has no budget to break): this month's line on Analytics parts from it.
                    addExpense(daysAgo: daysAgo, eurBase: 180, description: "Airbnb", presetId: "travel")
                case 22:
                    addExpense(daysAgo: daysAgo, eurBase: 25, description: lexicon.pharmacy, presetId: "health")
                case 27:
                    addExpense(daysAgo: daysAgo, eurBase: 18, description: lexicon.cinema, presetId: "entertainment")
                default:
                    break
                }


                if daysAgo % 3 == 0 {
                    addExpense(daysAgo: daysAgo, eurBase: 18 + rng.next(upTo: 40),
                               description: lexicon.supermarket, presetId: "groceries")
                }
                if daysAgo % 7 == 2 {
                    addExpense(daysAgo: daysAgo, eurBase: 12 + rng.next(upTo: 14),
                               description: lexicon.lunch, presetId: "dining")
                }
                if daysAgo % 7 == 1 || daysAgo % 7 == 4 {
                    addExpense(daysAgo: daysAgo, eurBase: 3.5 + rng.next(upTo: 3),
                               description: lexicon.coffee, presetId: "dining", fromCash: true)
                }
                if daysAgo % 9 == 0 {
                    addExpense(daysAgo: daysAgo, eurBase: 8 + rng.next(upTo: 12),
                               description: lexicon.taxi, presetId: "transport")
                }
                if daysAgo % 14 == 4 {
                    addExpense(daysAgo: daysAgo, eurBase: 16 + rng.next(upTo: 10),
                               description: lexicon.delivery, presetId: "dining")
                }
                if daysAgo % 14 == 6 {
                    addExpense(daysAgo: daysAgo, eurBase: 22 + rng.next(upTo: 18),
                               description: lexicon.gym, presetId: "services")
                }
            }
        }

        mutating func buildSubscriptions() {
            let subscriptionCategory = presetName("subscriptions")
            // iCloud+ is charged tomorrow: Ten writes about it on Home ("Ten writes").
            let subs: [(name: String, brand: String, eurPrice: Double, chargeDay: Int)] = [
                ("Netflix", "netflix", 12.99, 6),
                ("Spotify", "spotify", 5.99, 14),
                ("YouTube Premium", "youtube", 6.99, 24),
                ("iCloud+", "icloud", 2.99, dayOfMonth(daysAgo: -1))
            ]

            for sub in subs {
                let price = subscriptionPrice(sub.eurPrice)
                var chargeDaysAgo: [Int] = []
                for daysAgo in stride(from: 95, through: 0, by: -1)
                where dayOfMonth(daysAgo: daysAgo) == sub.chargeDay {
                    chargeDaysAgo.append(daysAgo)
                }
                guard let firstCharge = chargeDaysAgo.first, let lastCharge = chargeDaysAgo.last else { continue }

                let seriesId = "demo-series-\(sub.brand)"
                series.append(RecurringSeries(
                    id: seriesId,
                    amount: Decimal(price),
                    currency: currency,
                    category: subscriptionCategory,
                    description: sub.name,
                    accountId: cardId,
                    frequency: .monthly,
                    startDate: dateString(daysAgo: firstCharge),
                    lastGeneratedDate: dateString(daysAgo: lastCharge),
                    kind: .subscription,
                    iconSource: .brandService(sub.brand),
                    reminderOffsets: [1, 3],
                    status: .active
                ))

                for (index, daysAgo) in chargeDaysAgo.enumerated() {
                    let txId = "demo-tx-\(sub.brand)-\(index)"
                    transactions.append(Transaction(
                        id: txId,
                        date: dateString(daysAgo: daysAgo),
                        description: sub.name,
                        amount: price,
                        currency: currency,
                        type: .expense,
                        category: subscriptionCategory,
                        accountId: cardId,
                        recurringSeriesId: seriesId,
                        recurringOccurrenceId: "demo-occ-\(sub.brand)-\(index)",
                        createdAt: createdAt(daysAgo: daysAgo, hour: 9)
                    ))
                    occurrences.append(RecurringOccurrence(
                        id: "demo-occ-\(sub.brand)-\(index)",
                        seriesId: seriesId,
                        occurrenceDate: dateString(daysAgo: daysAgo),
                        transactionId: txId
                    ))
                }
            }
        }

        // MARK: Transaction helpers

        mutating func addIncome(daysAgo: Int, eurBase: Double, description: String, category: String) {
            transactions.append(Transaction(
                id: "demo-tx-\(transactions.count)",
                date: dateString(daysAgo: daysAgo),
                description: description,
                amount: local(eurBase),
                currency: currency,
                type: .income,
                category: category,
                accountId: cardId,
                createdAt: createdAt(daysAgo: daysAgo, hour: 10)
            ))
        }

        mutating func addExpense(daysAgo: Int, eurBase: Double, description: String,
                                 presetId: String, fromCash: Bool = false) {
            transactions.append(Transaction(
                id: "demo-tx-\(transactions.count)",
                date: dateString(daysAgo: daysAgo),
                description: description,
                amount: local(eurBase),
                currency: currency,
                type: .expense,
                category: presetName(presetId),
                accountId: fromCash ? cashId : cardId,
                createdAt: createdAt(daysAgo: daysAgo, hour: 13 + transactions.count % 6)
            ))
        }

        /// An expense on the card as LogWalletPaymentIntent saves it (the merchant as Wallet
        /// writes it is the description), journaled with what Tenra had to guess.
        mutating func addApplePay(_ merchant: String, daysAgo: Int, hour: Int, eurBase: Double,
                                  presetId: String, card: String? = nil,
                                  guesses: Set<WalletCaptureStore.Guess> = []) {
            let transaction = Transaction(
                id: "demo-tx-applepay-\(captures.count)",
                date: dateString(daysAgo: daysAgo),
                description: merchant,
                amount: local(eurBase),
                currency: currency,
                type: .expense,
                category: presetName(presetId),
                accountId: cardId,
                createdAt: createdAt(daysAgo: daysAgo, hour: hour)
            )
            transactions.append(transaction)
            journal(transaction, card: card, guesses: guesses)
        }

        /// The capture LogWalletPaymentIntent journals for a saved payment: the payment as Wallet
        /// sent it (merchant, card, the moment of the tap) and what Tenra guessed.
        mutating func journal(_ transaction: Transaction, card: String? = nil,
                              guesses: Set<WalletCaptureStore.Guess>) {
            captures.append(ScreenshotDemoCapture(
                transactionId: transaction.id,
                payment: WalletPayment(
                    id: "demo-applepay-\(captures.count)",
                    amount: transaction.amount,
                    currencyCode: transaction.currency,
                    merchant: transaction.description,
                    card: card ?? knownCard,
                    accountId: nil,
                    date: Date(timeIntervalSince1970: transaction.createdAt)
                ),
                guesses: guesses
            ))
        }

        mutating func addTransfer(daysAgo: Int, eurBase: Double, targetId: String,
                                  targetCurrency: String, description: String) {
            let sourceAmount = local(eurBase)
            let targetAmount = targetCurrency == currency
                ? sourceAmount
                : ScreenshotDemoCurrency.amount(eurBase, in: targetCurrency)
            transactions.append(Transaction(
                id: "demo-tx-\(transactions.count)",
                date: dateString(daysAgo: daysAgo),
                description: description,
                amount: sourceAmount,
                currency: currency,
                type: .internalTransfer,
                category: TransactionType.transferCategoryName,
                accountId: cardId,
                targetAccountId: targetId,
                targetCurrency: targetCurrency,
                targetAmount: targetAmount,
                createdAt: createdAt(daysAgo: daysAgo, hour: 11)
            ))
        }

        mutating func addLoanPayment(daysAgo: Int, amount: Double) {
            transactions.append(Transaction(
                id: "demo-tx-\(transactions.count)",
                date: dateString(daysAgo: daysAgo),
                description: lexicon.loan,
                amount: amount,
                currency: currency,
                type: .loanPayment,
                category: TransactionType.loanPaymentCategoryName,
                accountId: cardId,
                targetAccountId: loanId,
                targetCurrency: currency,
                targetAmount: amount,
                createdAt: createdAt(daysAgo: daysAgo, hour: 16)
            ))
        }

        // MARK: Date helpers

        func date(daysAgo: Int) -> Date {
            calendar.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        }

        func monthStartString(daysAgo: Int) -> String {
            let base = date(daysAgo: daysAgo)
            let components = calendar.dateComponents([.year, .month], from: base)
            let start = calendar.date(from: components) ?? base
            return DateFormatters.dateFormatter.string(from: start)
        }

        func lastDateString(withDayOfMonth target: Int) -> String {
            for daysAgo in 0...40 where dayOfMonth(daysAgo: daysAgo) == target {
                return dateString(daysAgo: daysAgo)
            }
            return dateString(daysAgo: 30)
        }
    }
}

// MARK: - Apple Pay captures

/// One Apple Pay payment as LogWalletPaymentIntent journals it (`WalletCaptureStore.record`):
/// the saved transaction, the payment as Wallet sent it, and what Tenra guessed.
struct ScreenshotDemoCapture {
    let transactionId: String
    let payment: WalletPayment
    let guesses: Set<WalletCaptureStore.Guess>
}

// MARK: - Deterministic randomness

/// Tiny LCG so amounts vary realistically but identically across runs.
struct DeterministicRandom {
    private var state: UInt64
    init(seed: UInt64) { self.state = seed }

    mutating func next(upTo range: Double) -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        let unit = Double((state >> 33) & 0xFFFF_FFFF) / Double(UInt32.max)
        return unit * range
    }
}

// MARK: - Lexicon

/// Account names and transaction descriptions per UI language. These are user
/// data in production (never localized via Localizable.strings), so the demo
/// carries its own small table. Brand names stay global; per-market brands
/// follow docs/archive/localization-2026-07/<lang>.md. No RU-market brands for uk (see uk.md §1).
struct ScreenshotDemoLexicon {
    let card: String
    let cash: String
    let savings: String
    let deposit: String
    let loan: String
    let bank: String
    let salary: String
    let rent: String
    let utilities: String
    let pharmacy: String
    let cinema: String
    let lunch: String
    let coffee: String
    let supermarket: String
    let taxi: String
    let delivery: String
    let gym: String
    let savingsTransfer: String
    /// Shown as the "recognized" phrase on the demo Voice screen.
    let voiceDemoPhrase: String
    /// Ten's sentence over its cards in the demo chat (ScreenshotDemoTransport).
    let tenReply: String
    /// Savings goals: one following the savings account, one with money put in by hand, one
    /// reached.
    let goalTrip: String
    let goalPhone: String
    let goalBike: String
    /// Personal debts: a friend who owes money (overdue), family the person owes.
    let debtFriend: String
    let debtFamily: String

    static func current() -> ScreenshotDemoLexicon {
        let preferred = Locale.preferredLanguages.first ?? "en"
        let language = String(preferred.prefix(2)).lowercased()
        let isMX = preferred.lowercased().hasPrefix("es-mx")
        let isCA = preferred.lowercased().hasPrefix("fr-ca")

        switch language {
        case "de":
            return .init(card: "Karte", cash: "Bargeld", savings: "Sparen USD", deposit: "Festgeld",
                         loan: "Kredit", bank: "Bank", salary: "Gehalt", rent: "Miete",
                         utilities: "Nebenkosten", pharmacy: "Apotheke", cinema: "Kino",
                         lunch: "Mittagessen", coffee: "Kaffee", supermarket: "REWE",
                         taxi: "Uber", delivery: "Lieferando", gym: "Fitnessstudio",
                         savingsTransfer: "Sparen",
                         voiceDemoPhrase: "12 Euro für Mittagessen ausgegeben",
                         tenReply: "So haben Sie diesen Monat Ihr Geld ausgegeben, nach Kategorien.",
                         goalTrip: "Urlaub", goalPhone: "Neues Handy", goalBike: "Fahrrad",
                         debtFriend: "Lukas", debtFamily: "Mama")
        case "es" where isMX:
            return .init(card: "Tarjeta", cash: "Efectivo", savings: "Ahorro USD", deposit: "Depósito",
                         loan: "Préstamo", bank: "Banco", salary: "Sueldo", rent: "Renta",
                         utilities: "Servicios", pharmacy: "Farmacia", cinema: "Cine",
                         lunch: "Comida", coffee: "Café", supermarket: "Soriana",
                         taxi: "DiDi", delivery: "Rappi", gym: "Gimnasio",
                         savingsTransfer: "Ahorro",
                         voiceDemoPhrase: "Gasté 200 pesos en el supermercado",
                         tenReply: "Así se repartió tu dinero este mes, por categorías.",
                         goalTrip: "Vacaciones", goalPhone: "Celular nuevo", goalBike: "Bici",
                         debtFriend: "Diego", debtFamily: "Mamá")
        case "es":
            return .init(card: "Tarjeta", cash: "Efectivo", savings: "Ahorro USD", deposit: "Depósito",
                         loan: "Préstamo", bank: "Banco", salary: "Nómina", rent: "Alquiler",
                         utilities: "Suministros", pharmacy: "Farmacia", cinema: "Cine",
                         lunch: "Almuerzo", coffee: "Café", supermarket: "Mercadona",
                         taxi: "Uber", delivery: "Glovo", gym: "Gimnasio",
                         savingsTransfer: "Ahorro",
                         voiceDemoPhrase: "Gasté 12 euros en el supermercado",
                         tenReply: "Así se repartió tu dinero este mes, por categorías.",
                         goalTrip: "Vacaciones", goalPhone: "Móvil nuevo", goalBike: "Bici",
                         debtFriend: "Javier", debtFamily: "Mamá")
        case "fr":
            return .init(card: "Carte", cash: "Espèces", savings: "Épargne USD", deposit: "Livret",
                         loan: "Crédit", bank: "Banque", salary: "Salaire", rent: "Loyer",
                         utilities: "Charges", pharmacy: "Pharmacie", cinema: "Cinéma",
                         lunch: "Déjeuner", coffee: "Café", supermarket: "Carrefour",
                         taxi: "Uber", delivery: "Uber Eats", gym: "Salle de sport",
                         savingsTransfer: "Épargne",
                         voiceDemoPhrase: isCA ? "12 dollars d'épicerie hier" : "12 euros de courses hier",
                         tenReply: "Voici où est parti votre argent ce mois-ci, par catégorie.",
                         goalTrip: "Vacances", goalPhone: "Nouveau téléphone", goalBike: "Vélo",
                         debtFriend: "Julien", debtFamily: "Maman")
        case "tr":
            return .init(card: "Kart", cash: "Nakit", savings: "Birikim USD", deposit: "Mevduat",
                         loan: "Kredi", bank: "Banka", salary: "Maaş", rent: "Kira",
                         utilities: "Faturalar", pharmacy: "Eczane", cinema: "Sinema",
                         lunch: "Öğle yemeği", coffee: "Kahve", supermarket: "Migros",
                         taxi: "Taksi", delivery: "Yemeksepeti", gym: "Spor salonu",
                         savingsTransfer: "Birikim",
                         voiceDemoPhrase: "Markete 450 lira harcadım",
                         tenReply: "Bu ay paran kategorilere göre böyle dağıldı.",
                         goalTrip: "Tatil", goalPhone: "Yeni telefon", goalBike: "Bisiklet",
                         debtFriend: "Emre", debtFamily: "Annem")
        case "pt":
            return .init(card: "Cartão", cash: "Dinheiro", savings: "Poupança USD", deposit: "CDB",
                         loan: "Empréstimo", bank: "Banco", salary: "Salário", rent: "Aluguel",
                         utilities: "Contas", pharmacy: "Farmácia", cinema: "Cinema",
                         lunch: "Almoço", coffee: "Café", supermarket: "Supermercado",
                         taxi: "99", delivery: "iFood", gym: "Academia",
                         savingsTransfer: "Poupança",
                         voiceDemoPhrase: "Gastei 50 reais no mercado",
                         tenReply: "Veja para onde foi seu dinheiro este mês, por categoria.",
                         goalTrip: "Viagem", goalPhone: "Celular novo", goalBike: "Bicicleta",
                         debtFriend: "Lucas", debtFamily: "Mãe")
        case "it":
            return .init(card: "Carta", cash: "Contanti", savings: "Risparmi USD", deposit: "Deposito",
                         loan: "Prestito", bank: "Banca", salary: "Stipendio", rent: "Affitto",
                         utilities: "Bollette", pharmacy: "Farmacia", cinema: "Cinema",
                         lunch: "Pranzo", coffee: "Caffè", supermarket: "Esselunga",
                         taxi: "Taxi", delivery: "Just Eat", gym: "Palestra",
                         savingsTransfer: "Risparmi",
                         voiceDemoPhrase: "15 euro di benzina",
                         tenReply: "Ecco dove sono andati i tuoi soldi questo mese, per categoria.",
                         goalTrip: "Vacanza", goalPhone: "Telefono nuovo", goalBike: "Bici",
                         debtFriend: "Marco", debtFamily: "Mamma")
        case "uk":
            return .init(card: "Картка", cash: "Готівка", savings: "Заощадження USD", deposit: "Депозит",
                         loan: "Кредит", bank: "Банк", salary: "Зарплата", rent: "Оренда",
                         utilities: "Комуналка", pharmacy: "Аптека", cinema: "Кіно",
                         lunch: "Обід", coffee: "Кава", supermarket: "Сільпо",
                         taxi: "Uklon", delivery: "Glovo", gym: "Спортзал",
                         savingsTransfer: "Заощадження",
                         voiceDemoPhrase: "Витратив 250 гривень на продукти",
                         tenReply: "Ось куди пішли гроші цього місяця, за категоріями.",
                         goalTrip: "Відпустка", goalPhone: "Новий телефон", goalBike: "Велосипед",
                         debtFriend: "Олег", debtFamily: "Мама")
        case "ja":
            return .init(card: "カード", cash: "現金", savings: "外貨預金 USD", deposit: "定期預金",
                         loan: "ローン", bank: "銀行", salary: "給料", rent: "家賃",
                         utilities: "光熱費", pharmacy: "薬局", cinema: "映画",
                         lunch: "ランチ", coffee: "コーヒー", supermarket: "スーパー",
                         taxi: "タクシー", delivery: "Uber Eats", gym: "ジム",
                         savingsTransfer: "貯金",
                         voiceDemoPhrase: "コンビニで500円使った",
                         tenReply: "今月のお金の使い道を、カテゴリ別にまとめました。",
                         goalTrip: "旅行", goalPhone: "新しいスマホ", goalBike: "自転車",
                         debtFriend: "健太", debtFamily: "母")
        case "ko":
            return .init(card: "카드", cash: "현금", savings: "외화예금 USD", deposit: "예금",
                         loan: "대출", bank: "은행", salary: "월급", rent: "월세",
                         utilities: "공과금", pharmacy: "약국", cinema: "영화",
                         lunch: "점심", coffee: "커피", supermarket: "이마트",
                         taxi: "택시", delivery: "배달의민족", gym: "헬스장",
                         savingsTransfer: "저축",
                         voiceDemoPhrase: "점심 12,000원 썼어",
                         tenReply: "이번 달 돈이 어디에 쓰였는지 카테고리별로 정리했어요.",
                         goalTrip: "여행", goalPhone: "새 휴대폰", goalBike: "자전거",
                         debtFriend: "민준", debtFamily: "엄마")
        case "ru":
            return .init(card: "Карта", cash: "Наличные", savings: "Накопления USD", deposit: "Депозит",
                         loan: "Кредит", bank: "Банк", salary: "Зарплата", rent: "Аренда",
                         utilities: "Коммуналка", pharmacy: "Аптека", cinema: "Кино",
                         lunch: "Обед", coffee: "Кофе", supermarket: "Супермаркет",
                         taxi: "Такси", delivery: "Доставка", gym: "Спортзал",
                         savingsTransfer: "Накопления",
                         voiceDemoPhrase: "Потратил 5000 тенге на продукты",
                         tenReply: "Вот куда ушли деньги в этом месяце, по категориям.",
                         goalTrip: "Отпуск", goalPhone: "Новый телефон", goalBike: "Велосипед",
                         debtFriend: "Асхат", debtFamily: "Мама")
        case "kk":
            // The Kazakh set en-GB shows on the App Store (decision D9). The voice phrase names
            // "такси", a word the voice parser knows from Russian, so frame 14 drafts it to
            // Transport on the phone (AgentFastPath); Kazakh keywords are not in the parser yet.
            return .init(card: "Карта", cash: "Қолма-қол", savings: "Жинақ USD", deposit: "Депозит",
                         loan: "Несие", bank: "Банк", salary: "Жалақы", rent: "Пәтерақы",
                         utilities: "Коммуналдық төлем", pharmacy: "Дәріхана", cinema: "Кино",
                         lunch: "Түскі ас", coffee: "Кофе", supermarket: "Magnum",
                         taxi: "Такси", delivery: "Жеткізу", gym: "Фитнес",
                         savingsTransfer: "Жинақ",
                         voiceDemoPhrase: "Таксиге 2500 теңге жұмсадым",
                         tenReply: "Осы айда ақшаңыз санаттар бойынша осылай жұмсалды.",
                         goalTrip: "Демалыс", goalPhone: "Жаңа телефон", goalBike: "Велосипед",
                         debtFriend: "Асхат", debtFamily: "Анам")
        default:
            return .init(card: "Card", cash: "Cash", savings: "Savings USD", deposit: "Deposit",
                         loan: "Loan", bank: "Bank", salary: "Salary", rent: "Rent",
                         utilities: "Utilities", pharmacy: "Pharmacy", cinema: "Cinema",
                         lunch: "Lunch", coffee: "Coffee", supermarket: "Whole Foods",
                         taxi: "Uber", delivery: "DoorDash", gym: "Gym",
                         savingsTransfer: "Savings",
                         voiceDemoPhrase: "Spent 12 dollars on lunch",
                         tenReply: "Here is where your money went this month, by category.",
                         goalTrip: "Vacation", goalPhone: "New phone", goalBike: "Bike",
                         debtFriend: "Alex", debtFamily: "Mom")
        }
    }
}

/// The apartment's words per UI language (user data, like the lexicon): its name, the income
/// category its rent goes to, and the listings site of the market the estimate searched.
struct ScreenshotDemoAssetLines {
    let apartment: String
    let rentIncome: String
    let listingSites: [String]

    static func current() -> ScreenshotDemoAssetLines {
        let preferred = (Locale.preferredLanguages.first ?? "en").lowercased()
        switch String(preferred.prefix(2)) {
        case "de": return .init(apartment: "Wohnung", rentIncome: "Mieteinnahmen", listingSites: ["immobilienscout24.de"])
        case "es" where preferred.hasPrefix("es-mx"):
            return .init(apartment: "Departamento", rentIncome: "Renta cobrada", listingSites: ["inmuebles24.com"])
        case "es": return .init(apartment: "Piso", rentIncome: "Alquiler cobrado", listingSites: ["idealista.com"])
        case "fr" where preferred.hasPrefix("fr-ca"):
            return .init(apartment: "Condo", rentIncome: "Loyers perçus", listingSites: ["centris.ca"])
        case "fr": return .init(apartment: "Appartement", rentIncome: "Loyers perçus", listingSites: ["seloger.com"])
        case "tr": return .init(apartment: "Daire", rentIncome: "Kira geliri", listingSites: ["sahibinden.com"])
        case "pt": return .init(apartment: "Apartamento", rentIncome: "Aluguel recebido", listingSites: ["zapimoveis.com.br"])
        case "it": return .init(apartment: "Appartamento", rentIncome: "Affitti incassati", listingSites: ["immobiliare.it"])
        case "uk": return .init(apartment: "Квартира", rentIncome: "Здача квартири", listingSites: ["dom.ria.com"])
        case "ja": return .init(apartment: "マンション", rentIncome: "家賃収入", listingSites: ["suumo.jp"])
        case "ko": return .init(apartment: "아파트", rentIncome: "임대 수입", listingSites: ["zigbang.com"])
        case "ru": return .init(apartment: "Квартира", rentIncome: "Сдача квартиры", listingSites: ["krisha.kz"])
        case "kk": return .init(apartment: "Пәтер", rentIncome: "Пәтерді жалға беру", listingSites: ["krisha.kz"])
        default: return .init(apartment: "Apartment", rentIncome: "Rental income", listingSites: ["zillow.com"])
        }
    }
}

#endif
