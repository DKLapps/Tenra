---
status: ready
type: bug
priority: 2
size: s
created: 2026-12-29
updated: 2026-12-29
---
# Deletes that do not ask

Why: from the gesture audit of 2026-12-29. Everywhere else a delete asks with an `.alert`
([design-system.md](../design-system.md) §4 Actions); here one tap is final.

Done when:
- an `.alert` asks before the home background's photo is removed;
- one asks before a goal's contribution, a debt's repayment and an asset's valuation are deleted;
- one asks before a chat with Ten is deleted.

Notes: the messages go into all 12 locales; the pattern is `goal.deleteMessage`.
