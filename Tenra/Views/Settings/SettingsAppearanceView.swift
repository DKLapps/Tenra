//
//  SettingsAppearanceView.swift
//  Tenra
//
//  Settings › Appearance and formats: how dates and amounts are written (FormatsSettingsView),
//  Home's background (SettingsHomeBackgroundView) and the merchants' logos in transaction rows
//  (MerchantLogoStore).
//

import PhotosUI
import SwiftUI

struct SettingsAppearanceView: View {
    let settingsViewModel: SettingsViewModel
    let transactionsViewModel: TransactionsViewModel
    let categoriesViewModel: CategoriesViewModel
    let transactionStore: TransactionStore

    @AppStorage(MerchantLogoStore.enabledKey) private var showsMerchantLogos = true
    /// The expense categories' weights for the background's preview.
    @State private var previewWeights: [CategoryColorWeight] = []

    var body: some View {
        SettingsPage(title: String(localized: "settings.appearance.title")) {
            FormSection {
                UniversalRow(
                    String(localized: "settings.formats"),
                    icon: "textformat.123",
                    accessory: .navigation {
                        FormatsSettingsView(currency: settingsViewModel.settings.baseCurrency)
                    }
                )
                .accessibilityIdentifier("settings.formats")

                UniversalRow(
                    String(localized: "settings.background"),
                    icon: "photo.on.rectangle",
                    value: backgroundName,
                    accessory: .navigation { homeBackground }
                )
            }

            FormSection {
                UniversalRow(
                    String(localized: "settings.merchantLogos"),
                    icon: "storefront",
                    hint: String(localized: "settings.merchantLogos.hint"),
                    accessory: .toggle($showsMerchantLogos)
                )
            }
        }
    }

    // MARK: - Background

    private var backgroundName: String {
        switch settingsViewModel.settings.homeBackgroundMode {
        case .none: String(localized: "settings.background.value.none")
        case .gradient: String(localized: "settings.background.value.colors")
        case .wallpaper: String(localized: "settings.background.photo")
        }
    }

    private var homeBackground: some View {
        SettingsHomeBackgroundView(
            currentMode: settingsViewModel.settings.homeBackgroundMode,
            wallpaperImage: settingsViewModel.currentWallpaper,
            blurWallpaper: settingsViewModel.settings.blurWallpaper,
            backgroundOpacity: settingsViewModel.settings.homeBackgroundOpacity,
            categoryWeights: previewWeights,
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
        .task { await refreshPreviewWeights() }
    }

    /// Computes the top-expense category weights for the background's preview off the main
    /// actor, so opening the page stays snappy.
    private func refreshPreviewWeights() async {
        let ledger = transactionsViewModel.allTransactions
        let counted = CountedMoney(accounts: transactionStore.accounts)
        let currency = settingsViewModel.settings.baseCurrency
        // The last 30 days stand for "current" spending: this page has no TimeFilter.
        let end = Date()
        let start = Calendar.current.date(byAdding: .day, value: -30, to: end) ?? end

        previewWeights = await Task.detached(priority: .userInitiated) {
            SummaryCalculator.computeTopExpenseWeights(
                transactions: counted.transactions(ledger),
                filterStart: start,
                filterEnd: end,
                baseCurrency: currency
            )
        }.value
    }
}

// MARK: - Preview

#Preview {
    let coordinator = AppCoordinator()
    NavigationStack {
        SettingsAppearanceView(
            settingsViewModel: coordinator.settingsViewModel,
            transactionsViewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            transactionStore: coordinator.transactionStore
        )
    }
    // The formats page it opens reads `@Environment(FormatSettings.self)`.
    .environment(coordinator.formatSettings)
}
