//
//  AssetEditView.swift
//  Tenra
//
//  A new asset, or changes to one (docs/domains/assets.md): icon, name, what it is worth today
//  and its currency in the hero; its kind; the purchase price and day (empty for an
//  inheritance or a gift); the person's share, the loan it was bought with and whether it counts
//  in net worth; the categories of
//  its rent and its upkeep, each with any of its subcategories, never the transactions another
//  asset already counts; for transport and other things, the depreciation a year (off by
//  default: the person sets it); its characteristics for an estimate by listings
//  (AssetAttributesSection, v19). A value changed here is a valuation of today (the sale price,
//  once sold). Changing the currency moves the purchase price and the valuations at today's rate, or
//  keeps the currency without one.
//

import SwiftUI

struct AssetEditView: View {
    let asset: Asset?
    /// Loan accounts the asset can be linked to (a mortgage, a car loan).
    let loanAccounts: [Account]
    let baseCurrency: String
    /// The categories rent and upkeep can come from, and the links other assets hold.
    var linkOptions: AssetLinkOptions = .empty
    /// A new asset bought with this loan (from the loan's screen or Ten's message about it).
    var initialLoanAccountId: String? = nil
    let onSave: (Asset) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var kind: AssetKind = .apartment
    @State private var iconSource: IconSource? = AssetKind.apartment.defaultIcon
    @State private var valueText = ""
    /// The value as the form opened, so an untouched value is not a new valuation.
    @State private var initialValueText = ""
    @State private var currency = ""
    @State private var purchaseText = ""
    /// The purchase price as the form opened.
    @State private var initialPurchaseText = ""
    @State private var purchaseDate = Date()
    /// 5…100.
    @State private var sharePercent = 100
    /// 0 (off)…50; only for transport and other things.
    @State private var depreciationPercent = 0
    /// Empty: no loan.
    @State private var loanAccountId = ""
    /// Off: the asset stays in its list but out of net worth and the totals.
    @State private var includeInNetWorth = true
    /// The yield of the person's share rather than of the whole asset (D2); offered below 100%.
    @State private var yieldOnShare = false
    @State private var note = ""
    /// Empty: no link; a subcategory left empty takes the whole category.
    @State private var incomeCategoryId = ""
    @State private var incomeSubcategoryIds: Set<String> = []
    /// The upkeep rows, one category (and its subcategories) each: tax, the building's fees,
    /// repairs (plan 2.3). A row without a category is left out.
    @State private var expenseDrafts: [LinkDraft] = [LinkDraft()]

    struct LinkDraft: Identifiable, Hashable {
        let id = UUID()
        var categoryId = ""
        var subcategoryIds: Set<String> = []
    }
    /// Where it is and what it is like, as typed.
    @State private var attributesDraft = AssetAttributesDraft()
    /// What the form opened with: with something changed a swipe does not close it.
    @State private var baseline = FormBaseline<[AnyHashable]>()

    /// A home or a car kept in the local currency (plan A8): they are often priced in dollars, and
    /// an asset in USD has its value in the base currency follow the rate every day.
    private var showsDollarHint: Bool {
        (kind.group == .realEstate || kind == .vehicle) && currency != "USD" && baseCurrency != "USD" && asset?.isSold != true
    }

    /// The icon the person picked; a kind's own follows the kind by itself.
    private var pickedIcon: IconSource? {
        iconSource == kind.defaultIcon ? nil : iconSource
    }

    /// Everything closing without saving would lose.
    private var fields: [AnyHashable] {
        [name, kind, pickedIcon, FormInput.number(valueText), currency, FormInput.number(purchaseText),
         purchaseDate, sharePercent, depreciationPercent, loanAccountId, includeInNetWorth, yieldOnShare, note,
         incomeCategoryId, incomeSubcategoryIds, expenseDrafts, attributesDraft]
    }

