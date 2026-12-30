import Testing
import SwiftUI
import UIKit
@testable import Tenra

/// Probe only (not for merge): the paged category screens in a tab bar and a stack.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MOCKUP_DIR"] != nil), .serialized)
struct ScrollEdgeMockupTests {
    private var dir: String { ProcessInfo.processInfo.environment["MOCKUP_DIR"] ?? "/tmp" }

    private struct Host<Content: View>: View {
        @ViewBuilder let content: () -> Content
        @State private var tab = 1
        var body: some View {
            TabView(selection: $tab) {
                Tab("Главная", symbol: "house", value: 0) { Color.clear }
                Tab("Аналитика", symbol: "chart.bar", value: 1) {
                    NavigationStack(path: .constant([1])) {
                        Color.clear.navigationDestination(for: Int.self) { _ in content() }
                    }
                    .softScrollEdges()
                }
                Tab("Финансы", symbol: "wallet.bifold", value: 2) { Color.clear }
                Tab(value: 3, role: .search) { Color.clear } label: { Image(symbol: "face.smiling") }
            }
            .tabBarMinimizeBehavior(.onScrollDown)
        }
    }

    private func pages() -> [PeriodCategoryBreakdown] {
        let more: [(String, Double, Color, String)] = [
            ("Платёж по кредиту", 849_582.26, .orange, "creditcard"), ("Дом", 665_733.13, .indigo, "house"),
            ("Одежда", 534_730, .orange, "tshirt"), ("Еда вне дома", 193_083.96, .purple, "fork.knife"),
            ("Развлечения", 176_290, .red, "sparkles"), ("Продукты", 170_323, .green, "cart"),
            ("Подписки", 161_527.82, .red, "tv"), ("Семья", 140_000, .pink, "heart"),
            ("Транспорт", 106_581.5, .yellow, "car"), ("Здоровье", 98_000, .teal, "cross.case"),
            ("Подарки", 64_000, .blue, "gift"), ("Другое", 32_000, .gray, "ellipsis"),
        ]
        let total = more.reduce(0) { $0 + $1.1 }
        let items = more.map {
            CategoryBreakdownItem(id: $0.0, categoryName: $0.0, amount: $0.1, percentage: $0.1 / total * 100,
                                  color: $0.2, iconSource: .sfSymbol($0.3), subcategories: [])
        }
        return [
            PeriodCategoryBreakdown(id: "2026-10", label: "Октябрь 2026", total: 0, items: []),
            PeriodCategoryBreakdown(id: "2026-11", label: "Ноябрь 2026", total: total, items: items),
            PeriodCategoryBreakdown(id: "2026-12", label: "Декабрь 2026", total: total, items: items),
        ]
    }

    private func scrollViews(_ v: UIView) -> [UIScrollView] {
        ((v as? UIScrollView).map { [$0] } ?? []) + v.subviews.flatMap(scrollViews)
    }

