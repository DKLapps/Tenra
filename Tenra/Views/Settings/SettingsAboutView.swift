//
//  SettingsAboutView.swift
//  Tenra
//
//  Settings › About: rate Tenra, the terms of use and the version.
//

import SwiftUI

struct SettingsAboutView: View {
    /// "1.13", as on the App Store.
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    var body: some View {
        SettingsPage(title: String(localized: "settings.about")) {
            FormSection {
                // The App Store's review page, for anyone who wants to rate Tenra without waiting
                // for Apple's prompt.
                SettingsLinkRow(
                    title: String(localized: "settings.rateApp"),
                    icon: "star",
                    url: RatingPromptService.writeReviewURL,
                    onOpen: { UsageEvents.shared.count(.rating(.settings)) }
                )
                SettingsLinkRow(
                    title: String(localized: "settings.termsOfUse"),
                    icon: "doc.text",
                    url: TenraSite.termsOfUse
                )
                UniversalRow(
                    String(localized: "settings.version"),
                    icon: "info.circle",
                    value: "\(Self.version) (\(Self.build))"
                )
            }
        }
    }
}

#Preview {
    NavigationStack {
        SettingsAboutView()
    }
}
