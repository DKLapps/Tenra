//
//  PeriodPager.swift
//  Tenra
//
//  Period paging shared by the Insights pagers: the paged category breakdown
//  (`PagedCategoryBreakdownView`) and the category drill-down (`InsightDeepDiveView`).
//  Both page with a `TabView(.page)` swipe (docs/domains/charts.md §Horizontal paging)
//  plus the chevrons centred on the page's chart; this file holds the chevrons, the
//  chart band they sit in, the empty page, the index arithmetic behind them and the
//  pager's soft edge under the bars.
//

import SwiftUI
import UIKit

// MARK: - Index arithmetic

/// Index math for the period pagers. Pure, so the stepping rules are unit-tested
/// without a view (`PeriodPagingTests`).
nonisolated enum PeriodPaging {
    /// `index` clamped into the pager's pages (0 for an empty pager).
    static func clamped(_ index: Int, count: Int) -> Int {
        min(max(0, index), max(0, count - 1))
    }

    /// The page `delta` steps away from `index`, or `nil` past either end.
    static func stepped(_ index: Int, by delta: Int, count: Int) -> Int? {
        let next = index + delta
        return next >= 0 && next < count ? next : nil
    }

    /// The page to show for `key`: its own page when the pager has it, else the
    /// `fallbackKey` page (the current period), else the newest page.
    static func index(of key: String?, in keys: [String], fallbackKey: String) -> Int {
        if let key, let index = keys.firstIndex(of: key) { return index }
        if let index = keys.firstIndex(of: fallbackKey) { return index }
        return max(0, keys.count - 1)
    }
}

// MARK: - Chart band

/// A period page's chart with the step arrows vertically centred on it. An empty page
/// keeps the band's height (the orb's default size) so the arrows stay put.
struct PeriodPagerChartBand<Chart: View>: View {
    @Binding private var index: Int
    private let count: Int
    private let isEmpty: Bool
    private let showsArrows: Bool
    private let chart: () -> Chart

    /// - Parameter showsArrows: `false` when there is nothing to step through
    ///   (`.allTime`, one bucket).
    init(
        index: Binding<Int>,
        count: Int,
        isEmpty: Bool,
        showsArrows: Bool = true,
        @ViewBuilder chart: @escaping () -> Chart
    ) {
        _index = index
        self.count = count
        self.isEmpty = isEmpty
        self.showsArrows = showsArrows
        self.chart = chart
    }

    /// DesignKit's `PagerArrows` (2.9.0) round the chart; the empty page keeps the orb's height.
    var body: some View {
        PagerArrows(index: $index, count: count, showsArrows: showsArrows) {
            if !isEmpty {
                chart()
            } else {
                Color.clear.frame(height: 280)
            }
        }
    }
}

// MARK: - Empty page

/// A period with nothing to show. The pager stays swipeable, so the hint says so.
struct PeriodPagerEmptyState: View {
    let title: String

    var body: some View {
        EmptyState(
            icon: "tray",
            title: title,
            description: String(localized: "insights.swipeHint")
        )
        .padding(.vertical, AppSpacing.xxl)
    }
}

// MARK: - Soft edge under the bars

extension View {
    /// On a page of a `TabView(.page)`: the pager draws the soft scroll edge under the bars.
    ///
    /// The bars take their edge from the pager's own collection view, not from the page's scroll
    /// view, and `.softScrollEdges()` on the stack, the pager or the page does not reach it: on
    /// iOS 27 it kept the hard plate with a line. On iOS 26 the edge as it comes is soft
    /// (DesignKit's `softScrollEdges()` sets nothing there either).
    @ViewBuilder
    func softPagerEdges() -> some View {
        #if compiler(>=6.4) // iOS 27 SDK (Xcode 27); Xcode 26 builds keep the system's edge
        if #available(iOS 27, *) {
            background { PagerEdgeStyle().accessibilityHidden(true) }
        } else {
            self
        }
        #else
        self
        #endif
    }
}

/// An empty view inside a page that finds the pager above it and names its edges' style.
private struct PagerEdgeStyle: UIViewRepresentable {
    func makeUIView(context: Context) -> Finder { Finder() }
    func updateUIView(_ view: Finder, context: Context) { view.nameEdges() }

    final class Finder: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            nameEdges()
        }

        func nameEdges() {
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor {
                if let pager = view as? UICollectionView, pager.isPagingEnabled {
                    if ScrollEdgeProbe.mode == 8 {
                        pager.topEdgeEffect.isHidden = true
                        pager.bottomEdgeEffect.isHidden = true
                    } else {
                        pager.topEdgeEffect.style = .soft
                        pager.bottomEdgeEffect.style = .soft
                    }
                    return
                }
                ancestor = view.superview
            }
        }
    }
}

/// Probe only. 7 = the fix; 4 = the page alone, no pager; 8 = the pager's own effect hidden.
enum ScrollEdgeProbe { static var mode = 7 }
