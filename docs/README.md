# Tenra — Documentation

Every current document lives in `docs/`. Everything that is no longer current lives in
`docs/archive/`. [CLAUDE.md](../CLAUDE.md) routes Claude to the right file by what is being edited;
this file is the full index.

## Rules

1. **Current docs only, in `docs/`.** A document is current when it describes the app as it is
   now or work still in flight. Nothing documentation-like lives elsewhere in the repo, apart from
   the files tools require at fixed paths: `CLAUDE.md`, `AGENTS.md`, `.claude/skills/*/SKILL.md`.
2. **Flat, with the standard's folders:** `domains/` (one file per domain), `public/` (the GitHub
   Pages site), `backlog/`, `plans/`, `decisions/` and `archive/` (the project standard, its block
   in [CLAUDE.md](../CLAUDE.md)). Everything else sits in `docs/` itself.
3. **Work in flight:** a new design or plan is a file in `plans/` (`<date>-<topic>.md` with its
   header); the plans already in flight keep their names (`plan-<topic>.md`) until they land. The
   What's New of the version being prepared is `release-notes.md`. Open items and ideas are tasks in
   [backlog/](backlog/), a file each; decisions are files in [decisions/](decisions/).
4. **Stale goes to `docs/archive/`, in the same commit that makes it stale.** A plan that landed,
   was reverted or rejected → `archive/plans/`; release notes once the version ships →
   `archive/release-notes-<version>.md`; a finished audit or report → `archive/`; a spec the code
   has moved past → `archive/specs/`, after its lasting rules are folded into the domain doc.
   Archived files are history: don't update them, don't route to them for current rules.
5. **Names: lowercase, words joined by hyphens**, for files and folders, in `archive/` too:
   `promotion-plan.md`, `performance-audit-2026-07.md`. Dates are ISO (`2026-10-09`). Exceptions:
   `README.md` and locale codes (`pt-BR.md`).
6. **No history in current docs.** "Before X it did Y", bug stories, dated audit notes and
   finished checklists belong in the commit message or the archive; a doc states what is true now.
7. **Skills that write documents elsewhere by default** (superpowers → `docs/superpowers/`,
   GSD → `.planning/`) write their design and plan to `docs/plans/` and fold lasting rules into the
   domain doc.
8. **A new document gets a row in this index**; a new domain also gets a row in the
   [CLAUDE.md](../CLAUDE.md) "When to Read Which Doc" table.
9. **Every change updates the docs it makes stale, in the same commit.** Before committing, bring up
   to date what the change touches:
   - the domain doc of the area (`domains/*.md`, `design-system.md`, `architecture.md`, `asc.md`, …),
     and CLAUDE.md when a rule, a command or a workflow changes;
   - the plan in flight: tick the item, rewrite its status line, move the plan to `archive/plans/` once
     it has fully landed;
   - `backlog/`: the task that landed moves to `archive/backlog/` with `status: done`; a decision that
     changed is rewritten in `decisions/`, the replaced one moves to `archive/decisions/`;
   - a change the user sees: `release-notes.md` (What's New in all 14 storefronts, the submission
     checklist);
   - a TestFlight build, a release, App Store Connect or metrics work: `promotion-plan.md` (§1, §6, §7).
10. **A plan is re-checked against the code, not only on the lines a change touched**: when a session
    picks up planned work, before release prep, and in the Saturday session
    ([promotion-plan.md](promotion-plan.md) §7). For each open item verify in the code and `git log`
    whether it landed; fix the marks and every stale statement (a "blocked until" that no longer holds,
    a merged PR still listed as open, a renamed screen, a build number). Fix only the plan of the current
    task; what is stale in another plan becomes a task in `backlog/` (the Saturday session's task is the
    check of all plans, so there it covers them all). A stale plan is a bug: the next session acts on it.
11. **What fits in a domain doc is not written into CLAUDE.md**: it holds the routing table and the
    rules that apply to any change.

