//
//  SettingsView.swift
//  Tenra
//
//  Settings, a page pushed from Home's gear: Tenra Pro's card, then nine rows. The base
//  currency is changed right from here; the other eight are sections, each a page of its own,
//  and say on their row what is worth knowing before opening them (payments to check, the last
//  backup, notifications switched off in iOS). Where a new setting goes: docs/design-system.md
//  §4 Settings.
//

import SwiftUI

struct SettingsView: View {
    /// Settings › Dates and amounts: the rows that write a date rebuild on its version.
    @Environment(FormatSettings.self) private var formats
    @Environment(\.scenePhase) private var scenePhase

    @Bindable var settingsViewModel: SettingsViewModel
    let transactionsViewModel: TransactionsViewModel
    let accountsViewModel: AccountsViewModel
    let categoriesViewModel: CategoriesViewModel
    let transactionStore: TransactionStore
    let cloudSyncViewModel: CloudSyncViewModel
    /// The mockups draw Ten's section in the Simulator, which has no Ten.
    var showsTen = AssistantAvailability.isAvailable

    @State private var captures = WalletCaptureStore.shared
    @State private var permission = NotificationPermissionManager.shared

    var body: some View {
        SettingsPage(title: String(localized: "settings.title")) {
            // The renewal date (DateFormatters.day) in the chosen format.
            SettingsProCard()
                .id(formats.version)

            FormSection {
                currencyRow
                UniversalRow(
                    String(localized: "settings.appearance.title"),
                    icon: "paintpalette",
                    accessory: .navigation {
                        SettingsAppearanceView(
                            settingsViewModel: settingsViewModel,
                            transactionsViewModel: transactionsViewModel,
                            categoriesViewModel: categoriesViewModel,
                            transactionStore: transactionStore
                        )
                    }
                )
                .accessibilityIdentifier("settings.appearance")
                UniversalRow(
                    String(localized: "settings.notifications.title"),
                    icon: "bell",
                    value: permission.authorizationStatus == .denied
                        ? String(localized: "settings.notifications.offInIOS")
                        : nil,
                    accessory: .navigation { SettingsNotificationsView() }
                )
            }

            FormSection {
                autoCaptureRow
                UniversalRow(
                    SettingsAssistantView.title(showsTen: showsTen),
                    icon: showsTen ? "sparkles" : "waveform",
                    accessory: .navigation { SettingsAssistantView(showsTen: showsTen) }
                )
            }

            FormSection {
                UniversalRow(
                    String(localized: "settings.privacy.header"),
                    icon: "hand.raised",
                    accessory: .navigation { SettingsPrivacyView(showsTen: showsTen) }
                )
                UniversalRow(
                    String(localized: "settings.data.title"),
                    icon: "externaldrive",
                    value: SettingsDataView.lastBackup(cloudSyncViewModel.backups.first?.date, formats: formats),
                    accessory: .navigation {
                        SettingsDataView(
                            settingsViewModel: settingsViewModel,
                            transactionsViewModel: transactionsViewModel,
                            accountsViewModel: accountsViewModel,
                            categoriesViewModel: categoriesViewModel,
                            cloudSyncViewModel: cloudSyncViewModel
                        )
                    }
                )
            }

            FormSection {
                UniversalRow(
                    String(localized: "settings.help.title"),
                    icon: "lifepreserver",
                    accessory: .navigation { SettingsHelpView(showsTen: showsTen) }
                )
                UniversalRow(
                    String(localized: "settings.about"),
                    icon: "info.circle",
                    value: SettingsAboutView.version,
                    accessory: .navigation { SettingsAboutView() }
                )
            }

            #if DEBUG
            debugSection
            #endif
        }
        // Over the section that is open, and over the onboarding after "Delete all data".
        .messageBanner($settingsViewModel.successMessage, type: .success)
        .messageBanner($settingsViewModel.errorMessage, type: .error)
        .usageFirstScreen(.settings)
        .task {
            await settingsViewModel.loadInitialData()
        }
        // Again on the way back from iOS Settings.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await permission.checkAuthorizationStatus()
        }
    }

    // MARK: - Rows

    private var currencyRow: some View {
        let currency = settingsViewModel.settings.baseCurrency
        return UniversalRow(
            String(localized: "settings.baseCurrency"),
            icon: "dollarsign.circle",
            value: "\(Formatting.currencySymbol(for: currency)) \(currency)",
            accessory: .navigation {
                CurrencyPickerView(
                    selectedCurrency: currency,
                    onSelect: { newCurrency in
                        Task { await settingsViewModel.updateBaseCurrency(newCurrency) }
                    }
                )
            }
        )
    }

    /// The payments to check, or that a payment has recorded itself in the last 30 days.
    private var autoCaptureRow: some View {
        SettingsCountRow(
            title: String(localized: "settings.autocapture.title"),
            icon: "wave.3.right",
            count: WalletReviewQueue(captures: captures, store: transactionStore).count,
            value: captures.activity().isWorking ? String(localized: "settings.autocapture.working") : nil
        ) {
            SettingsAutoCaptureView(
                transactionsViewModel: transactionsViewModel,
                categoriesViewModel: categoriesViewModel,
                accountsViewModel: accountsViewModel,
                transactionStore: transactionStore
            )
        }
        .accessibilityIdentifier("settings.autocapture")
    }

    #if DEBUG
    private var debugSection: some View {
        FormSection {
            UniversalRow(
                String(localized: "settings.experiments"),
                icon: "flask",
                accessory: .navigation {
                    ExperimentsListView()
                }
            )
            UniversalRow(
                String(localized: "settings.notificationDebug"),
                icon: "bell.badge",
                accessory: .navigation {
                    NotificationDebugView()
                }
            )
            UniversalRow(
                String(localized: "settings.debug.relaunchOnboarding"),
                icon: "arrow.counterclockwise",
                accessory: .action({ settingsViewModel.debugRelaunchOnboarding() })
            )
        }
    }
    #endif
}

// MARK: - Preview

#Preview {
    let coordinator = AppCoordinator()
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
    // Required: the sections read these from the environment, and a non-optional
    // `@Environment(T.self)` traps when T isn't there.
    .environment(coordinator)
    .environment(PremiumManager.shared)
    .environment(coordinator.formatSettings)
}
