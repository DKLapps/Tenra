//
//  View+Usage.swift
//  Tenra
//
//  A screen's part in the app's usage counts (UsageEvents, docs/plan-sales.md §4): a feature's
//  use once a day, a screen's first visit once per install.
//

import SwiftUI

extension View {
    /// Counts the feature once a day when the screen appears.
    func usageFeature(_ feature: UsageFeature) -> some View {
        onAppear { UsageEvents.shared.count(.feature(feature)) }
    }

    /// Counts a one-time hint (a spotlight bound to `hint`) when it shows and when it lifts.
    func usageHint(_ hint: FeatureTourState.Hint?) -> some View {
        onChange(of: hint) { old, new in
            if let new {
                UsageEvents.shared.count(.hint(UsageHint(new), .shown))
            } else if let old {
                UsageEvents.shared.count(.hint(UsageHint(old), .lifted))
            }
        }
    }

    /// Counts the screen once per opening: coming back to it from a page it opened counts nothing.
    func usageOnce(_ counter: UsageCounter) -> some View {
        modifier(UsageOnce(counter: counter))
    }

    /// Notes the screen's first visit.
    func usageFirstScreen(_ screen: UsageScreen) -> some View {
        onAppear { UsageEvents.shared.reach(.firstScreen(screen)) }
    }
}

private struct UsageOnce: ViewModifier {
    let counter: UsageCounter
    @State private var isCounted = false

    func body(content: Content) -> some View {
        content.onAppear {
            guard !isCounted else { return }
            isCounted = true
            UsageEvents.shared.count(counter)
        }
    }
}
