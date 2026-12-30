//
//  WidgetData.swift
//  TenraWidgets
//
//  What the app wrote for the widgets: the App Group's widget-snapshot.json, the app's
//  WidgetSnapshot (Tenra/Services/Widgets/WidgetSnapshot.swift). This is the extension's copy
//  of that type: keep the keys in step (WidgetSnapshotTests pins them on the app side).
//

import Foundation
import SwiftUI

struct WidgetData: Codable, Equatable {
    struct Category: Codable, Equatable {
        let name: String
        let symbol: String
        let colorHex: String
    }

    var version: Int
    var day: String
    var currency: String
    var amountsHidden: Bool
    var allowance: Double?
    var incomeDay: String?
    /// "Keep to … a day" and the first day it no longer covers; nil without one.
    var goal: Double? = nil
    var goalUntil: String? = nil
    var spentToday: Double
    var categories: [Category]
    /// The formats chosen in the app; nil in a snapshot from before they existed.
    var formats: Formats?

    /// Mirror of WidgetSnapshot.Formats (the app side).
    struct Formats: Codable, Equatable {
        var decimal: String
        var grouping: String
        var symbolBefore: Bool
        var cents: String
        var dateStyle: String
        var secondaryGrouping: Int?
    }

    static let appGroup = "group.dakacom.Tenra"
    static let fileName = "widget-snapshot.json"

    /// The app's last snapshot; nil before the app has written one.
    static func load() -> WidgetData? {
        guard let url = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent(fileName),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetData.self, from: data)
    }

    /// The gallery's sample.
    static let placeholder = WidgetData(
        version: 1,
        day: dayKey(Date()),
        currency: "KZT",
        amountsHidden: false,
        allowance: 8_400,
        incomeDay: nil,
        spentToday: 3_200,
        categories: [
            Category(name: String(localized: "widget.sample.food"), symbol: "fork.knife", colorHex: "#FF9500"),
            Category(name: String(localized: "widget.sample.transport"), symbol: "car.fill", colorHex: "#007AFF"),
            Category(name: String(localized: "widget.sample.coffee"), symbol: "cup.and.saucer.fill", colorHex: "#A2845E"),
            Category(name: String(localized: "widget.sample.shopping"), symbol: "bag.fill", colorHex: "#AF52DE"),
        ],
        formats: nil
    )

    // MARK: - Reading

    /// The goal while it runs: it is shown large, and the allowance under it.
    func activeGoal(on date: Date) -> Double? {
        guard let goal, let goalUntil, Self.dayKey(date) < goalUntil else { return nil }
        return goal
    }

    /// What was spent today: nothing yet when the snapshot is from another day.
    func spent(on date: Date) -> Double {
        day == Self.dayKey(date) ? spentToday : 0
    }

    /// "a day until 25 Oct" or "a day until the month's end".
    var horizonLine: String {
        if let incomeDay, let date = Self.date(incomeDay) {
            return String(format: String(localized: "widget.today.untilIncome"),
                          dateText(date))
        }
        return String(localized: "widget.today.untilMonthEnd")
    }

    // Copy of the app's rules: amounts in DesignKit's AmountDisplayConfiguration (set by
    // DesignKitBridge.apply), dates in DateFormatters.day; keep the two in step.
    /// "25 Oct" in words; dots "dd.MM" and slash "MM/dd" drop the year, ISO keeps it.
    private func dateText(_ date: Date) -> String {
        let pattern: String
        switch formats?.dateStyle {
        case "dots": pattern = "dd.MM"
        case "slash": pattern = "MM/dd"
        case "iso": pattern = "yyyy-MM-dd"
        default: return date.formatted(.dateTime.day().month(.abbreviated))
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    func money(_ amount: Double) -> String {
        if amountsHidden { return "•••" }
        guard let formats else {
            return amount.formatted(
                .currency(code: currency)
                    .precision(.fractionLength(amount.rounded() == amount || abs(amount) >= 100 ? 0 : 2))
                    .presentation(.narrow)
            )
        }
        // Cents: never rounds half up, but keeps two decimals under 1 so 0.40 is not "0".
        let magnitude = abs(amount)
        let rounded = (magnitude * 100).rounded(.toNearestOrAwayFromZero) / 100
        let digits: Int
        switch formats.cents {
        case "always": digits = 2
        case "never": digits = (magnitude > 0 && magnitude < 1) ? 2 : 0
        default: digits = rounded.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 2
        }
        let scale = pow(10.0, Double(digits))
        let value = (magnitude * scale).rounded(.toNearestOrAwayFromZero) / scale
        let parts = String(format: "%.\(digits)f", value).split(separator: ".", omittingEmptySubsequences: false)
        let integer = Array(parts[0])
        let secondary = formats.secondaryGrouping ?? 3
        var groups: [String] = []
        var end = integer.count
        var size = 3
        while end > 0 {
            let start = max(0, end - size)
            groups.insert(String(integer[start..<end]), at: 0)
            end = start
            size = secondary
        }
        var number = groups.joined(separator: formats.grouping)
        if parts.count > 1 { number += formats.decimal + parts[1] }
        let symbol = currencySymbol
        let sign = amount < 0 && value != 0 ? "-" : ""
        guard formats.symbolBefore else { return "\(sign)\(number) \(symbol)" }
        // As DesignKit's Formatting.attachSymbol: a symbol with a letter in it keeps a no-break
        // space before the number ("R$ 1.234,56", "CHF 1’234.50"); a sign touches it ("₸1 234").
        let gap = symbol.contains { $0.isLetter } ? "\u{00A0}" : ""
        return "\(sign)\(symbol)\(gap)\(number)"
    }

    /// The narrow symbol ("₸", "$"), as the system's narrow currency format writes it.
    private var currencySymbol: String {
        let sample = 0.0.formatted(.currency(code: currency).presentation(.narrow))
        let symbol = sample.filter { !$0.isNumber && !$0.isWhitespace && $0 != "." && $0 != "," }
        return symbol.isEmpty ? currency : symbol
    }

    // MARK: - Dates (yyyy-MM-dd, as the app stores them)

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func dayKey(_ date: Date) -> String { formatter.string(from: date) }
    static func date(_ key: String) -> Date? { formatter.date(from: key) }
}

extension Color {
    /// A category's stored colour (`#RRGGBB`); the accent when it does not parse.
    init(widgetHex hex: String) {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else {
            self = .accentColor
            return
        }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
