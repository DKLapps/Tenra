---
status: blocked
type: chore
priority: 2
size: s
created: 2026-11-26
updated: 2026-12-23
needs-owner: "confirm in the Anthropic console that the 'Tenra eval' workspace has its own spend limit (about $15 a month)"
---
# The eval's own Anthropic workspace

Why: the evals must not spend from the limit that keeps Ten talking.

Done when:
- the "Tenra eval" workspace is confirmed to have its own spend limit (about $15 a month covers two
  release evals on Haiku and Sonnet).

Notes: the `eval` and `eval-valuation` jobs of `assistant.yml` read `ANTHROPIC_EVAL_API_KEY` since
2026-11-06 and have run on it since 12.11 (the deploy keeps `ANTHROPIC_API_KEY`).

Found by the release audit of 2026-10-15 (details and file references:
[archive/release-audit-1.6-2026-10-15.md](../archive/release-audit-1.6-2026-10-15.md)).