    var body: some View {
        EditSheetContainer(
            title: asset == nil ? String(localized: "asset.new") : String(localized: "asset.editTitle"),
            isSaveDisabled: !isValid,
            hasChanges: baseline.isChanged(fields),
            wrapInForm: false,
            onSave: save,
            onCancel: { dismiss() }
        ) {
            ScrollView {
                VStack(spacing: AppSpacing.lg) {
                    VStack(spacing: AppSpacing.sm) {
                        EditableHeroSection(
                            iconSource: $iconSource,
                            title: $name,
                            balance: $valueText,
                            currency: $currency,
                            titlePlaceholder: String(localized: "asset.namePlaceholder"),
                            config: .accountHero
                        )
                        Text(asset?.isSold == true ? String(localized: "asset.salePriceHint") : String(localized: "asset.valueHint"))
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.Text.secondary)
                            .multilineTextAlignment(.center)
                        if showsDollarHint {
                            Text(String(format: String(localized: "asset.dollarHint"), baseCurrency))
                                .font(AppTypography.caption)
                                .foregroundStyle(AppColors.Text.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }

                    // The row names the kind: a header with the same word would repeat it.
                    FormSection {
                        UniversalRow(
                            String(localized: "asset.kind"),
                            icon: "square.grid.2x2",
                            accessory: .menu($kind, options: AssetKind.allCases.map { (label: Self.title(of: $0), value: $0) })
                        )
                    }

                    FormSection(
                        header: String(localized: "asset.purchase"),
                        footer: String(localized: "asset.purchase.hint")
                    ) {
                        UniversalRow(
                            String(localized: "asset.purchasePrice"),
                            icon: "cart",
                            accessory: .textField($purchaseText, placeholder: "0", keyboard: .decimalPad)
                        )
                        if purchasePrice != nil {
                            UniversalRow(
                                String(localized: "asset.purchaseDate"),
                                icon: "calendar",
                                accessory: .date($purchaseDate, through: Date())
                            )
                        }
                    }

                    FormSection(
                        header: String(localized: "asset.ownership"),
                        footer: String(localized: "asset.ownership.hint")
                    ) {
                        UniversalRow(
                            String(localized: "asset.share"),
                            icon: "person.2",
                            accessory: .stepper($sharePercent, in: 5...100, step: 5, format: { AssetDetailView.percentText(Double($0) / 100) })
                        )
                        if !loanAccounts.isEmpty {
                            UniversalRow(
                                String(localized: "asset.loan"),
                                icon: "building.columns",
                                accessory: .picker($loanAccountId, options: [(label: String(localized: "asset.loan.none"), value: "")]
                                    + loanAccounts.map { (label: $0.name, value: $0.id) })
                            )
                        }
                        if sharePercent < 100 {
                            UniversalRow(
                                String(localized: "asset.yieldOnShare"),
                                icon: "percent",
                                accessory: .toggle($yieldOnShare)
                            )
                        }
                        UniversalRow(
                            String(localized: "asset.includeInNetWorth"),
                            icon: "chart.pie",
                            accessory: .toggle($includeInNetWorth)
                        )
                    }

                    if hasDepreciation {
                        FormSection(
                            header: String(localized: "asset.depreciation"),
                            footer: String(localized: "asset.depreciation.hint")
                        ) {
                            UniversalRow(
                                String(localized: "asset.depreciationRow"),
                                icon: "chart.line.downtrend.xyaxis",
                                accessory: .stepper($depreciationPercent, in: 0...50, step: 1, format: Self.depreciationText)
                            )
                        }
                    }

                    if !linkOptions.incomeCategories.isEmpty {
                        linkSection(
                            header: String(localized: "asset.rent"),
                            footer: String(localized: "asset.rent.hint"),
                            icon: "arrow.down.circle",
                            categories: linkOptions.incomeCategories,
                            categoryId: $incomeCategoryId,
                            subcategoryIds: $incomeSubcategoryIds,
                            overlaps: incomeOverlaps
                        )
                    }
                    if !linkOptions.expenseCategories.isEmpty {
                        ForEach($expenseDrafts) { $draft in
                            linkSection(
                                header: draft.id == expenseDrafts.first?.id ? String(localized: "asset.upkeep") : nil,
                                footer: draft.id == expenseDrafts.last?.id ? String(localized: "asset.upkeep.hint") : nil,
                                icon: "wrench.and.screwdriver",
                                categories: linkOptions.expenseCategories,
                                categoryId: $draft.categoryId,
                                subcategoryIds: $draft.subcategoryIds,
                                overlaps: overlaps(draft)
                            )
                        }
                        if canAddUpkeep {
                            DSButton(String(localized: "asset.upkeep.add"), systemImage: "plus", appearance: .flat) {
                                expenseDrafts.append(LinkDraft())
                            }
                        }
                    }

                    AssetAttributesSection(kind: kind, draft: $attributesDraft)

                    // The row names it: a header with the same word would repeat it.
                    FormSection {
                        UniversalRow(
                            String(localized: "asset.note"),
                            icon: "text.alignleft",
                            accessory: .textField($note, placeholder: String(localized: "moneyEntry.notePlaceholder"))
                        )
                    }
                }
                .screenPadding()
                .padding(.top, AppSpacing.md)
                .animation(AppAnimation.smooth, value: purchasePrice != nil)
                .animation(AppAnimation.smooth, value: hasDepreciation)
                .animation(AppAnimation.smooth, value: incomeCategoryId)
                .animation(AppAnimation.smooth, value: expenseDrafts)
                .animation(AppAnimation.smooth, value: kind)
                .animation(AppAnimation.smooth, value: sharePercent < 100)
            }
        }
        .onAppear {
            fill()
            baseline.set(fields)
        }
        .onChange(of: kind) { old, new in
            // An icon the person did not pick follows the kind.
            if iconSource == nil || iconSource == old.defaultIcon {
                iconSource = new.defaultIcon
            }
        }
        // A subcategory belongs to its category: another category keeps only its own.
        .onChange(of: incomeCategoryId) {
            incomeSubcategoryIds = incomeSubcategoryIds.filter { linkOptions.has(subcategory: $0, in: incomeCategoryId) }
        }
        .onChange(of: expenseDrafts.map(\.categoryId)) {
            for index in expenseDrafts.indices {
                let categoryId = expenseDrafts[index].categoryId
                let kept = expenseDrafts[index].subcategoryIds.filter { linkOptions.has(subcategory: $0, in: categoryId) }
                if kept != expenseDrafts[index].subcategoryIds {
                    expenseDrafts[index].subcategoryIds = kept
                }
            }
        }
    }

    /// A category and, when it has any, its subcategories as chips, several at once ("Whole
    /// category" while none is picked); under them, what is wrong when another asset already
    /// counts these transactions.
    @ViewBuilder
    private func linkSection(
        header: String?,
        footer: String?,
        icon: String,
        categories: [AssetLinkOptions.Item],
        categoryId: Binding<String>,
        subcategoryIds: Binding<Set<String>>,
        overlaps: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            FormSection(header: header, footer: footer) {
                UniversalRow(
                    String(localized: "asset.link.category"),
                    icon: icon,
                    accessory: .picker(categoryId, options: [(label: String(localized: "asset.link.none"), value: "")]
                        + categories.map { (label: $0.name, value: $0.id) })
                )
                if let subcategories = linkOptions.subcategories[categoryId.wrappedValue], !subcategories.isEmpty {
                    let names = Dictionary(subcategories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
                    ChipPicker(
                        String(localized: "asset.link.subcategory"),
                        options: subcategories.map(\.id),
                        selection: subcategoryIds,
                        allTitle: String(localized: "asset.link.wholeCategory"),
                        inset: AppSpacing.lg
                    ) { id in
                        names[id] ?? id
                    }
                }
            }
            if overlaps {
                InlineStatusText(message: String(localized: "asset.link.taken"), type: .error)
            }
        }
    }

    // MARK: - Values

    private static func amount(_ text: String) -> Double? {
        guard let parsed = AmountFormatter.parse(text), parsed > 0 else { return nil }
        return NSDecimalNumber(decimal: parsed).doubleValue
    }

    private var value: Double? { Self.amount(valueText) }
    private var purchasePrice: Double? { Self.amount(purchaseText) }

    /// Homes and land keep their last valuation (archive/plans/plan-assets.md §4); a car or a thing may lose
    /// value by a rule.
    private var hasDepreciation: Bool { kind.group != .realEstate }

    /// "Off", or "15% a year".
    private static func depreciationText(_ percent: Int) -> String {
        percent == 0
            ? String(localized: "asset.depreciation.off")
            : String(format: String(localized: "asset.depreciationValue"), AssetDetailView.percentText(Double(percent) / 100))
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (value != nil || purchasePrice != nil)
            && !incomeOverlaps && !expenseDrafts.contains(where: overlaps)
    }

    private var incomeLink: AssetCategoryLink? {
        Self.link(incomeCategoryId, incomeSubcategoryIds)
    }

    /// The upkeep links: the rows with a category, one link a category (a category picked
    /// twice merges its subcategories; the whole category wins).
    private var expenseLinks: [AssetCategoryLink] {
        var result: [AssetCategoryLink] = []
        for draft in expenseDrafts where !draft.categoryId.isEmpty {
            if let index = result.firstIndex(where: { $0.categoryId == draft.categoryId }) {
                let merged: Set<String> = result[index].isWholeCategory || draft.subcategoryIds.isEmpty
                    ? []
                    : Set(result[index].subcategoryIds).union(draft.subcategoryIds)
                result[index] = AssetCategoryLink(categoryId: draft.categoryId, subcategoryIds: merged.sorted())
            } else if let link = Self.link(draft.categoryId, draft.subcategoryIds) {
                result.append(link)
            }
        }
        return result
    }

    /// Another row while every row has a category and some category is left.
    private var canAddUpkeep: Bool {
        expenseDrafts.allSatisfy { !$0.categoryId.isEmpty } && expenseDrafts.count < linkOptions.expenseCategories.count
    }

    /// The subcategories sorted: the same pick saves the same link.
    private static func link(_ categoryId: String, _ subcategoryIds: Set<String>) -> AssetCategoryLink? {
        categoryId.isEmpty ? nil : AssetCategoryLink(categoryId: categoryId, subcategoryIds: subcategoryIds.sorted())
    }

    /// The days this asset is held as the form stands: from the purchase day (with a purchase
    /// price) to its sale.
    private var heldPeriod: AssetValuationMath.HeldPeriod {
        AssetValuationMath.HeldPeriod(
            start: purchasePrice == nil ? nil : Calendar.current.startOfDay(for: purchaseDate),
            end: asset?.soldAt
        )
    }

    /// Another asset held on the same days counts these transactions already
    /// (AssetValuationMath.overlaps): a car sold before this one was bought does not.
    private var incomeOverlaps: Bool {
        incomeLink.map { link in
            linkOptions.takenIncome.contains { AssetValuationMath.overlaps($0.link, held: $0.held, link, held: heldPeriod) }
        } ?? false
    }

    /// An upkeep row another asset held on the same days already counts.
    private func overlaps(_ draft: LinkDraft) -> Bool {
        Self.link(draft.categoryId, draft.subcategoryIds).map { link in
            linkOptions.takenExpense.contains { AssetValuationMath.overlaps($0.link, held: $0.held, link, held: heldPeriod) }
        } ?? false
    }

    static func title(of kind: AssetKind) -> String {
        switch kind {
        case .apartment: return String(localized: "asset.kind.apartment")
        case .house: return String(localized: "asset.kind.house")
        case .land: return String(localized: "asset.kind.land")
        case .commercial: return String(localized: "asset.kind.commercial")
        case .vehicle: return String(localized: "asset.kind.vehicle")
        case .other: return String(localized: "asset.kind.other")
        }
    }

    private func fill() {
        attributesDraft = AssetAttributesDraft(asset?.attributes ?? AssetAttributes(), defaultCountry: AssetAttributesDraft.phoneCountry)
        guard let asset else {
            currency = baseCurrency
            loanAccountId = initialLoanAccountId ?? ""
            if let loan = loanAccounts.first(where: { $0.id == initialLoanAccountId }) {
                // In the loan's currency, as the purchase most likely was.
                currency = loan.currency
            }
            return
        }
        name = asset.name
        kind = asset.kind
        iconSource = asset.displayIcon
        // What it is worth today: the depreciation estimate, when it has a rule.
        if AssetValuationMath.currentValue(of: asset) != nil {
            valueText = AmountInputFormatting.bindingString(for: AssetValuationMath.summary(of: asset).value)
        }
        initialValueText = valueText
        currency = asset.currency
        purchaseText = asset.purchasePrice.map { AmountInputFormatting.bindingString(for: $0) } ?? ""
        initialPurchaseText = purchaseText
        purchaseDate = asset.purchaseDate ?? Date()
        sharePercent = min(100, max(5, Int((asset.ownershipShare * 100).rounded())))
        depreciationPercent = min(50, max(0, Int(((asset.depreciationPerYear ?? 0) * 100).rounded())))
        loanAccountId = asset.linkedLoanAccountId ?? ""
        includeInNetWorth = asset.includeInNetWorth
        yieldOnShare = asset.yieldOnShare
        note = asset.note ?? ""
        incomeCategoryId = asset.incomeLink?.categoryId ?? ""
        incomeSubcategoryIds = Set(asset.incomeLink?.subcategoryIds ?? [])
        expenseDrafts = asset.expenseLinks.isEmpty
            ? [LinkDraft()]
            : asset.expenseLinks.map { LinkDraft(categoryId: $0.categoryId, subcategoryIds: Set($0.subcategoryIds)) }
    }

    // MARK: - Save

    private func save() {
        guard isValid else { return }
        let today = Date()
        var result = asset ?? Asset(name: "", kind: kind, currency: currency)
        result.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.kind = kind
        // The kind's own icon is not kept: it follows the kind.
        result.iconSource = iconSource == kind.defaultIcon ? nil : iconSource
        result.ownershipShare = Double(sharePercent) / 100
        result.depreciationPerYear = hasDepreciation && depreciationPercent > 0 ? Double(depreciationPercent) / 100 : nil
        result.linkedLoanAccountId = loanAccountId.isEmpty ? nil : loanAccountId
        result.includeInNetWorth = includeInNetWorth
        result.yieldOnShare = sharePercent < 100 && yieldOnShare
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        result.note = trimmedNote.isEmpty ? nil : trimmedNote
        result.incomeLink = incomeLink
        result.expenseLinks = expenseLinks
        result.attributes = attributesDraft.attributes(for: kind, over: asset?.attributes ?? AssetAttributes())

        // Kept in the asset's currency: the purchase price and the valuations move to the new
        // one at today's rate, or the currency stays when there is no rate to move them at.
        result.currency = currency
        if let asset, asset.currency != currency {
            let moved = AssetEditing.moved(asset) { amount in
                CurrencyConverter.convertSync(amount: amount, from: asset.currency, to: currency)
            }
            if let moved {
                result.valuations = moved.valuations
                result.purchasePrice = moved.purchasePrice
            } else {
                result.currency = asset.currency
            }
        }

        // A field left as it was keeps the stored (and moved) amount.
        if purchaseText != initialPurchaseText {
            result.purchasePrice = purchasePrice
        }
        result.purchaseDate = result.purchasePrice == nil ? nil : Calendar.current.startOfDay(for: purchaseDate)

        if let value, valueText != initialValueText {
            result = AssetEditing.applying(value: value, to: result, isNew: asset == nil, today: today)
        }
        HapticManager.success()
        onSave(result)
        dismiss()
    }
}

#Preview("Asset Edit - New") {
    AssetEditView(asset: nil, loanAccounts: [], baseCurrency: "KZT", onSave: { _ in })
}

