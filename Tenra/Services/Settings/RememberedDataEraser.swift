//
//  RememberedDataEraser.swift
//  Tenra
//
//  "Delete all data" (Settings › Data and backups) beyond the CoreData store: what Tenra keeps
//  about the person's money in UserDefaults and in files of its own. The payments the Wallet and
//  bank notification automations recorded, the merchants with their categories, brands, names and
//  logos, the cards with their accounts, the account each category is paid from, the merchants of
//  subscriptions, the order of the lists, Ten's messages on Home, the answers given in Analytics,
//  the searches, the reminders that name a payment, and the CSV files made for an export or an import.
//
//  What stays is what the dialog names (`alert.deleteAllData.message`): the backups, the app's
//  settings, Ten's wardrobe (TenWardrobeStore, with the moments already shown) and Tenra Pro with
//  the free plan's counts. A new store that keeps something about the person in UserDefaults or
//  in a file is erased here too; `RememberedDataEraserTests` pins that nothing is left behind.
//

import Foundation
import UserNotifications

@MainActor
struct RememberedDataEraser {
    private let defaults: UserDefaults
    private let captures: WalletCaptureStore
    private let cards: CardAccountMemory
    private let merchantCategories: MerchantCategoryMemory
    private let merchantGroups: MerchantGroupStore
    private let merchantLogos: MerchantLogoStore
    private let subscriptionMerchants: SubscriptionMerchantMemory
    private let learnedAccounts: VoiceLearningStore
    private let accountOrder: AccountOrderManager
    private let inbox: AssistantInbox
    private let dismissals: AttentionDismissals
    private let weekAnswers: WeekReviewAnswers
    /// The pictures the person chose as logos.
    private let logosDirectory: URL
    /// Where an export and an imported file's copy are kept.
    private let temporaryDirectory: URL

    /// The app's own stores; the tests pass theirs.
    init(
        defaults: UserDefaults = .standard,
        captures: WalletCaptureStore? = nil,
        cards: CardAccountMemory? = nil,
        merchantCategories: MerchantCategoryMemory? = nil,
        merchantGroups: MerchantGroupStore? = nil,
        merchantLogos: MerchantLogoStore? = nil,
        subscriptionMerchants: SubscriptionMerchantMemory? = nil,
        learnedAccounts: VoiceLearningStore? = nil,
        accountOrder: AccountOrderManager? = nil,
        inbox: AssistantInbox? = nil,
        dismissals: AttentionDismissals? = nil,
        weekAnswers: WeekReviewAnswers? = nil,
        logosDirectory: URL = UserLogoStore.directory,
        temporaryDirectory: URL = FileManager.default.temporaryDirectory
    ) {
        self.defaults = defaults
        self.captures = captures ?? .shared
        self.cards = cards ?? .shared
        self.merchantCategories = merchantCategories ?? .shared
        self.merchantGroups = merchantGroups ?? .shared
        self.merchantLogos = merchantLogos ?? .shared
        self.subscriptionMerchants = subscriptionMerchants ?? .shared
        self.learnedAccounts = learnedAccounts ?? .shared
        self.accountOrder = accountOrder ?? .shared
        self.inbox = inbox ?? .shared
        self.dismissals = dismissals ?? .shared
        self.weekAnswers = weekAnswers ?? .shared
        self.logosDirectory = logosDirectory
        self.temporaryDirectory = temporaryDirectory
    }

    /// Keys written by `@AppStorage` or by a type with no store of its own.
    static let looseKeys = [
        CategoryOrderManager.storageKey,
        SubscriptionCandidateDismissals.key,
        InsightSignalService.historyKey,
        StatementImportReminder.lastImportKey,
        SpendingReminder.lastRecordedKey,
        SpendingReminder.hookCategoryKey,
        SpendingReminder.hookDayKey,
        TenSavings.storageKey,
        "history.recentSearches",
        "linkPayments.recentSearches",
        "asset.saleIncome.dismissed",
        "assistant.notice.perked",
    ]

    func erase() {
        captures.reset()
        cards.reset()
        merchantCategories.reset()
        merchantGroups.reset()
        merchantLogos.reset()
        subscriptionMerchants.reset()
        learnedAccounts.reset()
        accountOrder.clearAllOrders()
        inbox.clear()
        dismissals.clear()
        weekAnswers.clear()
        Self.looseKeys.forEach(defaults.removeObject(forKey:))
        eraseFiles()
    }

    private func eraseFiles() {
        let files = FileManager.default
        try? files.removeItem(at: logosDirectory)
        let copies = (try? files.contentsOfDirectory(at: temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
        for file in copies where ["csv", "pdf"].contains(file.pathExtension.lowercased()) {
            try? files.removeItem(at: file)
        }
    }

    /// The notifications that name a subscription, a payment, a budget or a reminder the person
    /// asked Ten for; the trial's reminder stays, it is about Tenra Pro. The evening reminder,
    /// a setting, is scheduled again without the last record's category.
    static func eraseNotifications() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0 != TrialReminder.identifier }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        center.removeAllDeliveredNotifications()
        SpendingReminder.requestReschedule()
    }
}
