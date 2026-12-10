//
//  TenraWidgetsBundle.swift
//  TenraWidgets
//
//  The widget extension: "For today" on the Home Screen and the Lock Screen, and "Log an
//  expense" for Control Center. It reads only what the app wrote into the App Group
//  (WidgetData); the CoreData store stays the app's (docs/domains/intents.md §8).
//

import DesignTokens
import SwiftUI
import WidgetKit

@main
struct TenraWidgetsBundle: WidgetBundle {
    init() {
        // The icons the app draws (DesignKitBridge.configure): Phosphor, from the
        // DesignKitPhosphor product this extension links. The Control Center control keeps
        // Apple's symbol (QuickAddControl).
        DesignKitTheme.symbols = .phosphor
    }

    var body: some Widget {
        TodayWidget()
        QuickAddControl()
    }
}
