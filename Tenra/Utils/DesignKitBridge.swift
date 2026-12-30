//
//  DesignKitBridge.swift
//  Tenra
//
//  Tenra's design system lives in the DesignKit package (github.com/DKLapps/DesignKit),
//  shared with Dalada. This file is the seam between the two:
//
//  - Re-exports DesignKit's modules, so every Tenra file (and TenraTests via
//    `@testable import Tenra`) sees AppColors, UniversalRow, … without per-file imports.
//  - Wires DesignKit's host hooks to Tenra services (brand logos, FX).
//  - Keeps the Tenra-model adapters DesignKit cannot know about (custom category colours,
//    logo registry domains, breakdown slices, the stat-card sparkline).
//
//  Changing a shared component = a DesignKit PR (see DesignKit's CLAUDE.md), then a
//  version bump here in the project's package dependency.
//

@_exported import DesignTokens
@_exported import DesignSupport
@_exported import DesignComponents
import SwiftUI

// MARK: - Tenra's colours of money

/// Tenra's colours of money. DesignKit 8.21.0 deprecated `AppColors.income`, `incomeText`,
/// `expense` and `transfer` (they were Tenra's): the app keeps them here, with the same values,
/// and passes them to the components that take a colour of money in (`PayoffProgressCard
/// (progressColor:)`, `ScheduleRow(doneColor:)`, a rise in `TrendBadge(color:)`). Without it
/// those draw `Status.positive`; the cards that build them inside (`CashFlowCard`,
/// `ComparisonCard`, `HoldingCard`, `MetricCard`) take no colour and stay the system green, the
/// owner's choice. Money out is `AppColors.Text.primary`, deliberately not red. `nonisolated`:
/// services and insights read them off the main actor, as they read DesignKit's tokens.
extension Color {
    /// Money in: Tenra's own green, RGB(0.13, 0.70, 0.37).
    nonisolated static let income = Color(red: 0.13, green: 0.70, blue: 0.37) // design-lint:ignore Tenra's own colour token, defined once here
    /// Money in as text: the green made readable (4.5:1 on the page).
    nonisolated static let incomeText = AppColors.readable(.income)
    /// An internal transfer: cyan-teal.
    nonisolated static let transfer = Color(red: 0.0, green: 0.75, blue: 0.85) // design-lint:ignore Tenra's own colour token, defined once here
}

enum DesignKitBridge {
    /// Carries the resolved formats into DesignKit's amount configuration. Called at launch
    /// and again whenever the person changes a format.
    static func apply(_ formats: ResolvedFormats) {
        AmountDisplayConfiguration.shared = amountConfiguration(formats)
        // MonthCalendar's week label (no year) and DateRangePickerSheet (with year).
        DesignKitDateFormat.day = { DateFormatters.day($0, includeYear: $1, abbreviated: true) }
    }

    /// DesignKit's amount configuration for `formats`, the rest of `base` kept: what `apply`
    /// installs, and the samples of Settings › Dates and amounts (an option before it is chosen).
    static func amountConfiguration(
        _ formats: ResolvedFormats,
        base: AmountDisplayConfiguration = .shared
    ) -> AmountDisplayConfiguration {
        var amounts = base
        amounts.decimalSeparator = formats.decimalSeparator
        amounts.thousandsSeparator = formats.groupingSeparator
        amounts.secondaryGroupingSize = formats.secondaryGroupingSize
        // Tenra always applies the resolved separators (the region's or the chosen ones), so
        // abbreviated amounts and chart labels follow them instead of the locale's.
        amounts.separatorsOverrideLocale = true
        amounts.symbolPosition = formats.symbol == .before ? .before : .after
        switch formats.cents {
        case .whenPresent: amounts.fractions = .whenPresent
        case .always: amounts.fractions = .always
        case .never: amounts.fractions = .never
        }
        return amounts
    }

    /// Call once from `TenraApp.init()`, before any view renders.
    static func configure() {
        // Inter comes from DesignKit's bundle (Tenra's own copy and UIAppFonts were removed).
        // The accent stays DesignKit's default, system indigo (= Tenra's AccentColor).
        DesignKitFonts.registerIfNeeded()
        // Every symbol DesignKit draws by name is Phosphor's pair for it (the owner's decision of
        // 2026-12-09); names stay Apple's in code and data. Needs the DesignKitPhosphor product,
        // linked in this target and in TenraWidgets, which sets the same in its entry point.
        DesignKitTheme.symbols = .phosphor
        // Cards, sections, chips, tiles and icon plates are a grey fill, not Liquid Glass (the
        // owner's review of 2026-12-21). Controls and the chrome over content stay glass;
        // Home over a gradient or a wallpaper and the year in review keep glass cards.
        DesignKitTheme.surface = .fill
        // Ten is a drop of glass (DesignKit 9.18.0, the owner's choice of 2026-12-23) until the
        // person picks another look in the wardrobe (TenWardrobeStore.look). `.particles` is the
        // sphere he was until 1.13.
        DesignKitTheme.creature = TenWardrobeStore.storedLook() ?? .drop
        // Amounts in the reader's own number format (the owner's decision of 2026-11-05):
        // DesignKit's default is a fixed "." and " " for every language.
        apply(FormatSettings.snapshot)
        DesignKitLogoLoader.loader = { brandName in
            await LogoService.shared.logoImage(brandName: brandName)
        }
        // IconPicker's Photo tab (DesignKit 8.5.0): the square the person cropped is kept as a
        // file and named "photo:<uuid>" (UserLogoStore), which the logo loader above reads.
        DesignKitIconPhotos.save = { image in
            let key = await Task.detached(priority: .userInitiated) {
                UserLogoStore.save(image)
            }.value
            return key.map { .brandService($0) }
        }
        DesignKitIconPhotos.isPhoto = { UserLogoStore.isPhoto($0) }
        DesignKitCurrencyConverter.convert = { amount, from, to in
            await CurrencyConverter.convert(amount: amount, from: from, to: to)
        }
        DesignKitCurrencyConverter.convertSync = { amount, from, to in
            CurrencyConverter.convertSync(amount: amount, from: from, to: to)
        }
        // The icon picker's brands: Tenra's registry, by category; typed names try .com and .kz.
        DesignKitLogoCatalog.sections = {
            ServiceCategory.allCases.map { category in
                DesignKitLogoCatalog.Section(
                    title: category.localizedTitle,
                    entries: ServiceLogoRegistry.services(for: category).map {
                        DesignKitLogoCatalog.Entry(domain: $0.domain, name: $0.displayName)
                    }
                )
            }
        }
        DesignKitLogoCatalog.search = { query in
            ServiceLogoRegistry.search(query: query).map {
                DesignKitLogoCatalog.Entry(domain: $0.domain, name: $0.displayName)
            }
        }
        DesignKitLogoCatalog.domainSuffixes = ["com", "kz"]
    }
}

