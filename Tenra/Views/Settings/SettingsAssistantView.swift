//
//  SettingsAssistantView.swift
//  Tenra
//
//  Settings › Assistant Ten: cloud answers (the consent the chat asks for before the first
//  question; turned on here, the same consent screen asks first, App Review 5.1.2(i); turned
//  off, the chat asks again), what Ten knows about the person (AssistantMemoryView), its lines
//  (AssistantChatter; turned off, it still gestures) and moments (TenMoments), then the voice:
//  the language dictation listens in (VoiceRecognitionLanguage) and the accounts learned for
//  each category (VoiceLearningStore). Ten's wardrobe opens from the assistant's home.
//
//  Where Ten is not on the device (AssistantAvailability) the voice still is: Settings then
//  calls this page "Voice" and it holds the voice alone.
//

import SwiftUI

struct SettingsAssistantView: View {
    /// The mockups draw Ten's half in the Simulator, which has no Ten.
    var showsTen = AssistantAvailability.isAvailable

    @AppStorage(AssistantMetrics.consentKey) private var hasConsent = false
    @AppStorage(AssistantChatter.enabledKey) private var chatterOn = true
    @AppStorage(TenMoments.enabledKey) private var momentsOn = true
    /// Empty: as in the app.
    @AppStorage(VoiceRecognitionLanguage.defaultsKey) private var voiceLanguage = ""
    @State private var memory = AgentMemory.shared
    @State private var showingConsent = false
    @State private var showingResetConfirmation = false

    /// The page's name, and its row's in Settings.
    static func title(showsTen: Bool) -> String {
        showsTen ? String(localized: "settings.assistant.title") : String(localized: "settings.assistant.voice")
    }

    /// Off at once; on only through the consent screen, whose "Turn on" stores the consent.
    private var cloudToggle: Binding<Bool> {
        Binding(
            get: { hasConsent },
            set: { on in
                if on { showingConsent = true } else { hasConsent = false }
            }
        )
    }

    var body: some View {
        SettingsPage(title: Self.title(showsTen: showsTen)) {
            if showsTen {
                FormSection(footer: String(localized: "settings.assistant.footer")) {
                    UniversalRow(
                        String(localized: "settings.assistant.cloud"),
                        icon: "cloud",
                        accessory: .toggle(cloudToggle)
                    )
                }

                FormSection {
                    UniversalRow(
                        String(localized: "assistant.memory.title"),
                        icon: "brain",
                        value: memory.facts.isEmpty ? nil : "\(memory.facts.count)",
                        accessory: .navigation { AssistantMemoryView(memory: memory) }
                    )
                }

                FormSection(header: String(localized: "settings.assistant.character")) {
                    UniversalRow(
                        String(localized: "settings.assistant.chatter"),
                        icon: "text.bubble",
                        hint: String(localized: "settings.assistant.chatter.hint"),
                        accessory: .toggle($chatterOn)
                    )
                    UniversalRow(
                        String(localized: "settings.assistant.moments"),
                        icon: "sparkles",
                        hint: String(localized: "settings.assistant.moments.hint"),
                        accessory: .toggle($momentsOn)
                    )
                }
            }

            FormSection(header: showsTen ? String(localized: "settings.assistant.voice") : nil) {
                UniversalRow(
                    String(localized: "settings.voiceLanguage"),
                    icon: "waveform",
                    hint: voiceLanguage.isEmpty ? String(localized: "settings.voiceLanguage.app") : nil,
                    accessory: .picker($voiceLanguage, options: Self.voiceLanguageOptions)
                )
                SettingsDestructiveRow(
                    title: String(localized: "settings.resetLearning"),
                    icon: "trash",
                    hint: String(localized: "settings.resetLearning.hint")
                ) {
                    showingResetConfirmation = true
                }
            }
        }
        .assistantConsent(isPresented: $showingConsent, onAllow: {}, onDecline: {})
        .alert(
            String(localized: "alert.resetLearning.title"),
            isPresented: $showingResetConfirmation
        ) {
            Button(String(localized: "alert.resetLearning.confirm"), role: .destructive) {
                VoiceLearningStore.shared.reset()
            }
            Button(String(localized: "button.cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "alert.resetLearning.message"))
        }
    }

    private static var voiceLanguageOptions: [(label: String, value: String)] {
        [(String(localized: "settings.voiceLanguage.auto"), "")]
            + VoiceRecognitionLanguage.choices().map { (VoiceRecognitionLanguage.displayName($0), $0) }
    }
}

#Preview {
    NavigationStack {
        SettingsAssistantView(showsTen: true)
    }
}
