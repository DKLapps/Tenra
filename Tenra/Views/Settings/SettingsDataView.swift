//
//  SettingsDataView.swift
//  Tenra
//
//  Settings › Data and backups: the backups (CloudBackupsView), a bank statement in (a CSV
//  through ImportFlowCoordinator, a PDF through Ten or the import tab), everything out as a CSV,
//  and, on its own at the bottom, "Delete all data" (DataResetCoordinator).
//

import SwiftUI
import UniformTypeIdentifiers

struct SettingsDataView: View {
    let settingsViewModel: SettingsViewModel
    let transactionsViewModel: TransactionsViewModel
    let accountsViewModel: AccountsViewModel
    let categoriesViewModel: CategoriesViewModel
    let cloudSyncViewModel: CloudSyncViewModel

    @Environment(AppCoordinator.self) private var coordinator
    @Environment(PremiumManager.self) private var premium
    /// The backups' day and size are written in the chosen formats.
    @Environment(FormatSettings.self) private var formats

    @State private var showingExportSheet = false
    @State private var showingImportPicker = false
    @State private var showingImportPaywall = false
    /// A CSV waiting on the paywall.
    @State private var statementAwaitingPro: URL?
    @State private var showingResetConfirmation = false

    var body: some View {
        Group {
            if let flowCoordinator = settingsViewModel.importFlowCoordinator {
                ImportFlowSheetsContainer(
                    flowCoordinator: flowCoordinator,
                    onCancel: { settingsViewModel.cancelImportFlow() }
                ) {
                    page
                }
            } else {
                page
            }
        }
    }

    // MARK: - Page

    private var page: some View {
        SettingsPage(title: String(localized: "settings.data.title")) {
            FormSection {
                UniversalRow(
                    String(localized: "settings.cloud.backups"),
                    icon: "externaldrive",
                    value: Self.lastBackup(cloudSyncViewModel.backups.first?.date, formats: formats),
                    hint: backupsHint,
                    accessory: .navigation {
                        CloudBackupsView(
                            cloudSyncViewModel: cloudSyncViewModel,
                            transactionCount: transactionsViewModel.allTransactions.count,
                            accountCount: accountsViewModel.accounts.count,
                            categoryCount: categoriesViewModel.customCategories.count
                        )
                    }
                )
            }

            FormSection {
                UniversalRow(
                    String(localized: "settings.importData"),
                    icon: "square.and.arrow.down",
                    hint: String(localized: "settings.importData.hint"),
                    accessory: .action { showingImportPicker = true }
                )
                UniversalRow(
                    String(localized: "settings.exportData"),
                    icon: "square.and.arrow.up",
                    accessory: .action { showingExportSheet = true }
                )
            }

            FormSection {
                UniversalRow(
                    String(localized: "settings.resetData"),
                    icon: "trash",
                    hint: String(localized: "settings.resetData.hint"),
                    role: .destructive,
                    accessory: .action { showingResetConfirmation = true }
                )
            }
        }
        // On the page, not around the import flow: its container takes the page's place while the
        // file picker is closing, and a sheet asked for over a closing one never shows.
        .alert(
            String(localized: "alert.deleteAllData.title"),
            isPresented: $showingResetConfirmation
        ) {
            Button(String(localized: "alert.deleteAllData.confirm"), role: .destructive) {
                Task { await settingsViewModel.resetAllData() }
            }
            Button(String(localized: "button.cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "alert.deleteAllData.message"))
        }
        .sheet(isPresented: $showingExportSheet) {
            ExportActivityView(transactionsViewModel: transactionsViewModel)
        }
        .sheet(isPresented: $showingImportPicker) {
            DocumentPicker(contentTypes: [.pdf, .commaSeparatedText, .text], onDocumentPicked: readStatement)
        }
        .paywallSheet(isPresented: $showingImportPaywall, source: .importStatement, onUnlocked: {
            guard let url = statementAwaitingPro else { return }
            statementAwaitingPro = nil
            importCSV(url)
        })
        .onChange(of: showingImportPaywall) { _, shown in
            // Closed without Pro: the copy of the file goes.
            guard !shown, !premium.isPro, let url = statementAwaitingPro else { return }
            statementAwaitingPro = nil
            DocumentImportService.discardCopy(url)
        }
    }

    // MARK: - Backups

    /// "Today", "Yesterday" or the day of the newest backup; nil without one.
    static func lastBackup(
        _ date: Date?,
        formats: FormatSettings,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String? {
        _ = formats.version
        guard let date else { return nil }
        if calendar.isDate(date, inSameDayAs: now) { return String(localized: "date.today") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return String(localized: "date.yesterday")
        }
        return DateFormatters.day(
            date,
            includeYear: !calendar.isDate(date, equalTo: now, toGranularity: .year),
            abbreviated: true
        )
    }

    /// Where the backups are and how much they take.
    private var backupsHint: String {
        _ = formats.version
        guard !cloudSyncViewModel.backups.isEmpty else {
            return String(localized: "settings.data.backups.none")
        }
        let place = cloudSyncViewModel.iCloudEnabled ? "settings.data.backups.iCloud" : "settings.data.backups.local"
        return String(
            format: String(localized: String.LocalizationValue(place)),
            NumberDisplay.fileSize(cloudSyncViewModel.storageUsed)
        )
    }

    // MARK: - Statement

    /// A PDF is read where the app reads one: Ten attaches it to a chat, or the import tab opens
    /// (MainTabView). A CSV opens its flow here; the first file is free, then it is Pro: the same
    /// rule as Ten's paperclip.
    private func readStatement(_ url: URL) {
        if url.pathExtension.lowercased() == "pdf" {
            coordinator.openAttachment(url)
        } else if premium.isPro || FreeUsageStore.shared.importsLeft > 0 {
            importCSV(url)
        } else {
            statementAwaitingPro = url
            // Once the file picker's sheet is gone: a sheet asked for while another is closing
            // never shows.
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                showingImportPaywall = true
            }
        }
    }

    private func importCSV(_ url: URL) {
        Task { await settingsViewModel.startImportFlow(from: url) }
    }
}

#Preview {
    let coordinator = AppCoordinator()
    NavigationStack {
        SettingsDataView(
            settingsViewModel: coordinator.settingsViewModel,
            transactionsViewModel: coordinator.transactionsViewModel,
            accountsViewModel: coordinator.accountsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            cloudSyncViewModel: coordinator.cloudSyncViewModel
        )
    }
    .environment(coordinator)
    .environment(coordinator.formatSettings)
    .environment(PremiumManager.shared)
}
