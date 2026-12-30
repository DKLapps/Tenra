//
//  SettingsPrivacyView.swift
//  Tenra
//
//  Settings › Privacy: the app lock (Face ID, Touch ID or the passcode; turning it on takes one
//  successful authentication first, AppLockService.setEnabled, so the switch stays off if the
//  person cancels), whether Ten may use the cloud (its switch is in Settings › Assistant Ten),
//  the anonymous usage statistics (UsageEvents, docs/plan-sales.md §4: on by default, off sends
//  nothing) and the privacy policy.
//

import SwiftUI

struct SettingsPrivacyView: View {
    var showsTen = AssistantAvailability.isAvailable

    @AppStorage(AssistantMetrics.consentKey) private var hasConsent = false
    @State private var lock = AppLockService.shared
    @State private var biometry: AppLockBiometry = .unavailable
    @State private var usageOn = UsageEvents.shared.isEnabled

    var body: some View {
        SettingsPage(title: String(localized: "settings.privacy.header")) {
            FormSection(
                footer: String(localized: biometry == .unavailable ? "settings.appLock.unavailable" : "settings.appLock.footer")
            ) {
                UniversalRow(
                    lockTitle,
                    icon: lockSymbol,
                    accessory: .toggle(Binding(
                        get: { lock.isEnabled },
                        set: { newValue in
                            Task { await lock.setEnabled(newValue) }
                        }
                    ))
                )
                .disabled(biometry == .unavailable && !lock.isEnabled)
            }

            if showsTen {
                FormSection {
                    UniversalRow(
                        String(localized: "settings.privacy.cloud"),
                        icon: "cloud",
                        value: .settingsState(hasConsent),
                        accessory: .navigation { SettingsAssistantView(showsTen: showsTen) }
                    )
                }
            }

            FormSection(footer: String(localized: "settings.usageStats.footer")) {
                UniversalRow(
                    String(localized: "settings.usageStats"),
                    icon: "chart.bar",
                    accessory: .toggle($usageOn)
                )
            }

            FormSection {
                SettingsLinkRow(
                    title: String(localized: "settings.privacyPolicy"),
                    icon: "hand.raised",
                    url: TenraSite.privacyPolicy
                )
            }
        }
        .onChange(of: usageOn) { _, on in
            UsageEvents.shared.isEnabled = on
            ProductAnalytics.shared.setEnabled(on)
        }
        .task {
            biometry = lock.authenticator.biometry()
        }
    }

    private var lockTitle: String {
        switch biometry {
        case .faceID: String(localized: "settings.appLock.faceID")
        case .touchID: String(localized: "settings.appLock.touchID")
        case .passcodeOnly, .unavailable: String(localized: "settings.appLock.passcode")
        }
    }

    private var lockSymbol: String {
        switch biometry {
        case .faceID: "faceid"
        case .touchID: "touchid"
        case .passcodeOnly, .unavailable: "lock"
        }
    }
}

/// The pages of Tenra's site that Settings opens (docs/public/).
enum TenraSite {
    static let privacyPolicy = URL(string: "https://dklapps.github.io/Tenra/privacy-policy.html")!
    static let termsOfUse = URL(string: "https://dklapps.github.io/Tenra/terms-of-use.html")!
    static let support = URL(string: "https://dklapps.github.io/Tenra/support.html")!
}

#Preview {
    NavigationStack {
        SettingsPrivacyView(showsTen: true)
    }
}
