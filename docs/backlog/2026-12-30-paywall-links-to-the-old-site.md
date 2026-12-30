---
status: blocked
type: chore
priority: 2
size: s
created: 2026-12-30
updated: 2026-12-30
needs-owner: "«да» на правку живых пейволлов: ссылки на политику и условия во всех 18 копиях"
---
# The paywalls link the site's old address

Why: the RevenueCat paywalls (18 copies) link the privacy policy and the terms on `dkicekeeper.github.io`.
The site lives on `dklapps.github.io` since 2026-12-10; the old address answers 404 and moves people on by a
script, so a person arrives, and a check that runs no scripts does not.

Done when:
- every copy links `https://dklapps.github.io/Tenra/privacy-policy.html` and
  `https://dklapps.github.io/Tenra/terms-of-use.html`, and nothing else in it changed;
- the drafts were rendered and shown before `publish-paywall`.

Notes: how a paywall is edited: [promotion-plan.md](../promotion-plan.md) §2, [asc.md](../asc.md). The address in
App Store Connect is set by `push-metadata` ([release-notes.md](../release-notes.md)).
