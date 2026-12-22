---
status: blocked
type: feature
priority: 2
size: s
created: 2026-12-22
updated: 2026-12-22
needs-owner: "nothing: waits until 1.13 is what most people have"
---
# Ten: regular income as a draft again

Why: `draft_recurring` drafts only money that goes out (prompt 2026-12-22.1). A salary was taken
too, and the app before 1.13 keeps such a series as an expense. 1.13 saves it as income.

Done when:
- most installs are 1.13 or later (Actions → Assistant server → app-stats, builds);
- `draft_recurring` takes regular income again, and the eval's `ru-salary-not-recurring` and
  `en-salary-not-recurring` expect the draft;
- the app's draft card shows it as income (a test on `AgentDrafts`).
