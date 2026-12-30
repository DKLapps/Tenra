//
//  MerchantCategoriesView.swift
//  Tenra
//
//  Settings › Automatic recording › Merchant categories: the merchants the Wallet
//  automation remembered, each with its category and subcategory. Points the person combined
//  into one brand (MerchantGroupStore) show as one row, the brand, which opens its points
//  (MerchantBrandView). Tap a merchant to open its screen (MerchantDetailView), whose Edit
//  reassigns them (MerchantCategoryEditView); touch and hold to forget it. The system search
//  finds a merchant by the bank's text, the name the person gave it, its brand's name and its
//  category and subcategories.
//

import SwiftUI

struct MerchantCategoriesView: View {
    let transactionsViewModel: TransactionsViewModel
    let categoriesViewModel: CategoriesViewModel
    let accountsViewModel: AccountsViewModel

    @State private var memory = MerchantCategoryMemory.shared
    /// The brands: the list follows every merge and split.
    @State private var groups = MerchantGroupStore.shared
    @State private var opened: Destination?
    @State private var searchText = ""
    /// Settings › Appearance and formats › "Merchant logos" (on by default), as on the merchant's transaction rows.
    @AppStorage(MerchantLogoStore.enabledKey) private var showsMerchantLogos = true

    enum Destination: Hashable {
        case merchant(MerchantCategoryMemory.Merchant)
        /// A brand's id (MerchantGroupStore.Group).
        case brand(String)
    }

    /// One row of the list: a merchant of its own, or a brand with the remembered points of it.
    private enum Item: Identifiable {
        case merchant(MerchantCategoryMemory.Merchant)
        case brand(MerchantGroupStore.Group, points: [MerchantCategoryMemory.Merchant])

        var id: String {
            switch self {
            case .merchant(let merchant): merchant.id
            case .brand(let group, _): "brand." + group.id
            }
        }
    }

    private var style: MerchantRowStyle {
        MerchantRowStyle(categoriesViewModel: categoriesViewModel, showsLogos: showsMerchantLogos)
    }

    private var query: String {
        CategorySuggestionService.normalizedMerchant(searchText)
    }

