//
//  MerchantBrandView.swift
//  Tenra
//
//  A brand of the Wallet merchants list (MerchantCategoriesView): points the person combined
//  (MerchantGroupStore), "Zara" for "ZARA MEGA" and "ZARA DOSTYK PLAZA". "All points" opens the
//  brand's screen (MerchantDetailView, every point counted); each point opens the same screen
//  with its chip picked. Rows as in the merchants list (`MerchantListRow`); a remembered point is
//  forgotten by a long press, as there.
//

import SwiftUI

struct MerchantBrandView: View {
    /// The brand's id (MerchantGroupStore.Group).
    let groupId: String
    let transactionsViewModel: TransactionsViewModel
    let categoriesViewModel: CategoriesViewModel
    let accountsViewModel: AccountsViewModel

    @State private var memory = MerchantCategoryMemory.shared
    @State private var groups = MerchantGroupStore.shared
    /// The brand as last seen: a split on the brand's screen leaves the rows in place, each
    /// point then opening as a merchant of its own.
    @State private var lastSeen: MerchantGroupStore.Group?
    @State private var opened: Destination?
    @AppStorage(MerchantLogoStore.enabledKey) private var showsMerchantLogos = true

    private struct Destination: Hashable {
        /// The bank's text of the merchant to open.
        let merchant: String
        /// The point picked on its screen (a normalized merchant); nil: every point.
        let point: String?
    }

    private var group: MerchantGroupStore.Group? {
        groups.groups.first { $0.id == groupId } ?? lastSeen
    }

    private var style: MerchantRowStyle {
        MerchantRowStyle(categoriesViewModel: categoriesViewModel, showsLogos: showsMerchantLogos)
    }

    var body: some View {
        let group = group
        ScrollView {
            if let group {
                content(group)
                    .screenPadding()
                    .padding(.vertical, AppSpacing.md)
            }
        }
        .navigationTitle(group.map { groups.displayName(of: $0) } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $opened) { destination in
            MerchantDetailView(
                merchant: destination.merchant,
                transactionsViewModel: transactionsViewModel,
                categoriesViewModel: categoriesViewModel,
                accountsViewModel: accountsViewModel,
                initialPoint: destination.point
            )
        }
        .task(id: groups.groups.first { $0.id == groupId }) {
            if let current = groups.groups.first(where: { $0.id == groupId }) { lastSeen = current }
        }
    }

    private func content(_ group: MerchantGroupStore.Group) -> some View {
        let remembered = Dictionary(memory.merchants.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let names = group.members.compactMap { group.memberNames[$0] }
        let anchor = names.first ?? group.members.first ?? ""
        return VStack(alignment: .leading, spacing: AppSpacing.lg) {
            FormSection {
                MerchantListRow( // section-rows-lint:ignore wraps UniversalRow, which pads itself
                    title: String(localized: "merchant.points.all"),
                    subtitle: String(format: String(localized: "merchant.points.count"), group.members.count),
                    icon: style.icon(names: names, categoryId: group.members.lazy.compactMap { remembered[$0]?.categoryId }.first),
                    identifier: "merchantBrand.all"
                ) {
                    opened = Destination(merchant: anchor, point: nil)
                }
            }
            FormSection(header: String(localized: "merchant.points.header")) {
                ForEach(group.members, id: \.self) { key in
                    let known = remembered[key]
                    let name = group.memberNames[key] ?? known?.displayName ?? key
                    MerchantListRow( // section-rows-lint:ignore wraps UniversalRow, which pads itself
                        title: style.title(of: name),
                        subtitle: known.map(style.assignment(of:)),
                        icon: style.icon(names: [name], categoryId: known?.categoryId),
                        identifier: "merchantBrand.point.\(key)",
                        onOpen: { opened = Destination(merchant: name, point: key) },
                        onForget: known.map { merchant in { memory.forget(merchantId: merchant.id) } }
                    )
                }
            }
        }
    }
}

#Preview {
    let coordinator = AppCoordinator()
    NavigationStack {
        MerchantBrandView(
            groupId: "preview",
            transactionsViewModel: coordinator.transactionsViewModel,
            categoriesViewModel: coordinator.categoriesViewModel,
            accountsViewModel: coordinator.accountsViewModel
        )
    }
    .environment(coordinator.transactionStore)
    .environment(TimeFilterManager())
}
