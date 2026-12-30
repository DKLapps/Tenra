//
//  SettingsNotificationsView.swift
//  Tenra
//
//  Settings › Notifications: every notification Tenra sends by itself. The evening reminder to
//  record spending (SpendingReminder), the reminder to import a statement
//  (StatementImportReminder) and the insight alerts (InsightSignalSettingsView). A subscription's
//  own reminder is set in the subscription.
//

import SwiftUI
import UserNotifications

struct SettingsNotificationsView: View {
    @AppStorage(SpendingReminder.enabledKey) private var spendingOn = false
    @AppStorage(SpendingReminder.minutesKey) private var spendingMinutes = SpendingReminder.defaultMinutes
    /// Days between reminders to import a bank statement, 0 = off.
    @AppStorage(StatementImportReminder.intervalKey)
    private var statementDays = StatementImportReminder.defaultIntervalDays
    @State private var signals = InsightSignalSettings.shared
    @State private var permission = NotificationPermissionManager.shared
    @State private var hasImported = StatementImportReminder.hasImported()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        SettingsPage(title: String(localized: "settings.notifications.title")) {
            if permission.authorizationStatus == .denied {
                FormSection {
                    UniversalRow(
                        String(localized: "settings.insightSignals.permissionDenied"),
                        icon: "bell.slash",
                        accessory: .action { permission.openAppSettings() }
                    )
                }
            }

            FormSection(header: String(localized: "settings.notifications.reminders")) {
                UniversalRow(
                    String(localized: "settings.notifications.spending"),
                    icon: "clock",
                    value: spendingValue,
                    hint: String(localized: "settings.notifications.spending.hint"),
                    accessory: .navigation { SpendingReminderSettingsView() }
                )
                UniversalRow(
                    String(localized: "settings.notifications.statement"),
                    icon: "doc.text",
                    hint: hasImported
                        ? String(localized: "settings.notifications.statement.counted")
                        : String(localized: "settings.notifications.statement.hint"),
                    accessory: .picker($statementDays, options: Self.statementOptions)
                )
            }

            FormSection(
                header: String(localized: "tab.analytics"),
                footer: String(localized: "settings.notifications.footer")
            ) {
                UniversalRow(
                    String(localized: "settings.insightSignals.title"),
                    icon: "bell.badge",
                    value: .settingsState(signals.isEnabled),
                    hint: String(localized: "settings.notifications.signals.hint"),
                    accessory: .navigation { InsightSignalSettingsView() }
                )
            }
        }
        .onChange(of: statementDays) { _, _ in
            Task { await StatementImportReminder.reschedule() }
        }
        // Again on the way back from iOS Settings.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await permission.checkAuthorizationStatus()
        }
    }

    /// The reminder's time in the device's clock ("20:00", "8:00 PM"), or that it is off.
    private var spendingValue: String {
        guard spendingOn else { return .settingsState(false) }
        let time = Calendar.current.date(
            bySettingHour: spendingMinutes / 60, minute: spendingMinutes % 60, second: 0, of: Date()
        ) ?? Date()
        return time.formatted(date: .omitted, time: .shortened)
    }

    private static var statementOptions: [(label: String, value: Int)] {
        StatementImportReminder.intervalChoices.map { (label: $0 == 0 ? String.settingsState(false) : days($0), value: $0) }
    }

    /// "7 days", in the app's language: a row's value has half the row on a small iPhone, where
    /// "Every week" did not fit in half of the languages.
    private static func days(_ count: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        let formatter = DateComponentsFormatter()
        formatter.calendar = calendar
        formatter.allowedUnits = [.day]
        formatter.unitsStyle = .full
        return formatter.string(from: DateComponents(day: count)) ?? "\(count)"
    }
}

#Preview {
    NavigationStack {
        SettingsNotificationsView()
    }
}
