# Tenra 1.11: What's New and the checklist

1.10 has been in the store since 2026-12-03 (build 95). Its notes are in
[archive/release-notes-1.10.md](archive/release-notes-1.10.md). **The next version is 1.11**, the
update that the featuring nomination promises for the last week of December. The dates come from
[plan-sales.md](plan-sales.md) §7:

- build on 15.12;
- phone checks on 16-19.12;
- sent by 19.12 with manual release;
- released on 26.12, before the featuring window of 29.12-19.01.

The retention changes chosen from the usage data join it on 15.12.

What's New is written with the 1.11 build. It goes in 14 blocks (en-US, ru, en-GB with ru's text,
de-DE, es-ES, es-MX, fr-FR, fr-CA, tr, pt-BR, it, uk, ja, ko), as in
[archive/release-notes-1.10.md](archive/release-notes-1.10.md). `prepare-version` (Actions → App
Store Connect, [asc.md](asc.md)) pastes them into App Store Connect. No em dashes (user rule).

## In this version (in `main`)

- **The rating ask** (the founder's decision of 2026-12-07,
  [backlog/2026-12-07-more-ratings.md](backlog/2026-12-07-more-ratings.md)):
  - The «Нравится Tenra?» survey is gone. Apple's own window is asked for directly
    (`RatingPromptService`, App Review guideline 5.6.1).
  - It is asked after 3 entries of the person's own, on a later calendar day than the install.
    The old rule was 5 entries and a second session. Ten's waiting feedback question no longer
    holds it back.
  - It is asked at five moments, once per version:
    - an insight opened;
    - the year in review closed;
    - the last of Ten's moments closed;
    - a trial or a purchase made;
    - Ten's "good" answer in the feedback talk.
  - Apple decides whether the window shows, and shows it at most 3 times a year.
  - Unhappy people still have Ten's feedback talk.