/// What the asset form offers for rent and upkeep: the income and expense categories, their
/// subcategories, and the links the other assets hold (a link may not overlap one of them).
struct AssetLinkOptions {
    struct Item: Hashable {
        let id: String
        let name: String
    }

    var incomeCategories: [Item] = []
    var expenseCategories: [Item] = []
    /// By category id, in the category's own order.
    var subcategories: [String: [Item]] = [:]
    var takenIncome: [Taken] = []
    var takenExpense: [Taken] = []

    /// Another asset's link and the days it holds it.
    struct Taken {
        let link: AssetCategoryLink
        let held: AssetValuationMath.HeldPeriod
    }

    static let empty = AssetLinkOptions()

    /// `subcategoryId` is one of the category's.
    func has(subcategory subcategoryId: String, in categoryId: String) -> Bool {
        subcategories[categoryId]?.contains { $0.id == subcategoryId } == true
    }

    static func make(store: TransactionStore, assets: AssetStore, excluding assetId: String?) -> AssetLinkOptions {
        func items(_ type: TransactionType) -> [Item] {
            store.categories.filter { $0.type == type }.map { Item(id: $0.id, name: $0.name) }
        }
        var subcategories: [String: [Item]] = [:]
        for category in store.categories {
            let list = (store.subcategoryIdsByCategoryId[category.id] ?? [])
                .compactMap { store.subcategoryById[$0] }
                .map { Item(id: $0.id, name: $0.name) }
            if !list.isEmpty { subcategories[category.id] = list }
        }
        let taken = assets.takenLinks(excluding: assetId)
        return AssetLinkOptions(
            incomeCategories: items(.income),
            expenseCategories: items(.expense),
            subcategories: subcategories,
            takenIncome: taken.income,
            takenExpense: taken.expense
        )
    }
}
