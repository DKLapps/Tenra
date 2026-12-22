//
//  OnboardingWelcomeStep.swift
//  Tenra
//
//  NavigationStack root for onboarding. Drives the icon-cycle via TimelineView
//  and stacks the synced title/subtitle just above the primary CTA so the
//  copy reads alongside the action, not floating under the hero. No accent glow under
//  the text (owner, 2026-12-21: grey text on the accent reads poorly), as on the data steps.
//
//  The slides, in the order the store sells them: auto-capture, Ten (where the assistant runs;
//  its hero is Ten itself), everything in one place, privacy. Each slide gets a fresh hero
//  (`.id`), so its bounce and rings start with it and the swap is one blur crossfade.
//
//  When the user advances past welcome (`vm.path` becomes non-empty), the
//  TimelineView and its keyframe animators are torn down — the welcome view
//  is invisible behind the pushed step, no need to keep ticking. They are
//  reconstructed with a fresh `startDate` if the user pops back.
//

import SwiftUI

struct OnboardingWelcomeStep: View {
    @Bindable var vm: OnboardingViewModel

    @State private var startDate: Date = .now

    /// Onboarding hero phase spring — component-local per design-system §9
    /// (no inline `.spring(...)` literals in view bodies).
    private static let phaseSpring: Animation = .spring(response: 0.55, dampingFraction: 0.85) // design-lint:ignore the welcome choreography's own spring

    /// A slide: an SF Symbol hero, or Ten (`symbol` nil).
    private struct Phase {
        let symbol: String?
        let title: String
        let subtitle: String
    }

    private static let phases: [Phase] = {
        var phases = [
            Phase(
                symbol: "wave.3.right",
                title: String(localized: "onboarding.welcome.page2.title"),
                subtitle: String(localized: "onboarding.welcome.page2.subtitle")
            ),
        ]
        if AssistantAvailability.isAvailable {
            phases.append(Phase(
                symbol: nil,
                title: String(localized: "onboarding.welcome.ten.title"),
                subtitle: String(localized: "onboarding.welcome.ten.subtitle")
            ))
        }
        phases += [
            Phase(
                symbol: "chart.pie.fill",
                title: String(localized: "onboarding.welcome.page1.title"),
                subtitle: String(localized: "onboarding.welcome.page1.subtitle")
            ),
            Phase(
                symbol: "lock.shield.fill",
                title: String(localized: "onboarding.welcome.page3.title"),
                subtitle: String(localized: "onboarding.welcome.page3.subtitle")
            ),
        ]
        return phases
    }()

    /// A larger hero than DesignKit's default (100): the icon reads from across the room. The
    /// rings keep about the same reach (`iconSize / 2 * pulseScale`).
    private let config = LoopOnBoardingConfig(pulseScale: WelcomeHeroMetrics.pulseScale, iconSize: WelcomeHeroMetrics.iconSize)

    var body: some View {
        Group {
            if vm.path.isEmpty {
                animatedWelcome
            } else {
                Color.clear
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        // A new phone or a reinstall: the backups iCloud Drive kept (CloudBackupService).
        .task { await vm.checkForCloudBackups() }
        .sheet(isPresented: $vm.showingRestore) {
            if let cloudSync = vm.cloudSyncViewModel {
                OnboardingRestoreSheet(vm: vm, cloudSync: cloudSync)
            }
        }
        .onChange(of: vm.path.isEmpty) { _, isBackOnWelcome in
            if isBackOnWelcome {
                // Restart the phase cycle from index 0 when the user pops back.
                startDate = .now
            }
        }
    }

    private var animatedWelcome: some View {
        let timelineDuration = CGFloat(config.phaseUpdateAfter) * 3.0

        return TimelineView(.periodic(from: startDate, by: timelineDuration)) { ctx in
            let diff = Int(startDate.distance(to: ctx.date)) / (config.phaseUpdateAfter * 3)
            let index = diff % Self.phases.count
            let phase = Self.phases[index]

            VStack(spacing: 0) {
                Spacer()

                hero(for: phase)
                    .id(index)
                    .transition(.blurReplace)

                Spacer()

                VStack(spacing: AppSpacing.sm) {
                    Text(phase.title)
                        .font(AppTypography.h3)
                        .foregroundStyle(AppColors.Text.primary)
                        .multilineTextAlignment(.center)
                    Text(phase.subtitle)
                        .font(AppTypography.body)
                        .foregroundStyle(AppColors.Text.secondary)
                        .multilineTextAlignment(.center)
                }
                .screenPadding()
                .id(index)
                .transition(.blurSlideHero)
                .padding(.bottom, AppSpacing.xl)

                Button {
                    vm.startDataCollection()
                } label: {
                    Text(String(localized: "onboarding.cta.start"))
                        .frame(maxWidth: .infinity)
                }
                .dsButton()
                .screenPadding()
                .padding(.bottom, vm.hasCloudBackup ? AppSpacing.sm : AppSpacing.lg)

                // A backup in iCloud (a new phone, a reinstall): bring the data back instead
                // of starting over.
                if vm.hasCloudBackup {
                    Button(String(localized: "onboarding.restore")) {
                        vm.showingRestore = true
                    }
                    .dsButton(.flat, role: .neutral, size: .medium)
                    .padding(.bottom, AppSpacing.lg)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(Self.phaseSpring, value: index)
            .sensoryFeedback(.selection, trigger: index)
        }
    }

    @ViewBuilder
    private func hero(for phase: Phase) -> some View {
        if let symbol = phase.symbol {
            LoopOnboardingHero(symbol: symbol, config: config)
        } else {
            ParticleCreature(mood: .happy)
                .frame(width: WelcomeHeroMetrics.tenSize, height: WelcomeHeroMetrics.tenSize)
                .accessibilityHidden(true)
        }
    }
}

private enum WelcomeHeroMetrics {
    static let iconSize: CGFloat = 140
    static let pulseScale: CGFloat = 9
    /// Ten fills about the rings' first swell.
    static let tenSize: CGFloat = 200
}

#Preview("Onboarding — Welcome") {
    let vm = OnboardingViewModel.makeForTesting()
    return NavigationStack {
        OnboardingWelcomeStep(vm: vm)
    }
}
