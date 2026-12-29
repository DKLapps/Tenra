//
//  PaywallSheet.swift
//  Tenra
//
//  The ONLY file that imports RevenueCatUI. Wraps RevenueCat's prebuilt
//  PaywallView (configured remotely from the RevenueCat dashboard) in a sheet,
//  so feature gates only need a `Bool` binding and never touch the SDK.
//
//  Usage at a gated call site:
//
//      @Environment(PremiumManager.self) private var premium
//      @State private var showPaywall = false
//      ...
//      Button {
//          if premium.isPro { doGatedThing() } else { showPaywall = true }
//      } label: { ... }
//      .paywallSheet(isPresented: $showPaywall, source: .assetAdd)
//
//  `source` names the gate for RevenueCat's `paywall_source` attribute (PremiumManager) and
//  picks the gate's placement: a placement set up in the RevenueCat dashboard under the same
//  identifier shows its own offering's paywall; without one, the current offering's (as before).
//
//  RevenueCatUI is shown only once PremiumManager has confirmed the App Store has something to
//  sell. When the offerings can't load (RevenueCat error 23 when the App Store has no products,
//  or no network), RevenueCatUI shows its raw alert and its OK dismisses the sheet: to the user
//  the paywall "opens, then closes". The sheet shows a localized "temporarily unavailable"
//  state with a retry instead.
//

import SwiftUI
import RevenueCatUI

struct PaywallSheet: ViewModifier {
    @Binding var isPresented: Bool
    /// The gate that opened it.
    let source: PaywallSource
    /// Optional callback fired after a purchase or a restore unlocked Pro (sheet auto-dismisses).
    var onUnlocked: (() -> Void)?
    /// Fired once the sheet has finished going away, however it closed. A screen that swaps the
    /// view under the sheet when it closes (the trial offer ends onboarding) does it here, not on
    /// the binding: swapped mid-dismissal, the sheet came back for a moment (Tenra 1.11, every
    /// onboarding offer logged shown, closed, shown, closed).
    var onDismiss: (() -> Void)?

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: onDismiss) {
            PaywallSheetContent(isPresented: $isPresented, source: source, onUnlocked: onUnlocked)
                .onAppear { PremiumManager.shared.notePaywallShown(from: source) }
                // Closed without Pro (a purchase or a restore leaves it with Pro on).
                .onDisappear {
                    guard !PremiumManager.shared.isPro else { return }
                    UsageEvents.shared.count(.paywall(.closed, source: source, plan: nil))
                }
        }
    }
}

/// The sheet's content: RevenueCat's paywall when there is something to sell, else a
/// localized unavailable state with a retry.
private struct PaywallSheetContent: View {
    @Binding var isPresented: Bool
    let source: PaywallSource
    let onUnlocked: (() -> Void)?

    /// The singleton rather than `@Environment`: the sheet is presented from many screens
    /// (and their previews) that need not carry PremiumManager.
    private let premium = PremiumManager.shared

    @State private var phase: Phase
    /// The gate's placement offering, resolved once when the paywall becomes ready; nil shows
    /// the current offering.
    @State private var offer: PaywallOffer?
    @State private var showingNothingToRestore = false
    /// Whether this showing has logged `ready` (RevenueCat's paywall on screen), so a view that
    /// appears again under the same sheet does not count twice.
    @State private var notedReady = false

    private enum Phase: Equatable {
        case checking
        case ready
        case unavailable(OfferingsAvailability)
    }

    init(isPresented: Binding<Bool>, source: PaywallSource, onUnlocked: (() -> Void)?) {
        _isPresented = isPresented
        self.source = source
        self.onUnlocked = onUnlocked
        // A check that already found products (the launch health check runs one) opens the
        // paywall at once; anything else is verified before RevenueCatUI is shown.
        let premium = PremiumManager.shared
        var ready = premium.offeringsAvailability?.canSell == true
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-PaywallProbeFake") { ready = true }
        #endif
        _phase = State(initialValue: ready ? .ready : .checking)
        _offer = State(initialValue: ready ? premium.paywallOffer(for: source) : nil)
    }

    var body: some View {
        switch phase {
        case .ready:
            paywall
        case .checking:
            NavigationStack {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .toolbar { closeButton }
            }
            .softScrollEdges()
            .task { await check() }
        case .unavailable(let availability):
            NavigationStack {
                EmptyState(
                    icon: availability == .offline ? "wifi.slash" : "",
                    title: String(localized: "paywall.unavailable.title"),
                    description: availability == .offline
                        ? String(localized: "paywall.unavailable.offline")
                        : String(localized: "paywall.unavailable.message"),
                    actionTitle: String(localized: "button.retry"),
                    action: { phase = .checking },
                    style: .error
                )
                .toolbar { closeButton }
            }
            .softScrollEdges()
        }
    }