    /// The remembered merchants, the points of a brand folded into its row, by name.
    private var items: [Item] {
        var singles: [MerchantCategoryMemory.Merchant] = []
        var brandPoints: [String: [MerchantCategoryMemory.Merchant]] = [:]
        var brands: [String: MerchantGroupStore.Group] = [:]
        for merchant in memory.merchants {
            if let group = groups.group(forKey: merchant.id) {
                brands[group.id] = group
                brandPoints[group.id, default: []].append(merchant)
            } else {
                singles.append(merchant)
            }
        }
        let style = style
        var all: [(title: String, item: Item)] = singles.map { merchant in
            (title: style.title(of: merchant.displayName), item: Item.merchant(merchant))
        }
        for group in brands.values {
            all.append((title: groups.displayName(of: group), item: Item.brand(group, points: brandPoints[group.id] ?? [])))
        }
        return all
            .filter { matches($0.item, title: $0.title) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            .map(\.item)
    }

    private func matches(_ item: Item, title: String) -> Bool {
        guard !query.isEmpty else { return true }
        let texts: [String]
        switch item {
        case .merchant(let merchant):
            texts = [title] + style.searchTexts(of: merchant)
        case .brand(let group, let points):
            texts = [title]
                + group.members.compactMap { group.memberNames[$0] }.map(style.title(of:))
                + points.flatMap(style.searchTexts(of:))
        }
        return texts.contains { CategorySuggestionService.normalizedMerchant($0).contains(query) }
    }

    var body: some View {
        Group {
            if memory.merchants.isEmpty {
                EmptyState(
                    icon: "wallet.pass",
                    title: String(localized: "settings.merchants.emptyTitle"),
                    description: String(localized: "settings.merchants.emptyMessage")
                )
            } else {
                let shown = items
                if shown.isEmpty {
                    EmptyState(
                        icon: "magnifyingglass",
                        title: String(localized: "picker.noResults"),
                        description: String(localized: "settings.merchants.noResults")
                    )
                } else {
                    // DesignKit 8.0.0: a glass section on the page (a List before).
                    ScrollView {
                        FormSection(footer: String(localized: "settings.merchants.footer")) {
                            ForEach(shown) { item in
                                row(item) // section-rows-lint:ignore MerchantListRow wraps UniversalRow, which pads itself
                            }
                        }
                        .screenPadding()
                        .padding(.vertical, AppSpacing.md)
                    }
                }
            }
        }
        .navigationTitle(String(localized: "settings.merchants.title"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always))
        .navigationDestination(item: $opened) { destination in
            switch destination {
            case .merchant(let merchant):
                MerchantDetailView(
                    merchant: merchant.displayName,
                    transactionsViewModel: transactionsViewModel,
                    categoriesViewModel: categoriesViewModel,
                    accountsViewModel: accountsViewModel
                )
            case .brand(let groupId):
                MerchantBrandView(
                    groupId: groupId,
                    transactionsViewModel: transactionsViewModel,
                    categoriesViewModel: categoriesViewModel,
                    accountsViewModel: accountsViewModel
                )
            }
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func row(_ item: Item) -> some View {
        switch item {
        case .merchant(let merchant):
            MerchantListRow(
                title: style.title(of: merchant.displayName),
                subtitle: style.assignment(of: merchant),
                icon: style.icon(names: [merchant.displayName], categoryId: merchant.categoryId),
                identifier: "merchants.row.\(merchant.id)"
            ) {
                opened = .merchant(merchant)
            } onForget: {
                memory.forget(merchantId: merchant.id)
            }
        case .brand(let group, let points):
            let names = group.members.compactMap { group.memberNames[$0] }
            MerchantListRow(
                title: groups.displayName(of: group),
                subtitle: brandSubtitle(group, points: points),
                icon: style.icon(names: names + points.map(\.displayName), categoryId: points.first?.categoryId),
                identifier: "merchants.brand.\(group.id)"
            ) {
                opened = .brand(group.id)
            }
        }
    }

    /// "Category · Points: 3": the category when every remembered point shares it.
    private func brandSubtitle(_ group: MerchantGroupStore.Group, points: [MerchantCategoryMemory.Merchant]) -> String {
        let count = String(format: String(localized: "merchant.points.count"), group.members.count)
        let categoryIds = Set(points.map(\.categoryId))
        guard categoryIds.count == 1, let id = categoryIds.first, let category = style.expenseCategory(id: id) else {
            return count
        }
        return [category.name, count].joined(separator: " · ")
    }
}

// MARK: - Shared row

/// A row of the Wallet merchants list and of a brand's points (MerchantBrandView): the
/// merchant's logo or category, its name and a line under it; a tap opens it, a long press
/// forgets a remembered merchant.
struct MerchantListRow: View {
    let title: String
    let subtitle: String?
    let icon: IconConfig
    let identifier: String
    let onOpen: () -> Void
    var onForget: (() -> Void)?

    var body: some View {
        Button(action: onOpen) {
            UniversalRow(leadingIcon: icon) {
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text(title)
                        .font(AppTypography.h4)
                        .fontWeight(.medium)
                        .foregroundStyle(AppColors.Text.primary)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(AppTypography.bodySmall)
                            .foregroundStyle(AppColors.Text.secondary)
                    }
                }
            } trailing: {
                DisclosureChevron()
            }
            // Inside the label: the whole row opens the merchant, not only its text.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
        // The button keeps the row's divider inset to itself: the 44 pt tile and its space.
        .rowDividerInset(AppIconSize.Tile.sm + AppSpacing.md)
        // A long press forgets the merchant (DesignKit 8.0.0: no swipe actions).
        .contextMenu {
            if let onForget {
                Button(role: .destructive) {
                    HapticManager.warning()
                    onForget()
                } label: {
                    Label(String(localized: "settings.merchants.forget"), symbol: "trash")
                }
            }
        }
    }
}

/// How the merchants lists name and draw a merchant.
@MainActor
struct MerchantRowStyle {
    let categoriesViewModel: CategoriesViewModel
    let showsLogos: Bool

    /// The name the person gave the merchant, else the bank's text cleaned up.
    func title(of bankText: String) -> String {
        MerchantLogoStore.shared.customName(forDescription: bankText) ?? MerchantName.displayName(bankText)
    }

    func expenseCategory(id: String) -> CustomCategory? {
        categoriesViewModel.customCategories.first { $0.id == id && $0.type == .expense }
    }

    /// "Category · Subcategory", or that the category was deleted (the merchant is then asked
    /// about again, until reassigned here).
    func assignment(of merchant: MerchantCategoryMemory.Merchant) -> String {
        guard let category = expenseCategory(id: merchant.categoryId) else {
            return String(localized: "settings.merchants.categoryDeleted")
        }
        let names = subcategoryNames(of: merchant)
        guard !names.isEmpty else { return category.name }
        return ([category.name] + [names.joined(separator: ", ")]).joined(separator: " · ")
    }

    /// What the search reads besides the name: the bank's text, the category, the subcategories.
    func searchTexts(of merchant: MerchantCategoryMemory.Merchant) -> [String] {
        [merchant.displayName, title(of: merchant.displayName)]
            + [expenseCategory(id: merchant.categoryId)?.name].compactMap { $0 }
            + subcategoryNames(of: merchant)
    }

    private func subcategoryNames(of merchant: MerchantCategoryMemory.Merchant) -> [String] {
        let ids = Set(merchant.subcategoryIds ?? [])
        return categoriesViewModel.subcategories.filter { ids.contains($0.id) }.map(\.name)
    }

    /// The first logo of `names`, found or picked (when logos are on), as the transaction rows
    /// show it; else plated like the category filter rows: the icon in the category's colour on
    /// a pale circle of it; no category shows the neutral folder. 44 pt (`Tile.sm`), the size of
    /// the accounts, deposits and categories lists.
    func icon(names: [String], categoryId: String?) -> IconConfig {
        let category = categoryId.flatMap(expenseCategory(id:))
        if showsLogos,
           let logo = names.lazy.compactMap({ MerchantLogoStore.shared.iconSource(forDescription: $0) }).first {
            return .custom(
                source: logo,
                style: .circle(
                    size: AppIconSize.Tile.sm,
                    tint: .original,
                    backgroundColor: category.map { AppColors.pale($0.color) } ?? AppColors.Status.neutralPale
                )
            )
        }
        if let category {
            return .custom(
                source: category.iconSource,
                style: .circle(
                    size: AppIconSize.Tile.sm,
                    tint: .monochrome(category.color),
                    backgroundColor: AppColors.pale(category.color)
                )
            )
        }
        return .custom(
            source: .sfSymbol("folder"),
            style: .circle(
                size: AppIconSize.Tile.sm,
                tint: .monochrome(AppColors.Text.secondary),
                backgroundColor: AppColors.Status.neutralPale
            )
        )
    }
}

#Preview {
    let coordinator = AppCoordinator()
    NavigationStack {
        MerchantCategoriesView(
            transactionsViewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel
        )
    }
    .environment(coordinator.transactionStore)
    .environment(TimeFilterManager())
}