// MARK: - Category colours with Tenra's custom categories

extension AppColors.Data {
    /// Custom category colour when the user set one, else DesignKit's palette colour.
    /// Legacy O(N_cat) path — still used in cold/preview contexts. Prefer the
    /// store-backed overload below on the hot path.
    nonisolated static func color(for category: String, opacity: Double = 1.0, customCategories: [CustomCategory]) -> Color {
        if let custom = customCategories.first(where: { $0.name.lowercased() == category.lowercased() }) {
            return custom.color.opacity(opacity)
        }
        return color(for: category, opacity: opacity)
    }

    /// O(1) — looks up the custom category through TransactionStore.categoryIdByName
    /// and falls back to the deterministic palette by name hash.
    @MainActor
    static func color(for category: String, opacity: Double = 1.0, store: TransactionStore) -> Color {
        if let id = store.categoryIdByName[category.lowercased()],
           let custom = store.categoryById[id] {
            return custom.color.opacity(opacity)
        }
        return color(for: category, opacity: opacity)
    }
}

// MARK: - Brand logo registry

extension IconSource {
    /// Registry domain of a brand logo ("kaspi.kz"), resolving a stored alias or
    /// display name. nil for SF Symbols.
    var brandDomain: String? {
        guard case .brandService(let name) = self else { return nil }
        return ServiceLogoRegistry.resolveDomain(from: name).lowercased()
    }
}

// MARK: - Breakdown slices

extension DonutSlice {
    /// Category breakdown → ring slices, slivers folded into "Other"
    /// (DesignKit's `foldingSlivers`). Assumes `items` is ordered by amount descending.
    static func from(_ items: [CategoryBreakdownItem]) -> [DonutSlice] {
        foldingSlivers(items.map {
            DonutSlice(id: $0.id, amount: $0.amount, color: $0.color,
                       label: $0.categoryName, percentage: $0.percentage)
        })
    }

    /// Subcategory breakdown → opacity-stepped slices of `baseColor`.
    static func from(_ items: [SubcategoryBreakdownItem], baseColor: Color) -> [DonutSlice] {
        opacityStepped(items.map {
            DonutSlice(id: $0.id, amount: $0.amount, color: baseColor,
                       label: $0.name, percentage: $0.percentage)
        }, baseColor: baseColor)
    }
}

// MARK: - Budget progress

extension LimitProgress {
    /// A category budget as the ring of `AmountRow`'s `.limit` / `ProgressRingTile`.
    init(_ budget: BudgetProgress) {
        self.init(
            spent: budget.spent,
            limit: budget.budgetAmount,
            percentage: budget.percentage,
            isOverLimit: budget.isOverBudget
        )
    }
}

// MARK: - Stat card sparkline

/// Trend footer of `InsightsStatCard`: the recent tail of a `PeriodDataPoint` series.
struct InsightsStatTrend: View {
    /// Pass the full series — the card plots only its tail (see `periodLimit`).
    let points: [PeriodDataPoint]
    /// Which series the sparkline plots. `nil` hides it.
    let series: PeriodChartSeries?

    /// Periods drawn in the sparkline. At ~150pt wide a full 24-month window collapses
    /// into noise; the recent tail is what "is this normal for me?" actually asks about.
    /// The full history stays one tap away in the detail screen.
    private static let periodLimit = 6

    var body: some View {
        let visible = Array(points.suffix(Self.periodLimit))
        if let series, visible.count >= 2 {
            MiniSparkline(
                dataPoints: visible,
                series: series,
                lineWidth: 1.2,
                height: 24,
                endDotRadius: 2.5
            )
            .padding(.top, AppSpacing.xxs)
            .accessibilityHidden(true)
        }
    }
}

extension InsightsStatCard where Trend == InsightsStatTrend {
    /// Stat card with the trend behind the number — the sparkline answers "is this normal
    /// for me?" without a tap. Needs ≥2 points to show anything.
    init(
        title: String,
        amount: Double,
        currency: String,
        color: Color = AppColors.Text.primary,
        previous: Double? = nil,
        upIsGood: Bool = true,
        trendPoints: [PeriodDataPoint],
        trendSeries: PeriodChartSeries?
    ) {
        self.init(title: title, amount: amount, currency: currency, color: color,
                  previous: previous, upIsGood: upIsGood) {
            InsightsStatTrend(points: trendPoints, series: trendSeries)
        }
    }
}