    /// The gate's placement offering when the dashboard sets one up, else the current offering
    /// ("default", or `default_kk` through the Kazakh Targeting rule).
    @ViewBuilder
    private var paywallView: some View {
        if ProcessInfo.processInfo.arguments.contains("-PaywallProbeFake") {
            ScrollView { VStack(spacing: 24) { ForEach(0..<6) { Text("Feature \($0)").font(.title2) } }.frame(maxWidth: .infinity).padding(.top, 120) }
                .background(Color.black.opacity(0.9))
                .safeAreaInset(edge: .bottom) {
                    Button("PROBE BUY") {}.buttonStyle(.borderedProminent).frame(maxWidth: .infinity).padding(.bottom, 24)
                }
        } else if let offer {
            PaywallView(offering: offer.offering, displayCloseButton: true)
        } else {
            PaywallView(displayCloseButton: true)
        }
    }

    private var paywall: some View {
        // Renders the offering's paywall as designed in the RevenueCat dashboard.
        // `PremiumManager.customerInfoStream` also picks up the entitlement change
        // independently, so `isPro` flips even if a call site forgets to react to
        // `onUnlocked`.
        paywallView
            // The prices are on screen: tells a paywall closed after the person saw them from one
            // closed while it still checked the offerings (only `shown` and `closed` before 1.13).
            .onAppear {
                guard !notedReady else { return }
                notedReady = true
                UsageEvents.shared.count(.paywall(.ready, source: source, plan: nil))
            }
            .onPurchaseStarted { _ in
                UsageEvents.shared.count(.paywall(.purchaseStarted, source: source, plan: nil))
            }
            .onPurchaseCancelled {
                UsageEvents.shared.count(.paywall(.cancelled, source: source, plan: nil))
            }
            .onPurchaseFailure { error in
                UsageEvents.shared.count(.paywall(.failed, source: source, plan: nil))
                ProductAnalytics.shared.error(.purchase, error, reason: source.rawValue)
            }
            .onPurchaseCompleted { customerInfo in
                premium.applyPaywallResult(customerInfo)
                UsageEvents.shared.count(.paywall(.purchased, source: source, plan: premium.proStatus?.plan))
                // The paywall promises a reminder two days before a trial ends: ask for banners
                // now, while the promise is fresh.
                let status = premium.proStatus
                Task {
                    await TrialReminder.afterPurchase(status)
                    // After the notification question, not over it: a purchase is a good moment
                    // to ask for a rating (only someone with entries on a later day is asked).
                    RatingPromptService.shared.recordSuccessMoment(after: .seconds(5))
                }
                // Rarest, highest-emotion success moment in the app — acknowledge the
                // unlock with a success haptic (ordinary tx saves already fire one)
                // before dismissing.
                HapticManager.success()
                isPresented = false
                onUnlocked?()
            }
            .onRestoreCompleted { customerInfo in
                // A restore "completes" even when it found nothing: close only when Pro is
                // actually active, else say so and keep the offer on screen.
                guard premium.applyPaywallResult(customerInfo) else {
                    showingNothingToRestore = true
                    return
                }
                UsageEvents.shared.count(.paywall(.restored, source: source, plan: premium.proStatus?.plan))
                HapticManager.success()
                isPresented = false
                onUnlocked?()
            }
            .alert(
                String(localized: "paywall.restore.none.title"),
                isPresented: $showingNothingToRestore
            ) {
                Button(String(localized: "button.ok"), role: .cancel) {}
            } message: {
                Text(String(localized: "paywall.restore.none.message"))
            }
            // App Review guideline 3.1.2(c): the Terms of Use (EULA) + Privacy
            // Policy links required in the purchase flow are configured in the
            // RevenueCat paywall footer (dashboard), so no in-app footer here —
            // a second row of links would duplicate them.
    }

    @ToolbarContentBuilder
    private var closeButton: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button {
                isPresented = false
            } label: {
                Image(symbol: "xmark")
            }
            .accessibilityLabel(String(localized: "button.close"))
        }
    }

    private func check() async {
        let availability = await premium.checkOfferings()
        if availability.canSell { offer = premium.paywallOffer(for: source) }
        phase = availability.canSell ? .ready : .unavailable(availability)
        if !availability.canSell {
            ProductAnalytics.shared.error(.purchase, reason: Self.unavailableReason(availability))
        }
    }

    /// Why nothing could be sold, as `app_error`'s reason: the case and RevenueCat's code.
    private static func unavailableReason(_ availability: OfferingsAvailability) -> String {
        switch availability {
        case .available: "available"
        case .notConfigured: "unavailable:not_configured"
        case .nothingToSell(let code): "unavailable:nothing_to_sell:\(code ?? 0)"
        case .offline: "unavailable:offline"
        case .failed(let code): "unavailable:failed:\(code ?? 0)"
        }
    }
}

extension View {
    /// Presents the RevenueCat paywall when `isPresented` becomes true.
    func paywallSheet(
        isPresented: Binding<Bool>,
        source: PaywallSource,
        onUnlocked: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) -> some View {
        modifier(PaywallSheet(isPresented: isPresented, source: source, onUnlocked: onUnlocked, onDismiss: onDismiss))
    }
}
