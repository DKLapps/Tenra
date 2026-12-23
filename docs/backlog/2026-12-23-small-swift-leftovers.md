---
status: ready
type: chore
priority: 3
size: s
created: 2026-12-23
updated: 2026-12-23
---
# Small leftovers for the next Swift change

Why: found while the documents were checked against the code (2026-12-23). Each one starts a macOS
build by itself, so they go with the next change of the app.

Done when:
- `EntityDetailScaffold` no longer calls `swipeActionsContainerIfAvailable()` (the app has no swipe
  actions; its comment, and `WalletCardsView`'s and `VoiceInputView`'s headers, still speak of them);
- comments that name `docs/plan-ten-agent.md`, `docs/plan-notification-capture.md`,
  `docs/plan-threads-videos.md` and `docs/plan-spending-reminder.md` name the domain document or
  `docs/archive/plans/`;
- ✓ (2026-12-23) the package address in `Tenra.xcodeproj/project.pbxproj` and `Package.resolved` is
  `https://github.com/DKLapps/DesignKit` (`scripts/designkit_lint.sh` accepts it, `designkit.yml` does
  not read it; `originHash` is the SHA-256 of the packages' addresses in the file's order); the
  branch's CI build shows that it resolves.
