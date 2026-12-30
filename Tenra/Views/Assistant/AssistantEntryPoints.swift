//
//  AssistantEntryPoints.swift
//  Tenra
//
//  Asking Ten from where the question comes up (docs/domains/assistant.md §7, context entry
//  points): an account, a deposit, a loan, a subscription, a category, an insight, the history,
//  a goal, a debt, an asset, For today. The screen names its topic (`AppCoordinator.ask(about:)`)
//  and the assistant's tab opens a new chat with ready-made questions about it over the field
//  (AssistantViewModel.startChat); nothing is sent before the person picks one or types.
//  The entries show only where the assistant works (`AssistantAvailability`).
//

import SwiftUI

/// Where the assistant can run: its server is configured and the device has App Attest.
enum AssistantAvailability {
    static var isAvailable: Bool {
        AgentConfig.serverURL != nil && deviceSupported
    }

    /// The device has App Attest, which the server asks of every turn. The screenshot capture
    /// (DEBUG) runs in the Simulator, which has none: its answers are scripted on the phone
    /// (ScreenshotDemoTransport).
    static var deviceSupported: Bool {
        #if DEBUG
        if ScreenshotDemoMode.isActive { return true }
        #endif
        return AgentAttestation.isSupported
    }
}

/// What a screen asks Ten about.
enum AssistantTopic: Equatable, Sendable {
    case account(name: String)
    case deposit(name: String)
    case loan(name: String)
    case subscription(name: String)
    case category(name: String, isIncome: Bool)
    case insight(title: String)
    case history
    case goal(name: String)
    case debt(person: String, owedToMe: Bool)
    case asset(name: String)
    /// "For today" (its insight screen, InsightDetailView).
    case allowance
    /// A ready question the person tapped (under the chart on Analytics): asked at once.
    case question(String)
    /// Help with Tenra itself (Settings › Assistant, "Ask Ten about the app").
    case app

    /// Ready-made questions about it, in the app's language.
    var questions: [String] {
        switch self {
        case .account(let name):
            return [
                String(format: String(localized: "assistant.topic.account.status"), name),
                String(format: String(localized: "assistant.topic.account.spending"), name),
                String(format: String(localized: "assistant.topic.account.forecast"), name),
            ]
        case .deposit(let name):
            return [
                String(format: String(localized: "assistant.topic.deposit.earned"), name),
                String(format: String(localized: "assistant.topic.deposit.grow"), name),
            ]
        case .loan(let name):
            return [
                String(format: String(localized: "assistant.topic.loan.payoff"), name),
                String(format: String(localized: "assistant.topic.loan.early"), name),
            ]
        case .subscription(let name):
            return [
                String(format: String(localized: "assistant.topic.subscription.cost"), name),
                String(format: String(localized: "assistant.topic.subscription.price"), name),
            ]
        case .category(let name, let isIncome):
            if isIncome {
                return [
                    String(format: String(localized: "assistant.topic.income.trend"), name),
                    String(format: String(localized: "assistant.topic.income.compare"), name),
                ]
            }
            return [
                String(format: String(localized: "assistant.topic.category.spending"), name),
                String(format: String(localized: "assistant.topic.category.cut"), name),
                String(format: String(localized: "assistant.topic.category.budget"), name),
            ]
        case .insight(let title):
            return [String(format: String(localized: "assistant.topic.insight"), title)]
        case .history:
            return [
                String(localized: "assistant.topic.history.changes"),
                String(localized: "assistant.topic.history.unusual"),
                String(localized: "assistant.preset.compare"),
            ]
        case .goal(let name):
            return [
                String(format: String(localized: "assistant.topic.goal.onTrack"), name),
                String(format: String(localized: "assistant.topic.goal.faster"), name),
            ]
        case .debt(let person, let owedToMe):
            let status = String(format: String(localized: "assistant.topic.debt.status"), person)
            return owedToMe ? [status] : [status, String(format: String(localized: "assistant.topic.debt.plan"), person)]
        case .asset(let name):
            return [
                String(format: String(localized: "assistant.topic.asset.worth"), name),
                String(format: String(localized: "assistant.topic.asset.payoff"), name),
            ]
        case .allowance:
            return [
                String(localized: "assistant.topic.allowance.enough"),
                String(localized: "assistant.topic.allowance.save"),
            ]
        case .question(let text):
            return [text]
        case .app:
            return [
                String(localized: "assistant.howto.capture"),
                String(localized: "assistant.howto.import"),
                String(localized: "assistant.howto.backup"),
            ]
        }
    }
}

/// The ready-made "how to" questions for what this person has not set up yet, at most two, in
/// the order they matter: entries that record themselves, a first budget, a backup that survives
/// the phone (plan-ten-agent 4.5). Decided on the phone from the app's own state, no model.
enum AssistantSetupQuestions {
    static func questions(capturing: Bool, budgets: Int, iCloudBackups: Bool) -> [String] {
        var questions: [String] = []
        if !capturing { questions.append(String(localized: "assistant.howto.capture")) }
        if budgets == 0 { questions.append(String(localized: "assistant.howto.budget")) }
        if !iCloudBackups { questions.append(String(localized: "assistant.howto.backup")) }
        return Array(questions.prefix(2))
    }
}

/// The creature's glyph at the sizes of a bar button and a menu row (DesignKit 4.7.0), drawn once for
/// each look.
@MainActor
private enum AskAssistantGlyph {
    private static var drawn: [String: UIImage] = [:]

    static func toolbar(_ look: CreatureBody) -> UIImage { image(AppIconSize.lg, look) }
    static func menu(_ look: CreatureBody) -> UIImage { image(AppIconSize.md, look) }

    private static func image(_ size: CGFloat, _ look: CreatureBody) -> UIImage {
        let key = "\(look.rawValue)-\(size)"
        if let image = drawn[key] { return image }
        let image = CreatureGlyph.templateImage(size: size, body: look)
        drawn[key] = image
        return image
    }
}

/// "Ask Ten" in a screen's toolbar: the creature's glyph. Not where the cloud does not answer
/// (AssistantRegion): it would open questions Ten cannot take.
struct AskAssistantToolbarButton: View {
    @Environment(AppCoordinator.self) private var coordinator
    @AppStorage(AssistantRegion.outOfRegionKey) private var outOfRegionAt: Double = 0
    let topic: AssistantTopic

    var body: some View {
        if AssistantAvailability.isAvailable, !AssistantRegion.isOutOfRegion(markedAt: outOfRegionAt, now: Date()) {
            Button {
                HapticManager.light()
                coordinator.ask(about: topic)
            } label: {
                Label {
                    Text(String(localized: "assistant.ask"))
                } icon: {
                    Image(uiImage: AskAssistantGlyph.toolbar(coordinator.tenWardrobe.look))
                }
            }
        }
    }
}

/// "Ask Ten" in a screen's "…" menu; not where the cloud does not answer, as the button.
struct AskAssistantMenuItem: View {
    @Environment(AppCoordinator.self) private var coordinator
    @AppStorage(AssistantRegion.outOfRegionKey) private var outOfRegionAt: Double = 0
    let topic: AssistantTopic

    var body: some View {
        if AssistantAvailability.isAvailable, !AssistantRegion.isOutOfRegion(markedAt: outOfRegionAt, now: Date()) {
            Button {
                coordinator.ask(about: topic)
            } label: {
                Label {
                    Text(String(localized: "assistant.ask"))
                } icon: {
                    Image(uiImage: AskAssistantGlyph.menu(coordinator.tenWardrobe.look))
                }
            }
            Divider()
        }
    }
}