    private func shoot<Content: View>(_ name: String, @ViewBuilder _ content: @escaping () -> Content) async throws {
        let device = UIDevice.current.name.replacingOccurrences(of: " ", with: "")
        for old in [5, 4, 1, 2, 3, 6] {
            ScrollEdgeProbe.mode = old
            for style in [UIUserInterfaceStyle.dark, .light] where style == .dark || [1, 3, 4].contains(old) {
                let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
                let window = UIWindow(windowScene: scene)
                window.overrideUserInterfaceStyle = style
                window.rootViewController = UIHostingController(rootView: Host(content: content))
                window.makeKeyAndVisible()
                for _ in 0..<60 { try await Task.sleep(for: .milliseconds(50)) }
                var log = ""
                for step in ["mid"] {
                    let page = scrollViews(window).filter { v in
                        let f = v.convert(v.bounds, to: window)
                        return !(v is UICollectionView) && f.midX > 0 && f.midX < window.bounds.width && f.height > 300 && f.minX > -1
                    }.max { $0.contentSize.height < $1.contentSize.height }
                    if let page {
                        let inset = page.adjustedContentInset
                        let end = max(-inset.top, page.contentSize.height + inset.bottom - page.bounds.height)
                        let y = step == "top" ? -inset.top : step == "mid" ? min(end, 190) : end
                        page.setContentOffset(CGPoint(x: page.contentOffset.x, y: y), animated: true)
                        for _ in 0..<30 { try await Task.sleep(for: .milliseconds(50)) }
                        log += "\(name) \(device) old=\(old) \(step): frame=\(page.convert(page.bounds, to: window)) inset=\(inset) size=\(page.contentSize) off=\(page.contentOffset)\n"
                    } else { log += "\(name) no page\n" }
                    for v in scrollViews(window) {
                        log += "   \(type(of: v)) \(v.convert(v.bounds, to: window).integral) top=\(v.topEdgeEffect.style) hidden=\(v.topEdgeEffect.isHidden) bottom=\(v.bottomEdgeEffect.style) hidden=\(v.bottomEdgeEffect.isHidden)\n"
                    }
                    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                        _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                    }
                    let file = "\(device)-\(name)-\("m\(old)")-\(style == .dark ? "dark" : "light")-\(step)"
                    try #require(image.pngData()).write(to: URL(fileURLWithPath: "\(dir)/\(file).png"))
                }
                try? log.write(toFile: "\(dir)/\(device)-\(name)-\(old)-\(style.rawValue)-log.txt", atomically: true, encoding: .utf8)
                window.isHidden = true
                window.rootViewController = nil
            }
        }
    }

    @Test func paged() async throws {
        let insight = Insight(
            id: "p", type: .topSpendingCategory, title: "Топ категория расходов", subtitle: "Дом",
            metric: InsightMetric(value: 1, formattedValue: "1", currency: "KZT", unit: nil), trend: nil,
            severity: .warning, category: .spending,
            detailData: .categoryBreakdownPaged(CategoryBreakdownPages(periods: pages(), currentIndex: 1)))
        let c = AppCoordinator()
        try await shoot("paged") {
            InsightDetailView(insight: insight, currency: "KZT") { _, _ in Text("x") }
                .environment(c).environment(c.transactionStore).environment(TimeFilterManager()).environment(PremiumManager.shared)
        }
    }

    func pagedEmpty() async throws {
        let insight = Insight(
            id: "p", type: .topSpendingCategory, title: "Топ категория расходов", subtitle: "Дом",
            metric: InsightMetric(value: 1, formattedValue: "1", currency: "KZT", unit: nil), trend: nil,
            severity: .warning, category: .spending,
            detailData: .categoryBreakdownPaged(CategoryBreakdownPages(periods: pages(), currentIndex: 0)))
        let c = AppCoordinator()
        try await shoot("empty") {
            InsightDetailView(insight: insight, currency: "KZT") { _, _ in Text("x") }
                .environment(c).environment(c.transactionStore).environment(TimeFilterManager()).environment(PremiumManager.shared)
        }
    }

    @Test func deep() async throws {
        let rows = ["Продукты у дома", "Супермаркет", "Рынок", "Доставка", "Кофе", "Обед", "Пекарня", "Сладости", "Вода", "Другое"]
        let total = 55_000.0
        let items = rows.enumerated().map { SubcategoryBreakdownItem(id: $0.element, name: $0.element, amount: Double(10 - $0.offset) * 1000, percentage: Double(10 - $0.offset) * 1000 / total * 100) }
        let page = CategoryDeepDivePage(
            period: CategoryDeepDivePeriod(id: "2026-12", label: "Декабрь 2026", total: total,
                rows: items.map { CategoryDeepDiveRow(id: $0.id, name: $0.name, amount: $0.amount, percentage: $0.percentage) },
                previousLabel: "Ноябрь 2026", previousTotal: 48_000),
            items: items)
        let c = AppCoordinator()
        try await shoot("deep") {
            InsightDeepDiveView(categoryName: "Продукты", color: .green, iconSource: .sfSymbol("cart"), currency: "KZT", pages: [page, page], index: 1)
                .environment(c).environment(c.transactionStore).environment(TimeFilterManager()).environment(PremiumManager.shared)
        }
    }
}
