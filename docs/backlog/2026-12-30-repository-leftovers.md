---
status: ready
type: chore
priority: 3
size: s
created: 2026-12-30
updated: 2026-12-30
---
# Leftovers in the repository

Why: found by the documentation check of 2026-12-30.

Done when:
- `build/capture_all.log` (a capture log of 4 November, in git although `build/` is ignored) is out of the
  repository;
- the block `experiment` of `appstore/product-pages.json` (the page test stopped on 2026-10-19) is either
  replaced by a new test or removed together with `push-experiment`'s need for it and the lines of
  [asc.md](../asc.md);
- `PrivacyInfo.xcprivacy` is compared with the store's App Privacy label: the label names Customer Support and
  Purchase History, the file does not;
- after the owner's yes: the probe branches (`claude/*-probe*`, `claude/audit-repro`, `mockups/*`,
  `onboarding-shots/*`) are deleted and the three temporary workflows without a file are switched off in Actions.
