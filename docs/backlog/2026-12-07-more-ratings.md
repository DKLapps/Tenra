---
status: blocked
type: growth
priority: 1
size: m
created: 2026-12-07
updated: 2026-12-07
needs-owner: "drop the «Нравится Tenra?» survey and call Apple's prompt directly (yes or no)"
---
# More App Store ratings

Why: Tenra has had 5 ratings in KZ (5.0) since 14.11, with no new ones in three weeks of about
600 installs, while Apple Ads pays for every install. A store page with five ratings converts
worse than one with dozens, and the founder wants ratings pushed (2026-12-07).

Done when:
- the rating request reaches people after 3 own entries and a second day (not 5 entries);
- Ten's waiting feedback question no longer blocks it;
- it also fires at the year in review (from 15.12), a trial started, a goal reached and the first
  automatic capture;
- Settings has a "Rate Tenra" row (the `action=write-review` link);
- the survey shown, its answers and Apple's prompt requested are `UsageEvents` counters, visible
  in `app-stats`;
- shipped in 1.11 and the ratings count is in `docs/promotion-plan.md` §6 two weeks later.

Notes:
- Why so few now: `RatingPromptService` asks only after 5 own entries and a return, which 16% of
  1.10's installs reach (`app-stats`, week 2026-W49); then the survey stands between them and
  Apple's window, Ten's feedback question on Home suppresses it, and Apple shows its own window
  at its discretion (3 times a year at most).
- The founder's question: the survey keeps unhappy people away from the stars but costs a step,
  and a dismissed survey counts as asked for the whole version. App Review guideline 5.6.1
  wants Apple's API; unhappy people still have Ten's feedback talk.
- No rewards for ratings: Apple forbids incentivized reviews.
- Quick win outside the code: the founder asks people who use Tenra to rate it, with the link
  https://apps.apple.com/app/id6761530361?action=write-review.
