---
status: ready
type: bug
priority: 3
size: s
created: 2026-12-30
updated: 2026-12-30
---
# The German store description names the iPad

Why: the de-DE description says "das private Haushaltsbuch für iPhone und iPad". Tenra is an iPhone app, the iPad
is deferred ([decision](../decisions/2026-11-26-ipad-deferred.md)).

Done when:
- a `descriptionReplace` pair in `appstore/metadata.json` takes "und iPad" out and `push-metadata --apply` has
  put it on the version in preparation.
