//
//  AssistantInlineTokens.swift
//  Tenra
//
//  The `ten:` links of Ten's reply text as DesignKit's InlineTokens (docs/plans/
//  2026-12-11-ten-reply-ui.md §4): a category, a subcategory, an account or a merchant as a
//  capsule with its icon in its colour and its name as the person wrote it, a day in the app's
//  date format, an amount and a change from a tool result, a screen as an action link. The
//  names, icons and colours come from the store by id, never from the model's text; a link that
//  names nothing the phone knows stays the model's words. A tap on a capsule or an action opens
//  its screen in the assistant's stack (AssistantView's openURL).
//

import SwiftUI
import UIKit

@MainActor
struct AssistantInlineTokens {
    let store: TransactionStore
    let results: [String: JSONValue]

    /// The token a link of the reply stands for: nil for an ordinary link (a web page), the
    /// link's own words for a `ten:` link that names nothing the phone can show.
    func token(for url: URL) -> InlineToken? {
        guard url.scheme?.lowercased() == AgentInlineReference.scheme else { return nil }
        return resolved(url) ?? .plain
    }

    private func resolved(_ url: URL) -> InlineToken? {
        guard let reference = AgentInlineReference(url: url) else { return nil }
        switch reference {
        case .category(let id):
            guard let category = store.categoryById[id] else { return nil }
            return chip(category.name, icon: category.iconSource, tint: category.color,
                        kind: String(localized: "assistant.inline.category", defaultValue: "category"))
        case .subcategory(let id):
            guard let subcategory = store.subcategoryById[id] else { return nil }
            let parent = parentCategory(of: id)
            let title = parent.map { "\($0.name) › \(subcategory.name)" } ?? subcategory.name
            return chip(title, icon: parent?.iconSource, tint: parent?.color ?? AppColors.accent,
                        kind: String(localized: "assistant.inline.subcategory", defaultValue: "subcategory"))
        case .account(let id):
            guard let account = store.accountById[id] else { return nil }
            return chip(account.name, icon: account.iconSource ?? .sfSymbol("creditcard"), tint: AppColors.Text.secondary,
                        kind: String(localized: "assistant.inline.account", defaultValue: "account"))
        case .merchant(let name):
            return chip(name, icon: .brandService(name), tint: AppColors.Text.secondary,
                        kind: String(localized: "assistant.inline.merchant", defaultValue: "merchant"))
        case .date(let day):
            guard let date = FastDateParser.date(from: day) else { return nil }
            return .chip(DateFormatters.displayDateOmittingCurrentYear(date), symbol: "calendar", tint: AppColors.Text.secondary)
        case .amount(let source, let path):
            guard let figure = AgentInlineReference.figure(source: source, path: path, results: results) else { return nil }
            return .value(text(of: figure))
        case .change(let source, let path, let riseIsGood):
            guard let figure = AgentInlineReference.figure(source: source, path: path, results: results),
                  case .percent(let percent) = figure else { return nil }
            let direction: TrendBadge.Direction = percent > 0.05 ? .up : percent < -0.05 ? .down : .flat
            let good = direction == .flat ? nil : (direction == .up) == riseIsGood
            let color = good.map { $0 ? Color.income : AppColors.Status.negative } ?? AppColors.Text.secondary
            let figureText = NumberDisplay.decimal(abs(percent), fractionDigits: 0...1) + "%"
            return .trend(figureText, direction: direction, color: color)
        case .open(let destination, let targetId):
            // The link's own words are its title; a destination with no screen stays text.
            guard AssistantRoute(destination: destination, targetId: targetId) != nil else { return nil }
            return .link()
        }
    }

    /// Brand names the reply's capsules show a logo for: loaded before the reply is drawn again.
    static func brands(in texts: [String], store: TransactionStore) -> [String] {
        var brands: [String] = []
        let pattern = /\]\((ten:[^)\s]+)\)/
        for text in texts {
            for match in text.matches(of: pattern) {
                guard let url = URL(string: String(match.1)), let reference = AgentInlineReference(url: url) else { continue }
                switch reference {
                case .merchant(let name): brands.append(name)
                case .account(let id):
                    if case .brandService(let brand) = store.accountById[id]?.iconSource { brands.append(brand) }
                case .category(let id):
                    if case .brandService(let brand) = store.categoryById[id]?.iconSource { brands.append(brand) }
                default: break
                }
            }
        }
        return Array(Set(brands))
    }

    /// The route a tapped `ten:` link opens; nil for a link that leads nowhere.
    static func route(for url: URL, store: TransactionStore) -> AssistantRoute? {
        guard let reference = AgentInlineReference(url: url) else { return nil }
        switch reference {
        case .category(let id): return store.categoryById[id] == nil ? nil : .category(id)
        case .subcategory(let id):
            return store.subcategoryIdsByCategoryId.first { $0.value.contains(id) }.map { .history(categoryId: $0.key) }
        case .account(let id): return store.accountById[id] == nil ? nil : .account(id)
        case .open(let destination, let targetId): return AssistantRoute(destination: destination, targetId: targetId)
        case .merchant, .date, .amount, .change: return nil
        }
    }

    // MARK: - Pieces

    private func chip(_ title: String, icon: IconSource?, tint: Color, kind: String) -> InlineToken {
        let label = "\(title), \(kind)"
        switch icon {
        case .sfSymbol(let symbol):
            return .chip(title, symbol: symbol, tint: tint, accessibilityLabel: label)
        case .brandService(let brand):
            if let logo = LogoService.shared.cachedLogo(brandName: brand).flatMap(Self.inlineLogo) {
                return .chip(title, image: Image(uiImage: logo), tint: tint, accessibilityLabel: label)
            }
            return .chip(title, symbol: "storefront", tint: tint, accessibilityLabel: label)
        case nil:
            return .chip(title, tint: tint, accessibilityLabel: label)
        }
    }

    private func parentCategory(of subcategoryId: String) -> CustomCategory? {
        store.subcategoryIdsByCategoryId.first { $0.value.contains(subcategoryId) }.flatMap { store.categoryById[$0.key] }
    }

    private func text(of figure: AgentInlineReference.Figure) -> String {
        switch figure {
        case .amount(let amount, let currency): Formatting.formatCurrencySmart(amount, currency: currency)
        case .percent(let percent): NumberDisplay.decimal(percent, fractionDigits: 0...1) + "%"
        case .count(let count): NumberDisplay.decimal(count, fractionDigits: 0)
        }
    }

    /// A logo the size of a line's capital letters, its corners rounded like an icon tile.
    private static func inlineLogo(_ image: UIImage) -> UIImage? {
        let side = UIFont.preferredFont(forTextStyle: .body).capHeight * 1.35 // design-lint:ignore a logo sized to the line's letters, not a layout value
        let size = CGSize(width: side, height: side)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: side * 0.28).addClip() // design-lint:ignore an icon tile's corner in proportion to its side
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        .withBaselineOffset(fromBottom: side * 0.12)
    }
}
