//
//  AttentionDismissals.swift
//  Tenra
//
//  "It's fine" on a card of "Worth a look" (AttentionItem): the card goes and comes back only for a
//  new reason: a limit or a category above usual in its next period, a price that rose again, a
//  category or a check that grew by another tenth. The same answer keeps the push about it quiet.
//  Kept on the phone, cleared with the data.
//

import Foundation
import Observation

@Observable
@MainActor
final class AttentionDismissals {
    static let shared = AttentionDismissals()

    struct Record: Codable, Equatable {
        /// What the card said then: its figure.
        let now: Double
        let date: Date
    }

    /// By the card's id: the kind and what it is about.
    private(set) var records: [String: Record]

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "analytics.attention.dismissed"
    /// A record nobody meets again is dropped after this.
    private static let keptDays = 400

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        records = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: Record].self, from: $0) } ?? [:]
    }

    func dismiss(_ item: AttentionItem, now date: Date = Date()) {
        let oldest = date.addingTimeInterval(-Double(Self.keptDays) * 86_400)
        records = records.filter { $0.value.date > oldest }
        records[item.id] = Record(now: item.now, date: date)
        save()
    }

    /// Whether the person already said this is fine.
    func hides(_ item: AttentionItem) -> Bool {
        guard let record = records[item.id] else { return false }
        return !Self.isNewReason(item, since: record)
    }

    nonisolated static let growthForNewReason = 1.1

    static func isNewReason(_ item: AttentionItem, since record: Record) -> Bool {
        switch item.kind {
        case .overLimit, .limitAtRisk, .aboveUsual:
            return item.periodStart.map { $0 > record.date } ?? true
        case .priceUp:
            return item.now > record.now
        case .rising, .checkUp:
            return item.now >= record.now * growthForNewReason
        }
    }

    /// The insights a push may still speak of: one whose every card was answered stays quiet.
    func audible(_ insights: [Insight], categories: [CustomCategory], series: [RecurringSeries], baseCurrency: String) -> [Insight] {
        guard !records.isEmpty else { return insights }
        return insights.filter { insight in
            let items = AttentionItem.items(from: [insight], categories: categories, series: series, baseCurrency: baseCurrency, limit: .max)
            return items.isEmpty || !items.allSatisfy(hides)
        }
    }

    /// The data was deleted or replaced by a backup.
    func clear() {
        records = [:]
        defaults.removeObject(forKey: Self.key)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
