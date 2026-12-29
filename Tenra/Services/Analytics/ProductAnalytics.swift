//
//  ProductAnalytics.swift
//  Tenra
//
//  PostHog (docs/domains/analytics.md §PostHog): funnels by person, retention, churn and the
//  errors people run into. The only file that imports PostHog.
//
//  - The person is a random install id the SDK makes (no account, no device identifier, no
//    advertising id); RevenueCat gets the same id (`PremiumManager`), so its subscription
//    events (trial, renewal, cancellation, expiration) land on the same person.
//  - What goes out: the events `UsageEvents` already counts (fixed lists, no amounts, names,
//    texts), `app_error` (an area from a fixed list, the error's type and code, never its
//    message), crashes, and the app's own lifecycle events. No session replay, no screen
//    names, no autocaptured taps, no GeoIP.
//  - Off with the same switch as the own counts (Settings › Privacy › "Anonymous usage
//    statistics"), silent in tests, UI tests and the screenshot demo, and off while the
//    project key in Info.plist (`PostHogAPIKey`) is empty.
//

import Foundation
import PostHog
import os

/// Where an error happened, from a fixed list: a funnel can then show where people fail.
enum AppErrorArea: String, Sendable {
    /// A new record (or its recurring series) could not be saved.
    case transactionAdd = "transaction_add"
    /// An edit of a record could not be saved.
    case transactionEdit = "transaction_edit"
    /// A bank statement (PDF) could not be read.
    case statementImport = "statement_import"
    /// A receipt scan could not be read.
    case receiptScan = "receipt_scan"
    /// A CSV import could not be written to the database.
    case csvImport = "csv_import"
    /// The automatic iCloud backup failed.
    case backupAuto = "backup_auto"
    /// A backup the person asked for, its restore or the iCloud switch failed.
    case backupManual = "backup_manual"
    case backupRestore = "backup_restore"
    /// The microphone or speech recognition could not start.
    case voice
    /// Ten's answer failed (network, server, limits).
    case assistant
    /// A purchase failed in the paywall.
    case purchase
    /// The launch check: the database, the saved settings, the App Store's products.
    case launchDatabase = "launch_database"
    case launchSettings = "launch_settings"
    case launchPurchases = "launch_purchases"
}

@MainActor
final class ProductAnalytics {
    static let shared = ProductAnalytics()

    private let log = Logger(subsystem: "Tenra", category: "ProductAnalytics")
    private(set) var isConfigured = false

    /// Info.plist keys: the project's public key (`phc_…`) and its region's host.
    nonisolated static let apiKeyPlistKey = "PostHogAPIKey"
    nonisolated static let hostPlistKey = "PostHogHost"

    private init() {}

    // MARK: - Setup

