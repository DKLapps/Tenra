---
status: ready
type: growth
priority: 3
size: s
created: 2026-12-30
updated: 2026-12-30
---
# Store keywords that did not fit

Why: the keyword field is full (98 to 100 characters of 100) in most of the 14 locales, so words of `keywordsAdd`
in `appstore/metadata.json` never reached the store: "manager" and "subscriptions" in en-US, «подписки» and
«контроль» in ru, "abos" in de and so on. The custom page "Subscriptions" has no keyword linked in ru, uk and
es for the same reason.

Done when:
- `push-metadata` prints no "no room for": in each locale a weaker word gave its place
  (`keywordsRemove`), or the word left `keywordsAdd`;
- "Subscriptions" has a linked keyword in ru, uk and es (`push-custom-pages`);
- the keywords went to the store with a version ([promotion-plan.md](../promotion-plan.md) §5 C).

Notes: the field is not public, read it by a sealed run ([asc.md](../asc.md)).
