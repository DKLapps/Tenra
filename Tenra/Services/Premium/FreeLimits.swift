//
//  FreeLimits.swift
//  Tenra
//
//  What the free plan holds (owner's decision, 2026-12-29): every section is open, and Tenra Pro
//  lifts how many. A limit is about adding: what is already kept above it stays and works.
//  The rules are pure; `FreeUsageStore` keeps in the Keychain what cannot be counted from the
//  data (voice records this month, files imported), so a reinstall does not reset it.
//  See docs/domains/premium.md, "Free limits".
//

import Foundation

/// Something the free plan holds a few of.
nonisolated enum FreeLimit: String, CaseIterable, Sendable {
    /// Regular accounts, without deposits and loans.
    case accounts
    case deposits
    /// Loans and installment plans still being paid; a paid off one takes no place.
    case loans
    /// Personal debts still open, both ways; a settled one takes no place.
    case debts
    /// Assets still held; a sold one takes no place.
    case assets

    /// How many are free.
    var count: Int {
        switch self {
        case .accounts: PremiumConfig.freeAccountLimit
        case .deposits: PremiumConfig.Free.deposits
        case .loans: PremiumConfig.Free.loans
        case .debts: PremiumConfig.Free.debts
        case .assets: PremiumConfig.Free.assets
        }
    }

    /// Whether one more can be added when `kept` are there.
    func allowsAnother(kept: Int, isPro: Bool) -> Bool {
        isPro || kept < count
    }
}

/// What was spent of the free voice records and imports.
nonisolated struct FreeUsage: Codable, Equatable, Sendable {
    /// The month the voice count belongs to, `yyyy-MM`.
    var voiceMonth: String?
    var voiceUsed = 0
    /// Statement and CSV files imported so far, ever.
    var imports = 0

    func voiceLeft(now: Date, calendar: Calendar = .current) -> Int {
        let used = voiceMonth == AssistantAllowance.monthKey(now, calendar: calendar) ? voiceUsed : 0
        return max(0, PremiumConfig.Free.voiceRecordsPerMonth - used)
    }

    var importsLeft: Int { max(0, PremiumConfig.Free.imports - imports) }

    func recordingVoice(now: Date, calendar: Calendar = .current) -> FreeUsage {
        var next = self
        let month = AssistantAllowance.monthKey(now, calendar: calendar)
        if next.voiceMonth != month {
            next.voiceMonth = month
            next.voiceUsed = 0
        }
        next.voiceUsed += 1
        return next
    }

    func recordingImport() -> FreeUsage {
        var next = self
        next.imports += 1
        return next
    }
}

/// Keeps `FreeUsage` in the Keychain (this device only; it outlives a reinstall).
nonisolated struct FreeUsageStore: Sendable {
    static let shared = FreeUsageStore()

    private let record: KeychainRecord<FreeUsage>

    init(service: String = "tenra.free.usage") {
        record = KeychainRecord(service: service)
    }

    func load() -> FreeUsage { record.load() ?? FreeUsage() }

    func voiceLeft(now: Date = .now) -> Int { load().voiceLeft(now: now) }

    func spendVoice(now: Date = .now) { record.save(load().recordingVoice(now: now)) }

    var importsLeft: Int { load().importsLeft }

    func spendImport() { record.save(load().recordingImport()) }
}
