//
//  AssistantVoiceSheet.swift
//  Tenra
//
//  Speaking to the assistant (docs/domains/assistant.md §7, "voice in the chat"): the
//  composer's microphone opens this sheet. While it listens it is DesignKit's
//  `VoiceConversation`: Ten in the middle in what he wears, swelling with the voice, the words
//  under him as they are recognized, the orb that stops it. Stopped, by the orb or after five
//  seconds without new words, Ten stays with what he heard: "Ask Ten" sends it as a question
//  (the reply drafts what was said, with its confirm card), "Say it again" starts over. Nothing
//  is sent before that tap, so a misheard phrase costs no answer.
//

import SwiftUI
import UIKit

struct AssistantVoiceSheet: View {
    /// Sends the recognized text as a question.
    let onSend: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppCoordinator.self) private var coordinator
    @State private var voiceService = VoiceInputService()
    @State private var silenceTimer: Task<Void, Never>?
    @State private var startTask: Task<Void, Never>?
    /// From the sheet's appearance (or "Say it again") until the microphone is open, so the
    /// moment before it does not read as "nothing heard".
    @State private var isStarting = !AssistantVoiceSheet.isScreenshotDemo
    @State private var showingPermissionAlert = false
    @State private var isPermissionDenied = false
    @State private var permissionMessage = ""
    /// Screenshot capture (DEBUG): the Simulator recognizes no speech, so the sheet shows the
    /// demo phrase as heard while it "records", and the orb stops it.
    @State private var demoRecording = AssistantVoiceSheet.isScreenshotDemo
    @State private var isClosing = false

    private static var isScreenshotDemo: Bool {
        #if DEBUG
        return ScreenshotDemoMode.isActive
        #else
        return false
        #endif
    }

    private var demoPhrase: String? {
        #if DEBUG
        return Self.isScreenshotDemo ? ScreenshotDemoLexicon.current().voiceDemoPhrase : nil
        #else
        return nil
        #endif
    }

    /// What was heard, the final transcription once there is one.
    private var heard: String {
        if let demoPhrase { return demoPhrase }
        return voiceService.getFinalText().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The microphone is open, or being opened (the sheet starts on its own).
    private var isListening: Bool {
        isStarting || voiceService.isRecording || demoRecording
    }

    var body: some View {
        NavigationStack {
            ZStack {
                if isListening {
                    ListeningConversation(
                        voiceService: voiceService,
                        words: demoPhrase ?? voiceService.transcribedText,
                        accessories: coordinator.tenWardrobe.outfit(),
                        followsVoice: !Self.isScreenshotDemo,
                        onStop: stop
                    )
                    // On the stop button too: the UI tests find it by this.
                    .accessibilityIdentifier("assistant.voice.orb")
                    .transition(.opacity)
                } else {
                    result
                        .transition(.opacity)
                }
            }
            .animation(AppAnimation.gentleSpring, value: isListening)
            .navigationTitle(String(localized: "tab.assistant"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(String(localized: "button.close"), symbol: "xmark") { isClosing = true }
                }
            }
        }
        .softScrollEdges()
        // What was heard waits to be sent. While Ten still listens the sheet closes at once, and
        // `onDisappear` closes the microphone.
        .confirmsUnsavedChanges(!isListening && !heard.isEmpty, request: $isClosing)
        .alert(String(localized: "voice.error"), isPresented: $showingPermissionAlert) {
            Button(String(localized: "button.ok")) { dismiss() }
            if isPermissionDenied {
                Button(String(localized: "voice.openSettings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                    dismiss()
                }
            }
        } message: {
            Text(permissionMessage.isEmpty ? String(localized: "voice.errorMessage") : permissionMessage)
        }
        .onChange(of: voiceService.transcribedText) { _, text in
            // Five seconds without new words end the recording, as on the voice screen.
            guard !text.isEmpty, voiceService.isRecording else { return }
            silenceTimer?.cancel()
            silenceTimer = Task {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, voiceService.isRecording else { return }
                voiceService.stopRecording()
            }
        }
        .onAppear {
            voiceService.categoriesViewModel = coordinator.categoriesViewModel
            voiceService.accountsViewModel = coordinator.accountsViewModel
            guard !Self.isScreenshotDemo else { return }
            start()
        }
        .onDisappear {
            silenceTimer?.cancel()
            startTask?.cancel()
            // Unconditional: a start still bringing the audio up is cancelled too
            // (VoiceInputService.startToken).
            voiceService.stopRecording()
        }
    }

    // MARK: - What was heard

    /// Ten with what he heard, and what to do with it.
    private var result: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                ParticleCreature(
                    mood: heard.isEmpty ? .idle : .happy,
                    accessories: coordinator.tenWardrobe.outfit()
                )
                .frame(width: VoiceConversationMetrics.creatureSize, height: VoiceConversationMetrics.creatureSize)
                .accessibilityHidden(true)

                Text(heard.isEmpty ? String(localized: "voice.emptyText") : heard)
                    .font(heard.isEmpty ? AppTypography.h3 : AppTypography.h2)
                    .foregroundStyle(heard.isEmpty ? AppColors.Text.secondary : AppColors.Text.primary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .screenPadding()
            .padding(.vertical, AppSpacing.xl)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) { controls }
    }

    private var controls: some View {
        VStack(spacing: AppSpacing.sm) {
            if !heard.isEmpty {
                DSButton(String(localized: "assistant.voice.send"), systemImage: "arrow.up", fullWidth: true) {
                    let text = heard
                    guard !text.isEmpty else { return }
                    HapticManager.light()
                    onSend(text)
                    dismiss()
                }
                .accessibilityIdentifier("assistant.voice.send")
            }
            DSButton(String(localized: "assistant.voice.again"), systemImage: "mic.fill", appearance: .flat, fullWidth: true) {
                voiceService.transcribedText = ""
                start()
            }
        }
        .screenPadding()
        .padding(.bottom, AppSpacing.xl)
    }

    // MARK: - Recording

    private func stop() {
        HapticManager.play(.tap)
        if demoRecording {
            demoRecording = false
            return
        }
        silenceTimer?.cancel()
        // Stopped before the microphone opened: it must not open afterwards.
        startTask?.cancel()
        isStarting = false
        voiceService.stopRecording()
    }

    private func start() {
        startTask?.cancel()
        isStarting = true
        startTask = Task {
            // A cancelled start leaves the state to whoever cancelled it.
            defer { if !Task.isCancelled { isStarting = false } }
            try? await Task.sleep(for: .milliseconds(VoiceInputConstants.autoStartDelayMs))
            guard !Task.isCancelled else { return }
            guard await voiceService.requestAuthorization() else {
                guard !Task.isCancelled else { return }
                isPermissionDenied = true
                showingPermissionAlert = true
                return
            }
            guard !Task.isCancelled else { return }
            do {
                try await voiceService.startRecording()
            } catch {
                guard !Task.isCancelled else { return }
                permissionMessage = error.localizedDescription
                showingPermissionAlert = true
            }
        }
    }
}

/// The listening screen, following the voice. A view of its own, as the level changes about 47
/// times a second: only this redraws, not the sheet.
private struct ListeningConversation: View {
    let voiceService: VoiceInputService
    let words: String
    let accessories: [CreatureAccessory]
    /// Off for the screenshots, where the level stays at zero: Ten then breathes on his own.
    let followsVoice: Bool
    let onStop: () -> Void

    var body: some View {
        VoiceConversation(
            phase: .listening,
            level: followsVoice ? voiceService.audioLevel : nil,
            words: words,
            creatureAccessories: accessories,
            stopLabel: String(localized: "voice.stopRecording"),
            onStop: onStop
        )
    }
}
