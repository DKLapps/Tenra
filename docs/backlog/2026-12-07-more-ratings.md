---
status: in-progress
type: growth
priority: 1
size: m
created: 2026-12-07
updated: 2026-12-11
branch: claude/wizardly-bardeen-bri3lu
pr: 173
---
# More App Store ratings

Why: Tenra has had 5 ratings in KZ (5.0) since 14.11, with no new ones in three weeks of about
600 installs, while Apple Ads pays for every install. A store page with five ratings converts
worse than one with dozens, and the founder wants ratings pushed (2026-12-07).

Done when:
- the «Нравится Tenra?» survey is gone and Apple's prompt is asked for directly (the founder's
  "да", 2026-12-07);
- the rating request reaches people after 3 own entries and a later day than the install (not 5
  entries);
- Ten's waiting feedback question no longer blocks it;
- it also fires when the year in review closes (from 15.12), a trial or purchase is made, and
  Ten's moments close (a goal reached, the first automatic capture);
- Settings has a "Rate Tenra" row (the `action=write-review` link);
- Apple's prompt requested and the Settings row tapped are `UsageEvents` counters, visible in
  `app-stats`;
- shipped in 1.11 and the ratings count is in `docs/promotion-plan.md` §6 two weeks later.

Status 2026-12-08: the code, counters and docs are in `main` (PR 173, the founder's "да"), and
Ten's server takes the new counters (deployed 08.12); the 1.11 release and the count two weeks
after it remain.

Notes:
- Why so few now: `RatingPromptService` asks only after 5 own entries and a return, which 16% of
  1.10's installs reach (`app-stats`, week 2026-W49); then the survey stands between them and
  Apple's window, Ten's feedback question on Home suppresses it, and Apple shows its own window
  at its discretion (3 times a year at most).
- The survey kept unhappy people away from the stars but cost a step, and a dismissed survey
  counted as asked for the whole version. App Review guideline 5.6.1 wants Apple's API; unhappy
  people still have Ten's feedback talk.
- No rewards for ratings: Apple forbids incentivized reviews.
- Quick win outside the code: the founder asks people who use Tenra to rate it, with the link
  https://apps.apple.com/app/id6761530361?action=write-review. The founder took it on 2026-12-11
  (done on our side).