## Project-wide references

| File | Purpose |
|------|---------|
| [architecture.md](architecture.md) | MVVM + Coordinator, TransactionStore, BalanceCoordinator, Repository, CoreData v19, backups |
| [concurrency.md](concurrency.md) | Swift 6 concurrency, CoreData threading and write order on fresh contexts, `@Observable` rules, DataSnapshot |
| [design-system.md](design-system.md) | Tenra on DesignKit: the bridge and hooks, what stays in Tenra, screen patterns, amount formatting, dates and category styling, effects in use (tokens and components: DesignKit's own docs) |
| [gotchas.md](gotchas.md) | SwiftUI layout, performance hot paths, previews, ignorable console warnings |
| [testing.md](testing.md) | What a cloud session can check and what only CI can, building and profiling on a Mac, the rules for tests |
| [localization.md](localization.md) | Locales, rules for changing a string, permission prompts, adding a language |

## Domains

| File | Purpose |
|------|---------|
| [domains/analytics.md](domains/analytics.md) | The app's usage counts: milestones once per install and counters, no identifier, `/v1/events`, the `app-stats` report, the statistics switch; PostHog by install id (funnels, errors, retention, churn) |
| [domains/accounts.md](domains/accounts.md) | Account, series and parsed-date indexes, AccountDetailView read contract, ranking |
| [domains/assets.md](domains/assets.md) | Assets (homes, cars): storage (v17-v19), characteristics, value, gain, growth a year, share and loan, rent and upkeep, the sale, net worth, the Pro gate, screens |
| [domains/assistant.md](domains/assistant.md) | Ten, the AI assistant: architecture, tools, reply blocks, threads and facts, "Ten writes", the server and its protocol, App Attest, limits, privacy, setup and eval |
| [domains/categories.md](domains/categories.md) | Category, subcategory and budget aggregates, style cache, reorder |
| [domains/charts.md](domains/charts.md) | Insight charts (DesignKit + `PeriodChartAdapters.swift`), scrolling, sparklines |
| [domains/csv.md](domains/csv.md) | CSV import/export round-trip rules |
| [domains/currency.md](domains/currency.md) | FX rates, providers, prewarm, base-currency aggregation |
| [domains/deposits.md](domains/deposits.md) | Interest accrual, capitalization, account ↔ deposit conversion |
| [domains/goals-and-debts.md](domains/goals-and-debts.md) | Savings goals and personal debts: storage (v15), saved amount and progress, settling, the Pro gate, screens |
| [domains/import.md](domains/import.md) | Statement and receipt recognition, DocumentSnapshot seam, Apple Intelligence policy |
| [domains/insights.md](domains/insights.md) | InsightsService, DataSnapshot, PreAggregatedData, signal notifications, the metric catalogue |
| [domains/intents.md](domains/intents.md) | App Intents and Siri, App Shortcuts, the Wallet automation and merchant memory |
| [domains/loans.md](domains/loans.md) | Payments, linking, amortization |
| [domains/logos.md](domains/logos.md) | Logo provider chain, ServiceLogoRegistry |
| [domains/premium.md](domains/premium.md) | Tenra Pro in the code: RevenueCat behind `PremiumManager`, gates and placements, the paywall sheet, offer codes, what is gated and what is free, Founding Users, testing purchases |
| [domains/recurring.md](domains/recurring.md) | Series and occurrences, frequency cases |
| [domains/transactions.md](domains/transactions.md) | TransactionStore CRUD, FRC, batch operations |
| [domains/voice.md](domains/voice.md) | Voice input, speech recognition, draft resolution, EdgeGlow and the orb |

## Product and release

| File | Purpose |
|------|---------|
| [promotion-plan.md](promotion-plan.md) | The product, Tenra Pro and the growth plan: facts, releases, decisions, channels, weekly metrics. Living doc |
| [release.md](release.md) | How a version is released, the same for each: the order of steps and who does what, the server deploy, TestFlight, texts, `prepare-version`, the owner's yes, submission, what to check after |
| [release-notes.md](release-notes.md) | The next version in preparation (1.13), only what is particular to it: its What's New, what it brings, the phone checks, what is still open |
| [asc.md](asc.md) | App Store Connect, TestFlight and Apple Ads from a cloud session (`appstore/asc.py`, `appstore/ads.py`, workflows) |
| [threads.md](threads.md) | The Tenra account on Threads: replies to people asking for an expense tracker and a few posts, from `social/threads.json`: posts published by Actions without approval, replies after the founder's yes (`scripts/threads.py`, `threads.yml`), Ten's voice, where to reply and where not, the one-time setup, the token, how to measure |
| [project.md](project.md) | The project's passport: what Tenra is, its stage, its links |
| [backlog/](backlog/) | Open items and ideas not planned yet, a file per task |
| [decisions/](decisions/) | Decisions that stand, a file per decision |
| [plans/](plans/) | New designs and plans in flight |
| [plans/2026-12-30-analytics-screen.md](plans/2026-12-30-analytics-screen.md) | Plan in work, approved 2026-12-30 for 1.13: Analytics' new screen, buttons on its cards, "What if…", the week's review |
| [plans/2026-12-10-ten-full-agent.md](plans/2026-12-10-ten-full-agent.md) | Plan in work, approved 2026-12-11: Ten as a full agent in the app (the dialog with Ten in the navigation bar, every action of the app with what Ten does now, the action catalog, change sets with Undo, category audit v2 first) |
| [plan-assistant-ios27.md](plan-assistant-ios27.md) | Plan, not started: Ten on Apple's models (Private Cloud Compute, on device) behind a router, and Siri on iOS 27 |
| [plan-ten-gamification.md](plan-ten-gamification.md) | Plan in work: Ten's emotions in the app's big moments (in the store since 1.10), the wardrobe in five places and four looks with characters of their own (1.13, all free), what is left of the wardrobe ([task](backlog/2026-12-24-ten-wardrobe-rest.md)), and separate 3D characters, sold later, not started (decisions R1-R7, O1-O4; prototypes in §14) |
| [plan-investments.md](plan-investments.md) | Plan, owner's decisions taken 2026-10-16, not started: investment portfolios (KASE and US stocks, ETFs, crypto on exchanges and wallets, gold and silver by weight at the XAU and XAG rates), quote sources and their licences, read-only exchange keys, purchases in parts (trade journal, average cost, XIRR), what Ten may and may not say about investments |
| [plan-assets-roadmap.md](plan-assets-roadmap.md) | Plan in work: what comes after assets phases 1-4 ([the audit](archive/assets-audit-2026-11-02.md)). In the store: valuation from listings (Tenra Pro, 10 a month), the characteristics, schema v19; next: price tracking, the core's gaps, money around an asset, net worth with investments (decisions D1-D12) |
| [plan-growth.md](plan-growth.md) | Plan in flight, accepted 2026-11-10: the order of work towards revenue (retention, conversion, the EU, organic traffic, scale), why ads in Kazakhstan do not pay back alone, and the site's calculators (how they are built and checked) |
| [plan-sales.md](plan-sales.md) | Plan in flight, proposed 2026-11-25: sales and retention. The app's own anonymous usage counting on Tenra's server (events, reports, the metrics page), the retention and trial mechanisms in order of effect, a targeted redesign of the first run |
| [public/](public/) | The site (GitHub Pages): the landing pages and the deposit and loan calculators in ru, kk and en (built by `scripts/build_site.py`, [plan-growth.md](plan-growth.md) §4), privacy policy, terms of use, support |

## Archive

[archive/](archive/) holds over 500 historical files: completion reports, bug analyses,
migration guides, finished plans and specs, the July 2026 localization plan, earlier versions of
the product docs. Their lasting rules are already in the docs above; read them for history, not
for current rules.
