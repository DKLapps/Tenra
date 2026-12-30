//
//  SettingsView.swift
//  Tenra
//
//  Created on 2024
//  Refactored: 2026-02-04 Phase 2 (CSV Migration)
//  Refactored: 2026-02-04 Phase 3 (UI Decomposition)
//

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// Settings, a page pushed from Home's gear: the Tenra Pro hero (SettingsProHero), then the
/// sections, each its own component (Props pattern).
struct SettingsView: View {
    // MARK: - Dependencies (Observable - no wrappers needed!)

    @Environment(PremiumManager.self) private var premium
    /// Settings › Formats: the sections that write a date or a number rebuild on its version.
    @Environment(FormatSettings.self) private var formats
    @Environment(\.openURL) private var openURL

    let settingsViewModel: SettingsViewModel

    // Legacy ViewModels (navigation only)
    let transactionsViewModel: TransactionsViewModel
    let accountsViewModel: AccountsViewModel
    let categoriesViewModel: CategoriesViewModel
    let transactionStore: TransactionStore
    let depositsViewModel: DepositsViewModel
    let loansViewModel: LoansViewModel
    let cloudSyncViewModel: CloudSyncViewModel

    // MARK: - State

    @State private var showingResetConfirmation = false
    @State private var showingExportSheet = false
    @State private var showingImportPicker = false
    @State private var showingImportPaywall = false
    @State private var showingVoiceLearningResetConfirmation = false
    @State private var didCopySupportID = false

    /// Cached expense-category weights for the home background preview.
    /// Refreshed when this view appears so the gradient preview reflects current data.
    @State private var backgroundPreviewWeights: [CategoryColorWeight] = []

    // MARK: - Body

    var body: some View {
        Group {
            if let flowCoordinator = settingsViewModel.importFlowCoordinator {
                ImportFlowSheetsContainer(
                    flowCoordinator: flowCoordinator,
                    onCancel: { settingsViewModel.cancelImportFlow() }
                ) {
                    settingsList
                }
            } else {
                settingsList
            }
        }
        .usageFirstScreen(.settings)
    }

    // MARK: - Main List

