---
status: blocked
type: chore
priority: 1
size: s
created: 2026-12-29
updated: 2026-12-30
needs-owner: "1.13 в App Store: гид Тэна меняем в день выхода"
---
# Ten's guide says the free limits once 1.13 is in the store

Why: Ten's server prompt (`server/assistant/src/prompt.ts`) still says that deposits, loans, personal
debts and assets need Tenra Pro. It is true for 1.12, which is in the store, and stops being true with
1.13 ([decision](../decisions/2026-12-29-free-limits.md)).

Done when:
- The guide and the rules (deposits and loans, personal debts, new assets, voice, statement import,
  "Tenra Pro adds") name the free limits, and tell 1.12 from 1.13 by the `state:` line: only 1.13
  sends `deposits N of M free`.
- The guide's line on Analytics describes the new section of 1.13: the period and its chart, until payday,
  what is worth a look, "What if…" with a daily goal, the week's review and purchases marked as one-off;
  an eval case asks for "what if I spend 8 000 a day" (`forecast_balance` takes `spend_per_day`).
- The assistant's evals pass and the server is deployed.
- The nomination says the same (`push-nomination --submit`, on the owner's yes, together with 1.13's; the
  words are in `appstore/nomination.json`). The paywall copies do since 2026-12-29, the review notes since
  2026-12-30.

Notes: 1.13 already tells Ten the places taken, and its tools refuse with the limit in the words, so
until then Ten is only too careful, never wrong about what a tool allowed.
