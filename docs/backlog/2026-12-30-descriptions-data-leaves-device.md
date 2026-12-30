---
status: ready
type: content
priority: 2
size: s
created: 2026-12-30
updated: 2026-12-30
---
# Some App Store descriptions say more about privacy than is true

Why: the German description says that data leaves the device only with the iCloud backup, the Japanese
one that it is kept only on the device and in iCloud and that "iCloud sync" is supported. Tenra also
sends usage counts and error reports (its server and PostHog, without names or amounts), and, after consent,
questions to Ten's cloud. The privacy policy and the App Review notes say so; the descriptions should not
disagree. Korean says "only on my device and iCloud" too.

Done when:
- the eleven long descriptions (`asc.py metadata --descriptions`) say only what the policy says about where
  the records are kept, in words that stay true with the statistics on;
- the changes are in `appstore/metadata.json` (`descriptionReplace`) and pushed to a version in preparation.

Notes: found while checking 1.13's texts; the same words are in the store with 1.12.