    private var settingsList: some View {
        ZStack(alignment: .top) {
            // Tenra Pro first, on its aurora; then from the app as a whole to its features, the
            // data, what can't be undone and About. DesignKit 8.0.0: glass sections on the page.
            ScrollView {
                VStack(spacing: AppSpacing.xl) {
                    // The renewal date (DateFormatters.day) in the chosen format; not the
                    // page's content, which holds the link to Formats.
                    SettingsProHero()
                        .id(formats.version)
                    VStack(spacing: AppSpacing.xl) {
                        generalSection
                        notificationsSection
                        SettingsPrivacySection()
                        SettingsAssistantSection()
                        SettingsSiriSection()
                        SettingsWalletSection(
                            transactionsViewModel: transactionsViewModel,
                            categoriesViewModel: categoriesViewModel,
                            accountsViewModel: accountsViewModel
                        )
                        // The backups' size in the chosen separators.
                        cloudSection
                            .id(formats.version)
                        exportImportSection
                        dangerZoneSection
                        #if DEBUG
                        experimentsSection
                        #endif
                        SettingsPurchaseSection()
                        aboutSection
                    }
                    .screenPadding()
                }
                .padding(.bottom, AppSpacing.md)
            }
            // Inline: the hero is the top of the page, its aurora under the bar.
            .navigationTitle(String(localized: "settings.title"))
            .navigationBarTitleDisplayMode(.inline)

            // Toast messages
            VStack {
                if let successMessage = settingsViewModel.successMessage {
                    MessageBanner.success(successMessage)
                        .padding(.horizontal, AppSpacing.md)
                        .padding(.top, AppSpacing.sm)
                        .transition(.popIn)
                        .zIndex(1)
                }

                if let errorMessage = settingsViewModel.errorMessage {
                    MessageBanner.error(errorMessage)
                        .padding(.horizontal, AppSpacing.md)
                        .padding(.top, AppSpacing.sm)
                        .transition(.popIn)
                        .zIndex(1)
                }

                Spacer()
            }
        }
        .alert(
            String(localized: "alert.deleteAllData.title"),
            isPresented: $showingResetConfirmation
        ) {
            Button(String(localized: "alert.deleteAllData.confirm"), role: .destructive) {
                Task {
                    await settingsViewModel.resetAllData()
                }
            }
            Button(String(localized: "button.cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "alert.deleteAllData.message"))
        }
        .alert(
            String(localized: "alert.resetLearning.title"),
            isPresented: $showingVoiceLearningResetConfirmation
        ) {
            Button(String(localized: "alert.resetLearning.confirm"), role: .destructive) {
                VoiceLearningStore.shared.reset()
            }
            Button(String(localized: "button.cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "alert.resetLearning.message"))
        }
        .sheet(isPresented: $showingExportSheet) {
            ExportActivityView(transactionsViewModel: transactionsViewModel)
        }
        .sheet(isPresented: $showingImportPicker) {
            DocumentPicker(contentTypes: [.commaSeparatedText, .text]) { url in
                Task {
                    await settingsViewModel.startImportFlow(from: url)
                }
            }
        }
        // Here, not on exportImportSection: that view is a multi-row Section, and in
        // a List a modifier on it is copied onto every row. Two presenters on one
        // binding opened the paywall and dropped it at once.
        .paywallSheet(isPresented: $showingImportPaywall, source: .importStatement, onUnlocked: {
            // After unlocking Pro, continue straight into the import picker.
            showingImportPicker = true
        })
        .task {
            // Load wallpaper on view appear
            await settingsViewModel.loadInitialData()
        }
    }

    // MARK: - Sections (Props-based Components)

    private var generalSection: some View {
        SettingsGeneralSection(
            selectedCurrency: settingsViewModel.settings.baseCurrency,
            onCurrencyChange: { newCurrency in
                Task { await settingsViewModel.updateBaseCurrency(newCurrency) }
            }
        ) {
            SettingsHomeBackgroundView(
                currentMode: settingsViewModel.settings.homeBackgroundMode,
                wallpaperImage: settingsViewModel.currentWallpaper,
                blurWallpaper: settingsViewModel.settings.blurWallpaper,
                backgroundOpacity: settingsViewModel.settings.homeBackgroundOpacity,
                categoryWeights: backgroundPreviewWeights,
                customCategories: categoriesViewModel.customCategories,
                onModeSelect: { newMode in
                    Task { await settingsViewModel.updateBackgroundMode(newMode) }
                },
                onPhotoChange: { newItem in
                    guard let newItem else { return }
                    guard let data = try? await newItem.loadTransferable(type: Data.self) else { return }
                    guard let image = UIImage(data: data) else { return }
                    await settingsViewModel.selectWallpaper(image)
                    // Automatically switch to wallpaper mode when a photo is picked
                    await settingsViewModel.updateBackgroundMode(.wallpaper)
                },
                onWallpaperRemove: {
                    await settingsViewModel.removeWallpaper()
                },
                onBlurChange: { blur in
                    Task { await settingsViewModel.updateBlurWallpaper(blur) }
                },
                onOpacityChange: { newOpacity in
                    Task { await settingsViewModel.updateBackgroundOpacity(newOpacity) }
                }
            )
            .task { await refreshBackgroundPreviewWeights() }
        }
    }

    private var exportImportSection: some View {
        SettingsExportImportSection(
            onExport: {
                showingExportSheet = true
            },
            onImport: {
                // The first file is free, then CSV import is Pro: the same rule as the import
                // tab and Ten's paperclip.
                if premium.isPro || FreeUsageStore.shared.importsLeft > 0 {
                    showingImportPicker = true
                } else {
                    showingImportPaywall = true
                }
            }
        )
    }

    // MARK: - Notifications Section

    private var notificationsSection: some View {
        FormSection {
            UniversalRow(
                String(localized: "settings.insightSignals.title"),
                icon: "bell.badge",
                accessory: .navigation {
                    InsightSignalSettingsView()
                }
            )
            UniversalRow(
                String(localized: "settings.spendingReminder.title"),
                icon: "bell",
                accessory: .navigation {
                    SpendingReminderSettingsView()
                }
            )
        }
    }

    #if DEBUG
    private var experimentsSection: some View {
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

    // MARK: - About Section

    private var aboutSection: some View {
        FormSection(header: String(localized: "settings.about")) {
            // The App Store's review page, for anyone who wants to rate Tenra without waiting
            // for Apple's prompt (docs/backlog/2026-12-07-more-ratings.md).
            Button {
                UsageEvents.shared.count(.rating(.settings))
                openURL(RatingPromptService.writeReviewURL)
            } label: {
                UniversalRow(
                    leadingIcon: .sfSymbol("star", color: AppColors.accent, size: AppIconSize.lg)
                ) {
                    Text(String(localized: "settings.rateApp"))
                        .font(AppTypography.body)
                        .foregroundStyle(AppColors.Text.primary)
                } trailing: {
                    Icon("arrow.up.right", size: AppIconSize.sm)
                        .foregroundStyle(AppColors.Text.secondary)
                }
                // The whole row opens the page, not only its text.
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .rowDividerInset(AppIconSize.lg + AppSpacing.md)
            if let url = URL(string: "https://dklapps.github.io/Tenra/privacy-policy.html") {
                Link(destination: url) {
                    UniversalRow(
                        leadingIcon: .sfSymbol("hand.raised", color: AppColors.accent, size: AppIconSize.lg)
                    ) {
                        Text(String(localized: "settings.privacyPolicy"))
                            .font(AppTypography.body)
                            .foregroundStyle(AppColors.Text.primary)
                    } trailing: {
                        Icon("arrow.up.right", size: AppIconSize.sm)
                            .foregroundStyle(AppColors.Text.secondary)
                    }
                }
                // A link's label keeps the row's divider inset to itself: its icon and space.
                .rowDividerInset(AppIconSize.lg + AppSpacing.md)
            }
            if let url = URL(string: "https://dklapps.github.io/Tenra/terms-of-use.html") {
                Link(destination: url) {
                    UniversalRow(
                        leadingIcon: .sfSymbol("doc.text", color: AppColors.accent, size: AppIconSize.lg)
                    ) {
                        Text(String(localized: "settings.termsOfUse"))
                            .font(AppTypography.body)
                            .foregroundStyle(AppColors.Text.primary)
                    } trailing: {
                        Icon("arrow.up.right", size: AppIconSize.sm)
                            .foregroundStyle(AppColors.Text.secondary)
                    }
                }
                // A link's label keeps the row's divider inset to itself: its icon and space.
                .rowDividerInset(AppIconSize.lg + AppSpacing.md)
            }
            UniversalRow(
                leadingIcon: .sfSymbol("info.circle", color: AppColors.accent, size: AppIconSize.lg)
            ) {
                Text(String(localized: "settings.version"))
                    .font(AppTypography.body)
                    .foregroundStyle(AppColors.Text.primary)
            } trailing: {
                Text("\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"))")
                    .font(AppTypography.bodySmall)
                    .foregroundStyle(AppColors.Text.secondary)
            }
            // Support ID = RevenueCat app user ID. Tap to copy — users share it for
            // purchase-issue support; also lets us grant promotional entitlements
            // to a specific person from the RevenueCat dashboard.
            if let supportID = premium.appUserID {
                Button {
                    UIPasteboard.general.string = supportID
                    HapticManager.success()
                    withAnimation(AppAnimation.contentSpring) { didCopySupportID = true }
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        withAnimation(AppAnimation.contentSpring) { didCopySupportID = false }
                    }
                } label: {
                    UniversalRow(
                        leadingIcon: .sfSymbol("person.text.rectangle", color: AppColors.accent, size: AppIconSize.lg)
                    ) {
                        Text(String(localized: "settings.supportID"))
                            .font(AppTypography.body)
                            .foregroundStyle(AppColors.Text.primary)
                    } trailing: {
                        HStack(spacing: AppSpacing.xs) {
                            Text(didCopySupportID
                                 ? String(localized: "settings.supportID.copied")
                                 : String(supportID.suffix(8)))
                                .font(AppTypography.bodySmall)
                                .foregroundStyle(AppColors.Text.secondary)
                            Icon(didCopySupportID ? "checkmark" : "doc.on.doc", size: AppIconSize.sm)
                                .foregroundStyle(AppColors.Text.secondary)
                        }
                    }
                    // The whole row copies, not only its text.
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .rowDividerInset(AppIconSize.lg + AppSpacing.md)
            }
            // Launch health check + MetricKit crash/hang reports, shareable. In release builds
            // too: that's where silent failures (like a paywall with nothing to sell) happen.
            UniversalRow(
                String(localized: "settings.diagnostics"),
                icon: "stethoscope",
                accessory: .navigation {
                    DiagnosticsView()
                }
            )
        }
    }

    private var cloudSection: some View {
        SettingsCloudSection(
            storageUsed: cloudSyncViewModel.storageUsed,
            backupsDestination: CloudBackupsView(
                cloudSyncViewModel: cloudSyncViewModel,
                transactionCount: transactionsViewModel.allTransactions.count,
                accountCount: accountsViewModel.accounts.count,
                categoryCount: categoriesViewModel.customCategories.count
            )
        )
    }

    private var dangerZoneSection: some View {
        SettingsDangerZoneSection(
            onResetData: {
                showingResetConfirmation = true
            },
            onResetLearning: {
                showingVoiceLearningResetConfirmation = true
            }
        )
    }

    // MARK: - Background Preview Helpers

    /// Compute top-expense category weights for the background preview on a
    /// background thread so opening the page stays snappy.
    private func refreshBackgroundPreviewWeights() async {
        let ledger = transactionsViewModel.allTransactions
        let counted = CountedMoney(accounts: transactionStore.accounts)
        let currency = settingsViewModel.settings.baseCurrency
        // Last 30 days is representative of "current" spend without needing the
        // active TimeFilter — this view lives outside the home timeline scope.
        let end = Date()
        let start = Calendar.current.date(byAdding: .day, value: -30, to: end) ?? end

        let weights = await Task.detached(priority: .userInitiated) {
            SummaryCalculator.computeTopExpenseWeights(
                transactions: counted.transactions(ledger),
                filterStart: start,
                filterEnd: end,
                baseCurrency: currency
            )
        }.value

        backgroundPreviewWeights = weights
    }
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
            depositsViewModel: coordinator.depositsViewModel,
            loansViewModel: coordinator.loansViewModel,
            cloudSyncViewModel: coordinator.cloudSyncViewModel
        )
    }
    // Required: the view reads `@Environment(PremiumManager.self)` for the Pro gate.
    // A non-optional `@Environment(T.self)` traps when T isn't in the environment.
    .environment(PremiumManager.shared)
    // The Formats page (General) reads `@Environment(FormatSettings.self)`.
    .environment(coordinator.formatSettings)
}
