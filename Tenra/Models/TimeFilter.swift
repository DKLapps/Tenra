//
//  TimeFilter.swift
//  Tenra
//
//  Created on 2024
//

import Foundation

enum TimeFilterPreset: String, CaseIterable, Codable {
    case today
    case yesterday
    case thisWeek
    case last30Days
    case thisMonth
    case lastMonth
    case thisYear
    case lastYear
    case allTime
    case custom

    var localizedName: String {
        switch self {
        case .today:
            return String(localized: "timeFilter.today")
        case .yesterday:
            return String(localized: "timeFilter.yesterday")
        case .thisWeek:
            return String(localized: "timeFilter.thisWeek")
        case .last30Days:
            return String(localized: "timeFilter.last30Days")
        case .thisMonth:
            return String(localized: "timeFilter.thisMonth")
        case .lastMonth:
            return String(localized: "timeFilter.lastMonth")
        case .thisYear:
            return String(localized: "timeFilter.thisYear")
        case .lastYear:
            return String(localized: "timeFilter.lastYear")
        case .allTime:
            return String(localized: "timeFilter.allTime")
        case .custom:
            return String(localized: "timeFilter.custom")
        }
    }
    
    nonisolated func dateRange(now: Date = Date(), calendar: Calendar = AppCalendar.current) -> (start: Date, end: Date) {

        switch self {
        case .today:
            let start = calendar.startOfDay(for: now)
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? now
            return (start, end)
            
        case .yesterday:
            let yesterday = calendar.date(byAdding: .day, value: -1, to: now) ?? now
            let start = calendar.startOfDay(for: yesterday)
            let end = calendar.startOfDay(for: now)
            return (start, end)
            
        case .thisWeek:
            // The week starts on the calendar's first weekday (Settings › Dates and amounts, else the region's).
            if let week = calendar.dateInterval(of: .weekOfYear, for: now) {
                return (week.start, week.end)
            }
            let start = calendar.startOfDay(for: now)
            return (start, calendar.date(byAdding: .day, value: 7, to: start) ?? now)
            
        case .last30Days:
            let start = calendar.date(byAdding: .day, value: -30, to: calendar.startOfDay(for: now)) ?? now
            let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
            return (start, end)
            
        case .thisMonth:
            let components = calendar.dateComponents([.year, .month], from: now)
            let start = calendar.date(from: components) ?? now
            let end = calendar.date(byAdding: .month, value: 1, to: start) ?? now
            return (start, end)
            
        case .lastMonth:
            let lastMonth = calendar.date(byAdding: .month, value: -1, to: now) ?? now
            let components = calendar.dateComponents([.year, .month], from: lastMonth)
            let start = calendar.date(from: components) ?? now
            let end = calendar.date(byAdding: .month, value: 1, to: start) ?? now
            return (start, end)
            
        case .thisYear:
            let components = calendar.dateComponents([.year], from: now)
            let start = calendar.date(from: components) ?? now
            let end = calendar.date(byAdding: .year, value: 1, to: start) ?? now
            return (start, end)
            
        case .lastYear:
            let lastYear = calendar.date(byAdding: .year, value: -1, to: now) ?? now
            let components = calendar.dateComponents([.year], from: lastYear)
            let start = calendar.date(from: components) ?? now
            let end = calendar.date(byAdding: .year, value: 1, to: start) ?? now
            return (start, end)
            
        case .allTime:
            // Очень ранняя дата и очень поздняя
            let start = Date(timeIntervalSince1970: 0)
            let end = Date(timeIntervalSinceNow: 86400 * 365 * 100) // 100 лет вперед
            return (start, end)
            
        case .custom:
            // Для custom нужно использовать конкретные даты из TimeFilter
            return (now, now)
        }
    }
}

struct TimeFilter: Codable, Equatable, Hashable {
    var preset: TimeFilterPreset
    var startDate: Date
    var endDate: Date
    
    nonisolated init(preset: TimeFilterPreset, startDate: Date? = nil, endDate: Date? = nil) {
        self.preset = preset
        
        if preset == .custom, let start = startDate, let end = endDate {
            self.startDate = start
            self.endDate = end
        } else {
            let range = preset.dateRange()
            self.startDate = range.start
            self.endDate = range.end
        }
    }
    
    /// A `.custom` filter covering the whole calendar days `firstDay` through `lastDay`,
    /// both inclusive (what the user picks in TimeFilterView). Stored half-open like every
    /// preset: `[start of firstDay, start of the day after lastDay)`, so `contains`, the
    /// History predicate and the summaries all include the last picked day.
    nonisolated static func customDays(
        from firstDay: Date,
        through lastDay: Date,
        calendar: Calendar = .current
    ) -> TimeFilter {
        let start = calendar.startOfDay(for: firstDay)
        let lastDayStart = calendar.startOfDay(for: max(firstDay, lastDay))
        let end = calendar.date(byAdding: .day, value: 1, to: lastDayStart) ?? lastDayStart
        return TimeFilter(preset: .custom, startDate: start, endDate: end)
    }

    nonisolated func dateRange() -> (start: Date, end: Date) {
        return (startDate, endDate)
    }

    /// The last calendar day the range covers (`endDate` is exclusive). For display:
    /// a custom range picked as 1–30 Sep stores `endDate` = 1 Oct.
    var lastIncludedDay: Date {
        Calendar.current.startOfDay(for: endDate.addingTimeInterval(-1))
    }

    var displayName: String {
        if preset == .custom {
            return "\(DateFormatters.day(startDate, includeYear: false, abbreviated: true)) - \(DateFormatters.day(lastIncludedDay, includeYear: false, abbreviated: true))"
        }
        return preset.localizedName
    }

    /// Returns true if the given date falls within [startDate, endDate).
    func contains(date: Date) -> Bool {
        return date >= startDate && date < endDate
    }

    /// Returns true if the date string (format: yyyy-MM-dd) falls within the filter range.
    /// Returns false for invalid/unparseable date strings.
    func contains(dateString: String) -> Bool {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        guard let date = formatter.date(from: dateString) else { return false }
        return contains(date: date)
    }

    /// Stable string key for use in caches keyed by time filter.
    /// For preset filters this is just the preset rawValue.
    /// For custom ranges, includes the date interval so different ranges get distinct keys.
    nonisolated var stableCacheKey: String {
        if preset == .custom {
            return "custom_\(Int(startDate.timeIntervalSince1970))_\(Int(endDate.timeIntervalSince1970))"
        }
        return preset.rawValue
    }
}