    /// Call once at launch (AppDelegate), before `PremiumManager.configure()`, which hands
    /// the install id to RevenueCat.
    func configure(bundle: Bundle = .main) {
        guard !isConfigured else { return }
        guard !PremiumManager.isAutomatedRun else { return }
        let key = (bundle.object(forInfoDictionaryKey: Self.apiKeyPlistKey) as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.hasPrefix("phc_") else {
            log.notice("PostHog key not set: product analytics off")
            return
        }
        let host = bundle.object(forInfoDictionaryKey: Self.hostPlistKey) as? String ?? ""

        let config = PostHogConfig(projectToken: key, host: host)
        // Anonymous people get profiles: person properties (plan, entries) and cohorts work
        // without identify().
        config.personProfiles = .always
        // "Application Installed / Opened / Backgrounded": retention by person.
        config.captureApplicationLifecycleEvents = true
        // UIKit controller names say nothing in a SwiftUI app; the screens come from UsageEvents.
        config.captureScreenViews = false
        // No location from the IP (the own counts carry no country either).
        config.disableGeoIp = true
        // Crashes come back as `$exception` on the next launch: stack and type, no data.
        config.errorTrackingConfig.autoCapture = true
        // A finance app: never record the screen.
        config.sessionReplay = false
        config.sessionReplayConfig.maskAllTextInputs = true
        config.sessionReplayConfig.maskAllImages = true
        config.surveys = false
        config.optOut = !UsageEvents.shared.isEnabled
        PostHogSDK.shared.setup(config)
        isConfigured = true
    }

    /// The install id PostHog uses, for RevenueCat's `$posthogUserId`. Nil when off.
    var distinctId: String? {
        guard isConfigured, UsageEvents.shared.isEnabled else { return nil }
        return PostHogSDK.shared.getDistinctId()
    }

    /// RevenueCat's app user id joined to this person (`$create_alias`), once per id: the
    /// `rc_*` events RevenueCat sent under it before `$posthogUserId` reached RevenueCat
    /// (installs from versions without PostHog, events before the attribute synced) move onto
    /// the app's person. Both ids are random and anonymous.
    func linkPurchaseId(_ appUserID: String?) {
        guard isConfigured, UsageEvents.shared.isEnabled,
              let appUserID, !appUserID.isEmpty,
              appUserID != PostHogSDK.shared.getDistinctId(),
              UserDefaults.standard.string(forKey: Self.linkedPurchaseIdKey) != appUserID
        else { return }
        PostHogSDK.shared.alias(appUserID)
        UserDefaults.standard.set(appUserID, forKey: Self.linkedPurchaseIdKey)
    }

    private static let linkedPurchaseIdKey = "ProductAnalytics.linkedPurchaseId"

    /// The Settings switch moved.
    func setEnabled(_ on: Bool) {
        guard isConfigured else { return }
        if on {
            PostHogSDK.shared.optIn()
        } else {
            PostHogSDK.shared.optOut()
        }
        PremiumManager.shared.linkAnalyticsId(distinctId)
    }

    // MARK: - Events

    /// An event `UsageEvents` queued for Tenra's server, mirrored with the person's state;
    /// `extra` is what only PostHog gets (`entry_type` on `entry`), `kept` how many accounts,
    /// deposits, loans, debts and assets the person keeps.
    func mirror(_ event: UsageEvent, extra: [String: String] = [:], kept: [FreeLimit: Int] = [:]) {
        guard isConfigured, UsageEvents.shared.isEnabled else { return }
        PostHogSDK.shared.capture(
            event.name,
            properties: Self.eventProperties(event, extra: extra),
            userProperties: Self.personProperties(event, kept: kept),
            userPropertiesSetOnce: ["install_week": event.cohort]
        )
    }

    /// Something failed where the person was: the area, and the error's type and code.
    /// Never the message, which can quote the person's data.
    func error(_ area: AppErrorArea, _ error: Error? = nil, reason: String? = nil) {
        guard isConfigured, UsageEvents.shared.isEnabled else { return }
        var properties: [String: Any] = ["area": area.rawValue]
        if let error {
            let nsError = error as NSError
            properties["error_domain"] = Self.safeToken(nsError.domain)
            properties["error_code"] = nsError.code
            properties["error_type"] = Self.safeToken(String(describing: type(of: error)))
        }
        if let reason { properties["reason"] = Self.safeToken(reason) }
        PostHogSDK.shared.capture("app_error", properties: properties)
    }

    // MARK: - Helpers

    nonisolated static func eventProperties(_ event: UsageEvent, extra: [String: String] = [:]) -> [String: Any] {
        var properties: [String: Any] = [
            "kind": event.kind == "m" ? "milestone" : "counter",
            "value": event.value,
            "day_since_install": event.day,
            "install_week": event.cohort,
            "furthest_day0": event.furthest0,
        ]
        // `paywall`: step:gate:plan, split so a funnel can filter each.
        if event.name == "paywall" {
            let parts = event.value.split(separator: ":").map(String.init)
            if parts.count == 3 {
                properties["paywall_step"] = parts[0]
                properties["paywall_source"] = parts[1]
                properties["paywall_plan"] = parts[2]
            }
        }
        for (key, value) in extra where properties[key] == nil { properties[key] = value }
        return properties
    }

    nonisolated static func personProperties(_ event: UsageEvent, kept: [FreeLimit: Int] = [:]) -> [String: Any] {
        var properties: [String: Any] = [
            "plan": event.plan,
            "entries": event.entries,
            "reminder": event.reminder,
            "auto_capture": event.capture,
            "onboarding": event.onboarding,
            "app_language": event.lang,
        ]
        for (limit, count) in kept { properties["kept_\(limit.rawValue)"] = UsageEvents.keptBucket(count) }
        return properties
    }

    /// A type name, an error domain or a reason from code: ASCII letters, digits and `._-:`,
    /// spaces as `_`, at most 80, so nothing typed by the person can ride along.
    nonisolated static func safeToken(_ raw: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-:")
        var scalars = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars {
            if allowed.contains(scalar) {
                scalars.append(scalar)
            } else if scalar == " ", scalars.last != "_" {
                scalars.append("_")
            }
        }
        return String(String(scalars).prefix(80))
    }
}
