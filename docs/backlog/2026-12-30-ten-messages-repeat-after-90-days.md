---
status: ready
type: bug
priority: 2
size: s
created: 2026-12-30
updated: 2026-12-30
---
# Ten's one-time messages come back after 90 days

Why: `AssistantInbox.post` drops posted keys older than `rememberDays` (90), so messages meant to come
once are posted again while their condition holds: "a long loan without an asset" (`loanAsset:`; the
owner's decision D7 in [plan-assets-roadmap.md](../plan-assets-roadmap.md) §8: once a loan, ever), the
auto-capture hint (`setup:`, once) and an out-of-date asset (`asset:`, once a half-year). The code's own
comment says "a message gone from the list still never posts again".

Done when:
- `loanAsset:` and `setup:` keys are never dropped, `asset:` keys live at least 185 days, the rest keep 90;
- `AssistantInboxTests` pins it;
- the note about 90 days leaves [domains/assistant.md](../domains/assistant.md) §6 and
  [domains/assets.md](../domains/assets.md).

Notes: found by reading the code, not seen on a phone.