- **New icons** (the owner's decision of 2026-12-09, DesignKit 8.32.0, PR 183): every icon in the app
  and the "For today" widget is from the Phosphor set (`DesignKitTheme.symbols = .phosphor`,
  [design-system.md](design-system.md) §2). The category icon picker offers only icons with a
  Phosphor pair; a category icon picked earlier without one keeps Apple's. Siri, App Shortcuts
  and the Control Center control keep Apple's symbols. What's New gets a line on it.
- **«Оценить Tenra» in Settings › About**: the row opens the App Store's review page
  (`action=write-review`). It works at any time, outside Apple's limit.
- **Counters** ([domains/analytics.md](domains/analytics.md)):
  - `rating` counts `asked` (Apple's window requested) and `settings` (the row tapped);
  - `active_week` counts an install that opens the app a second time in one ISO week.
  - `app-stats` shows them. The server takes them from the deploy before 1.11 (it refuses a batch
    with an unknown counter).

- **The first expense in onboarding** ([plan-sales.md](plan-sales.md) §5 A1 and A2, the
  founder's choice of 2026-12-10):
  - The last onboarding step is the first expense: an amount, one of the first six picked
    categories, and «Напоминать вечером», on by default. The button reads «Записать» with an
    amount and a category, «Начать» without; it saves the account, the categories and the
    expense, turns the reminder on (the notification permission question comes here, before
    the paywall), then the trial offer. The ✕ saves the rest and keeps the reminder's choice.
  - The auto-capture step is gone from onboarding: its setup stays on Home's card.
  - The account step opens with «Карта» typed in, so «Далее» works at once.

- **Ten's chat has a new look**: Ten sits in a glass circle in the middle of the bar with a
  capsule that says what it is doing, its replies come in grey bubbles, and the steps of each
  answer appear live under the question and fold into one line when the answer is ready.

- **Ten proposes a new order of the categories** ([plans/2026-12-10-ten-full-agent.md](plans/2026-12-10-ten-full-agent.md)
  §5.3): «наведи порядок в категориях» gives one card with every change (merge twins, make a small
  category a subcategory, move a catch-all's merchants, delete an unused one, and to see more:
  split a large category into subcategories by merchant, a new category for merchants that fit
  none), each with its reason and a tick; «Применить N» applies the ticked ones, one Undo takes
  them all back.

- **Ten's replies name things as capsules** ([plans/2026-12-11-ten-reply-ui.md](plans/2026-12-11-ten-reply-ui.md),
  stage 1, DesignKit 9.2.0 `InlineToken`): a category, an account, a merchant or a subcategory in
  Ten's text is a small capsule with its icon and colour, a tap opens it; amounts and changes from
  Ten's results sit in the line, a change on a green or red capsule; a day is in the app's format.

## Phone checks

- **Ten's capsules**: ask «На что ушли деньги в октябре?» and «Сколько я потратил в кафе?».
  Categories in the text are capsules on the line's baseline, the same size as the text, in
  light and dark and at a large text size; a tap opens the category inside Ten's screen; a
  merchant shows its logo once loaded. Text in Ten's bubble is no longer selectable when it has
  capsules.

- **Rating ask**:
  1. Use a build run from Xcode on a fresh install. Apple never shows its window in TestFlight
     builds, and a debug build shows it every time it is asked for.
  2. Record 3 expenses on the install day, open an insight: nothing shows.
  3. The next day, open an insight: Apple's window shows about 3 seconds later, over a clear
     screen (no sheet, no Ten's moment).
  4. Open an insight again in the same version: nothing.
  5. On a TestFlight build, check `app-stats` the day after instead: `rating` `asked` has its
     count.
- **«Оценить Tenra»**: Settings › About, the first row. It opens the App Store on Tenra's review
  page. Check VoiceOver, and light and dark mode.
- **Onboarding** (Settings › Diagnostics › reset onboarding, or a fresh install):
  1. The account step shows «Карта», «Далее» is on. Type another name: it is kept.
  2. The last step: six categories, three a row; tap one, type an amount: the button reads
     «Записать». Tap it: the notification question, then the paywall (or Home). On Home the
     expense is today's, in that category, on «Карта».
  3. Again with no amount: the button reads «Начать», no expense on Home.
  4. Again with the reminder off and the ✕: no notification question; Settings › Reminder is off.
  5. Home shows the auto-capture card. VoiceOver on the categories, light and dark mode.
- **Icons**: tabs, toolbars, menus, rows, the category grid and an entity's hero show Phosphor
  icons. The category picker (a new category) lists only Phosphor icons; an old category with
  an icon outside the set still shows Apple's. The "For today" widget (Home Screen and Lock
  Screen) shows Phosphor's sun and category icons; the Control Center control keeps Apple's
  plus. Light and dark mode.
- **1.10's phone checks** are still open: they were not done before 1.10 was sent
  ([archive/release-notes-1.10.md](archive/release-notes-1.10.md) §Phone checks).

## Submission checklist

1. **Ten's server is deployed** (Actions → Assistant server → `deploy`) with the `rating` and
   `active_week` counters, before the 1.11 build reaches TestFlight users. Done on 2026-12-08
   from `main` after PR 173 (Worker version 2523a8d2).
2. **CI is green**, then a TestFlight build of 1.11 on 15.12.
3. **The phone checks above**, on that build.
4. **What's New** in the 14 blocks, then `prepare-version --version 1.11 --build <n>`.
5. **App Review notes** (`asc.py review-notes --version 1.11 --apply`). The rating ask uses
   `AppStore.requestReview`, and the Settings row links to the App Store's review page.
6. **One submission**, `asc.py prepare-review --version 1.11`, sent by 19.12 with manual release
   on 26.12. The founder sends it, or `--submit` on the founder's word.
7. **Two weeks after release**: the number of ratings goes into
   [promotion-plan.md](promotion-plan.md) §6. The backlog task closes then.
