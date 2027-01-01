# The AI assistant (Ten)

Domain reference for Ten, Tenra's AI finance assistant: the app side (`Tenra/Services/Agent/`,
`Tenra/ViewModels/AssistantViewModel.swift`, `Tenra/Views/Assistant/`), the server
(`server/assistant/`, a Cloudflare Worker) and the protocol between them. Ten shipped in 1.6
(2026-10-19). Open work (the Apple models and Siri on iOS 27) is
[plan-assistant-ios27.md](../plan-assistant-ios27.md), and Ten as an agent for the whole app is
[plans/2026-12-10-ten-full-agent.md](../plans/2026-12-10-ten-full-agent.md), and Ten's looks, wardrobe, quests and moments are
[plan-ten-gamification.md](../plan-ten-gamification.md); smaller open items are in
[backlog/](../backlog/). The original design with its reasoning is archived in
[archive/plans/plan-ai-assistant.md](../archive/plans/plan-ai-assistant.md).

---

## 1. What Ten does

One chat for what a person tells the app and asks it:

| Mode | Example | What comes back |
|---|---|---|
| **Ask** | "How much did I spend on food in October?" | Cards: a metric, a chart, transactions, budgets, an "Open category" button |
| **Do** | "Coffee 1500 and a taxi 2300 from Kaspi", typed or spoken | Draft cards to save or edit; "Undo" after saving |
| **Attach** | A receipt photo, a PDF or CSV statement | A summary card; the app's own review screen saves it |
| **Writes first** | (by itself) "The café budget is almost gone" | A "Ten writes" card on Home; "Go through it" opens a chat |
| **Plan** | "How much can I spend a day until payday?" | A daily amount and the balance forecast with what-ifs |
| **Help with the app** | "How do I open a deposit?", "Where do I fix a transaction?" | The way there in two to four steps, a button when a screen leads there, or a draft when Ten can do it itself |

**Where it runs.** Only where the app has a server address (`TenraAssistantURL` in Info.plist) and
the device has App Attest. There the action tab ("+") is Ten (`CreatureTabLabel`) and the
assistant is that tab's page (`AssistantTab`); elsewhere (Simulator, Mac, no App Attest) "+" stays
"Voice | Import". iOS 26+.

**Entry points** (`AssistantEntryPoints`): the tab; "Ask Ten about the app" in Settings ›
Help (`AssistantTopic.app`: how-to questions). **Ten's home** (`AssistantView`, owner's
choice 2026-11-13: one thing on the screen): Ten at 220 pt with its greeting and one line on what it does,
and under them one card, the first that applies: the message Ten wrote first
(`AssistantNoticesSection`, the same card as on Home), else the insight that matters most now
(`insightCard`: a problem before good news, written as a notice with id `home:<insight id>` and
never posted to the inbox; "Go through it" starts a chat about it, ✕ gives way to the next until
the screen is left; the screen asks for the insights when Analytics has not computed them yet),
else `AutoCaptureSetupCard` while no payment has recorded itself (its button asks Ten how). Over the field one row of chips (the composer bar's `suggestions`): "Record"
focuses the field, "Ask" and "How to" open their questions in the same row with "Back" first
(`HomeMode`; "How to" starts with what the person has not set up yet, two at most,
`AssistantSetupQuestions`: automatic capture, a first budget, a backup in iCloud; decided on the
phone). The latest chats are a page of their own behind the bubble at the top right
(`AssistantPage.chats`), shown once there is a chat; "Ask Ten" first in the "…" menu of an
account, deposit, loan, subscription, category, goal, debt and asset, and as a button with Ten's
glyph in an insight, History and For today on Analytics: the tab opens a **new chat** (the open
one stays kept) with two or three questions about that object over the field
(`AssistantViewModel.startChat(suggesting:)`, shown as the chat's suggestions until the first
message); nothing is sent until the person picks one or types. A ready question tapped under the chart on
Analytics is that pick: it is asked at once (`AssistantTopic.question`). While a reply is still coming its
chat cannot be left, so the questions show on the assistant's home instead. "Go through it" on a
Home notice; a PDF or CSV opened in Tenra from another app.

**The guide to Tenra** (`src/prompt.ts`, "Helping with the app itself" and "The guide to
Tenra"): Ten is the app's help. The guide is written from the code: the layout, how each thing
is added and changed, the settings, what Tenra Pro adds, and what Tenra does not have. It names
screens and buttons in English and Ten says them in the person's language. It holds no prices
and no counts of free answers. Rules: do it with a draft tool when one does it, else the steps
and an `open` block; say only what the guide says; say plainly what Tenra lacks and what it has
instead.

- ⚠️ **A change to a screen, a button's name, a path, a setting or a Pro gate changes the guide
  in the same commit**, with a new `PROMPT_VERSION` and the eval's `howto` cases; a new feature
  adds its paragraph. The guide reaches every shipped version at once, so it describes the
  version in the store, and a feature not yet released waits for its release,
  or says by which line of `<app_context>` Ten tells the versions apart: `settings: sections` is 1.13 and newer (the
  free limits, Settings, Analytics), the eval's `context: "1.12"` leaves it out. Next steps (new
  `open` destinations, prefilled forms): [2026-12-10-ten-full-agent.md](../plans/2026-12-10-ten-full-agent.md).

## 2. Architecture

```
 Ten's tab / entry points / "Open in Tenra" / "Ten writes" on Home
                    │
          AssistantViewModel  ── the thread, streaming, Ten's mood, the allowance
           ├─ AgentFastPath: VoiceInputParser.parseMulti → a draft without a model ("coffee 1500")
           └─ AgentConversation: one turn until render_reply
                ├─ AgentServerClient → server (Cloudflare Worker) → Claude
                └─ FinanceToolkit (on the phone): read, draft and plan tools
                    │
          AssistantReplyView: AgentReply's blocks → the app's own cards
                    │
          TransactionStore, InsightsService, CategoryBudgetService, BalanceCoordinator,
          TransactionDraftService, RecurringStore, GoalStore, DebtStore … (rules unchanged)
```

There is one model, Claude through the server. A router between `AgentConversation` and the server
(`AgentBrain`: Apple on device, Apple Private Cloud Compute) is the open work of
[plan-assistant-ios27.md](../plan-assistant-ios27.md).

**App side, `Tenra/Services/Agent/`:**

| File | What it does |
|---|---|
| `JSONValue`, `AgentWire` | content blocks kept losslessly, the SSE parser (an event also ends at the next `event:` line: `URLSession.lines` drops empty lines) |
| `AgentServerClient` | `POST /v1/turn` to `TenraAssistantURL`; no address, no assistant and no tab |
| `AgentAttestation` | the App Attest key (§8) |
| `AgentConversation` | the loop: stream, tools on the phone, `tool_result`, until `render_reply`; a failed turn is rolled back; `reset()` starts a new thread |
| `FinanceToolkit` (+ `Compute`, `+ Plans`) | the tools (§3); totals through `SummaryCalculator`, sweeps off the main actor |
| `AgentContextBuilder`, `AgentContextSnapshot+Store` | the `<app_context>` block; its language is the app's |
| `AgentReply`, `AgentReplyData`, `AgentPartialReply` | the reply's blocks and their data by reference (§4) |
| `AgentDrafts` (`AgentDraftBook`), `AgentDraftEditor`, `AgentFastPath` | drafts, editing one before saving, the parser path |
| `AgentThreadStore`, `AgentMemory` (`AgentFactStore`) | threads and facts (§5) |
| `AssistantInbox` | "Ten writes" (§6) |
| `AgentAttachment` | an attached receipt or statement (§7) |

The screen: `ViewModels/AssistantViewModel` (the thread, the step named after the running tool, a
failed question with "Retry", `<app_context>` only when it changed) and `Views/Assistant/`.

## 3. Tools (`FinanceToolkit`)

The schemas live on the server (`server/assistant/src/tools.ts`); the phone runs a tool by its
name (`FinanceToolkit.execute`). **Tools always run on the phone**: the model never sees the
database, only the results of the tools it asked for.

| Group | Tools | Built on |
|---|---|---|
| Read | `get_spending_summary`, `compare_periods`, `search_transactions`, `get_accounts`, `get_budgets`, `list_recurring`, `get_insights` (+ health score), `get_goals`, `get_debts`, `get_assets`, `get_net_worth`, `estimate_asset_value`, `convert_currency` | `SummaryCalculator` / `TransactionType.summaryContribution`, `TransactionQueryService`, `BalanceCoordinator`, `CategoryBudgetService.budgetProgress`, `InsightsService`, `SpendingQueryService`, `AssetValuationMath` through `AssetStore`, `NetWorthCalculator` (and the net worth insight's months), `POST /v1/valuation` through `AgentServerClient` (§8) |
| Draft | `draft_transactions`, `draft_budget`, `draft_recurring`, `draft_goal`, `draft_goal_contribution`, `draft_debt`, `draft_debt_repayment`, `draft_asset`, `draft_asset_valuation`, `draft_fact` | `TransactionDraftService.makeDraft` → `commit`, `CategoriesViewModel.setBudget`, `SubscriptionCreationService` + `linkSubcategoriesToTransaction` (red flag 5), `GoalStore`, `DebtStore`, `AssetStore`, `AgentMemory` |
| Find what repeats | `find_recurring_candidates` | `FinanceToolkitCompute.recurringCandidates`: the last 13 months' expenses with no series, grouped by merchant and currency; the same merchant at even gaps (weekly from 4 times, monthly and quarterly from 3, yearly from 2) with amounts within 15%; merchants that are a series already are left out; up to 10, the steadiest first, with the next expected date. Off the main actor. The assistant offers `draft_recurring` for what the person picks; the prompt uses it only when the `reads` line names `recurring_candidates` |
| Payments on review (also "есть продавцы на проверку?": the word review about payments or merchants means this, never `get_merchants`) | `get_review_queue` (the captured payments with a guessed category or account nobody looked at, up to 30, and the count of the screen's questions), `draft_review_confirm` (`transaction_ids` or `all`) | `FinanceToolkit+Review`: `WalletCaptureStore.toReview`; Save does what "Correct" does on To review (`AgentReviewConfirm.confirm` over `WalletPaymentRecorder.confirm`: the category is remembered for the merchant, the account for the card), Undo puts the payment back on review and the merchant and the card as they were remembered (`AgentReviewUndo`). A wrong one is fixed with `draft_transaction_edit`, whose Save confirms it as the edit screen does. The questions (a subscription's charge, a transfer between own accounts) stay on the screen: the `open` destination `review` |
| The monthly tidy-up | `get_cleanup_overview` | `FinanceToolkit.cleanupOverview`: counts from the other sweeps in one call (payments on review and the screen's questions, duplicate groups, unused and idle categories, records without a category, subscriptions with a missed charge). Ten names what needs attention and offers each part as a suggestion chip. The phone posts the notice `tidy:<yyyy-MM>` once a calendar month from 50 records (`AssistantNotices.tidy`, kind `tidy`); "Go through it" asks for the tidy-up |
| Tidy the merchants | `get_merchants` (twelve months of expenses per merchant: records, total, the categories they went to, the remembered category, the brand; names that start alike), `draft_merchant_rule` (`merchant`, `category`), `draft_merchant_brand` (`merchants`, `name`) | `FinanceToolkit+Merchants`: the sweep runs off the main actor keyed by `CategorySuggestionService.normalizedMerchant`; a rule writes `MerchantCategoryMemory` (what a payment that records itself gets), records already saved move with `draft_recategorize`; a brand is `MerchantGroupStore.merge`, refused for a point already in a brand. Undo puts the remembered category back (or forgets it) and splits the brand |
| Asked to do it directly | `draft_reminder` (`text`, `date`, `time`), `draft_spending_reminder` (`on`, `time`), `draft_account_change` (`account`, `name`, `in_total`) | `FinanceToolkit+Actions`: a one-off local notification (`AgentReminderCenter`, id `tenReminder_<uuid>`, asks for notifications when never asked; Undo removes it), the switch and time of `SpendingReminder` (Undo puts the previous ones back), an account's name and `includeInBalance` through `AccountsViewModel.updateAccount` (the balance is untouched). The prompt's rule above them: Ten acts only through tools and blocks and never says it did, will do, will remind or will pass on what no tool of the reply does. Settings without a tool are named with the `open` block `settings`; Tenra Pro is cancelled in the Apple Account (`open` destination `manage_subscription`, a link out of the app) |
| Words for the developer | `draft_feedback` (`text`, `mood`) | `FinanceToolkit+Merchants.draftFeedback`: a card with the words and the button "Send"; Save posts them to `POST /v1/feedback` with source `chat` (`AgentDraftBook.Writer.app(feedback:)`), no Undo once sent. Without the changes line naming feedback Ten promises nothing (older builds). Praise with a wish to leave a review also gets the `open` destination `app_review`: Tenra's "Write a Review" page in the App Store (`AssistantReviewLink`, a link out of the app) |
| Look over the subscriptions | `get_subscription_audit` | `FinanceToolkitCompute.subscriptionAudit`: each subscription with its real charges (the last four, the total), the price change between the last two, `missed` (an active one with no charge for an interval and a half) and the subscriptions sharing its name. Read only: Ten offers a pause (`draft_subscription_state`) or the subscription's screen |
| Set an account's balance | `draft_balance_correction` (`account`, `balance`) | `FinanceToolkit+Accounts`: an everyday account only; Save goes through `AccountsViewModel.updateAccount` with the wanted balance, which back-calculates and persists the starting balance (`persistInitialBalance`), so no income or expense is made up; Undo sets the balance the card showed. The prompt drafts a missing record instead when the user names one |
| Budgets from what is spent | `suggest_budgets` | `FinanceToolkitCompute.budgetSuggestions`: each expense category's spending in the three whole months before this one, the average and the highest, next to its monthly budget and how many of the months went over (a weekly or yearly budget is marked and left alone). Ten offers up to three limits through `draft_budget` |
| Find duplicates | `find_duplicates` | `FinanceToolkitCompute.duplicates`: twelve months of incomes and expenses grouped by day, type, amount, currency and account (a record on no account joins); charges of one series are not a pair; up to 20 groups, newest first, with `same_merchant`. Ten drafts `draft_transaction_delete` for the extra record of the sure pairs and only names the rest |
| Tidy the categories | `get_category_audit` (twelve months per category: records, total and share, last record, unused or idle, how many merchants and the top 8 with their share of its records, subcategories with their use, records without one; pairs of categories of one type sharing merchants, `shared_merchants`; records whose category is gone), `propose_changes` (the whole new order on one card: `rename`, `merge`, `to_subcategory`, `delete`, `move_merchant`, and to add detail `add_subcategory` (a category's records of the named merchants get a new subcategory) and `new_category` (a new expense category, the named merchants' records move in; Undo deletes it once no record uses it), each with a reason; one draft with an `AgentChangePlan`, a tick per change, «Применить N», one Undo; a category is changed by one change at most and one that takes records is not changed itself; operations run new categories and merchants first, then renames, merges and subcategories, then deletions; at most 20 changes and 50 moved records; `<draft_status>` names the unticked changes; the changes line says `plan`, and `expand` for the two adding actions; the prompt looks both ways, folds twins and splits what hides too much, keeps the person's names exactly as they are and never reports a failed call), `draft_category_change` (`name`, `merge_into` or `delete`, exactly one), `draft_subcategory` (a subcategory in a category, made when new, and a merchant's records there tagged with it, up to 300, keeping their tags; Undo puts the tags back and removes what it made) | `FinanceToolkitCompute.categoryAudit` swept off the main actor; `FinanceToolkit+Categories`: a rename goes through `updateCategory` (the name is rewritten on the records), a merge through `TransactionStore.mergeCategory` (records and series take the other name, the category is deleted with its budget, name-keyed indexes rebuilt whole; its subcategories are linked to the other category and remembered merchants follow), a deletion only for a category no record or series uses. Undo: the old name, the category back with its links, `undoCategoryMerge` (records edited since stay). The card is `AssistantPlanCard`. Pinned by `CategoryMergeTests`, `AgentCategoryTests`, `AgentChangePlanTests` |
| Loans and deposits (read) | `get_loans` (what is left, rate, monthly payment and its day, term, payments made and left, interest paid), `get_deposits` (balance, rate, capitalization, posting day, interest accrued since the last posting) | `FinanceToolkit+Accounts`: `LoanInfo`, `DepositInfo`, read only (red flags 2 and 8); the prompt uses them only with the `reads` line of `<app_context>` |
| Pause a subscription | `draft_subscription_state` (pause, resume) | `FinanceToolkit+PlanChanges`; Save through `TransactionStore.pauseSubscription` / `resumeSubscription`, Undo does the other one. A subscription's amount, date and cancellation stay on its screen (the propagation question is asked there, red flag 10): the prompt answers those with the open block "subscriptions" |
| Change a goal or a debt | `draft_goal_change` (name, target, deadline), `draft_debt_change` (due date, note, settle) | `FinanceToolkit+PlanChanges`; Save through `GoalStore.update` / `DebtStore.update` in `Writer.savePlan` after checking the goal or debt is still what the card showed, Undo puts the previous one back; the prompt uses them only when the `changes` line names goals and debts |
| Change what is saved | `draft_transaction_edit` (one income or expense: amount, category, date, note), `draft_transaction_delete` (up to 20), `draft_recategorize` (every record of a merchant, up to 50, to one category: a draft of edits found off the main actor; its card says how many and lists the first 20 as they will be) | `FinanceToolkit+Changes`: ids from `search_transactions`; the card shows the record as it is and as it becomes, or the records that go, and its button reads "Delete" for a deletion; Save goes through `TransactionStore.update` / `delete` after checking the record is still what the card showed (`AgentDraftError.recordChanged`), Undo puts it back with its subcategories. Refused: a transfer, a loan or deposit record, an amount where the record is in another currency than its account (changed in History). A record of a recurring series changes alone, the series never (red flag 10). The prompt uses the two tools only with the `changes` line of `<app_context>` |
| Plan | `forecast_balance` (a daily limit until a date, what-ifs), `simulate_loan` (refinancing, early repayment, an extra payment each month), `project_savings` | the Forecasting insight, `RecurringStore`, `LoanInfo` + `LoanWhatIf`, `SavingsProjection` |

Rules:
- **Writes only through a draft.** A draft tool returns a `draftId`; the person saves it with the
  card's button (the confirmation rule of [intents.md](intents.md) §2.1), and "Undo" removes what
  was saved. `draft_transactions` (expenses and incomes, with a subcategory from `<app_context>`, and
  transfers between two accounts that are not loans, a deposit included, as the manual form allows;
  without `account` the phone takes the usual source of transfers into the target and the card marks
  it as a guess) goes through `makeDraft` as voice and Siri do; the `confirm` card shows the operations as they will
  stand in History, marks a guessed account or category, and saves all or nothing.
  `draft_budget` changes a category's limit (Undo restores it); `draft_recurring` creates a
  subscription or a regular payment through `SubscriptionCreationService`, the subscription
  screen's path (Undo deletes the series and what it created). An expense or income is edited on
  the card before saving: the voice form opens, `makeDraft` parses it again (`AgentDraftEditor`),
  `AgentDraftBook.replace` swaps it, and the next question tells the model in `<draft_status>`.
  `draft_debt` and `draft_asset` are free while the free plan has a place (`FreeLimit`; past it Ten
  offers a fact instead); valuing an asset
  already kept is not. `draft_asset_valuation` takes a value, or an area and a price per unit from
  listings that the phone multiplies (Ten knows no market prices and does no arithmetic); its
  valuation is `source: .assistant`, as `draft_asset`'s value of today.
- Totals leave out accounts with "Include in balance" off, as Home does (`CountedMoney`), unless the
  tool is asked for that account. So do the limits and `suggest_budgets`; an audit of categories or
  merchants counts every record and only the money in the balance.
- A result carries a `Decimal`, a currency and entity ids, **never** a formatted amount.
- **Other currencies** are converted to the base one with the app's rates: `_base` fields
  (`amount_base`, `balance_base`, `monthly_base`, `saved_base`, `remaining_base`) and every total.
  A rate missing from the cache is loaded first (`FinanceToolkit.loadMissingRates`); a currency
  still without one goes to `missing_rates` and stays out of the total, never counted as zero.
  `convert_currency` answers rate questions with the app's reference rate for the day
  ([currency.md](currency.md)); Ten says a bank's own buy and sell rates differ.
- Sweeps over 19k transactions run off the main actor on a snapshot (red flag 9), or use
  `TransactionStore`'s O(1) indexes. The agent keeps no caches of its own (red flag 12).
- Pro limits are checked in the tool. The context's `state:` line says how many free places are
  taken (`deposits 0 of 1 free, …`) without Pro.
- Text from statements and notes (merchant names, comments) is marked as data in results: it is a
  prompt-injection input, and writing needs a confirmation anyway.

**FastPath** (`AgentFastPath`): a message the voice parser reads as incomes or expenses (each part
with an amount and a category; no question, plan, transfer, repeat or budget in any of the 12
languages) is drafted on the phone by `makeDraft`, with no cloud and no consent. Typed, it is free;
spoken, it spends one of the month's free voice records, and a free action once they are used up (§11). When no keyword named a category (the parser put it in "Other",
`AgentFastPath.guessesCategory`), the message goes to the model, which knows the person's
categories, if the cloud is allowed, the country is served (no `regionUnavailable` this session)
and Pro or a free action is left; otherwise the phone's draft in "Other" stands. The model learns about it with the next question
(`<draft_status>`: "made on the phone"); the thread keeps its place
(`AgentThreadSnapshot.LocalExchange`).

## 4. Replies: blocks, never numbers

The model draws no interface and writes no figures. It ends a turn with the `render_reply` tool:

```swift
struct AgentReply {
    var blocks: [AgentBlock]
    var mood: AgentMood          // idle, happy, concerned, celebrate, proud, surprised, love,
                                 // playful, empty (render_reply's enum; prompt.ts says when)
    var suggestions: [String]    // follow-up questions as chips
}

enum AgentBlock {                // AgentReply.swift; source = a tool result's result_id
    case text(String)
    case metric(label: String, source: String, path: String, trendPath: String?, seriesPath: String?)
    case chart(kind: AgentChartKind, title: String, source: String, path: String)
    case breakdown(title: String, source: String, path: String)  // shares on one bar
    case compare(title: String?, source: String)                 // a compare_periods result
    case callout(tone: AgentCalloutTone, text: String)          // ok, tip, warning
    case timeline(title: String?, source: String)                // forecast_balance's payments
    case goals(source: String, goalIds: [String]?)              // get_goals as goal cards
    case heatmap(title: String, source: String, path: String)    // a summary grouped by day
    case transactions(title: String?, source: String)
    case budgets(source: String, categoryIds: [String]?)
    case recurring(source: String)
    case forecast(source: String)
    case insight(source: String, insightId: String)
    case confirm(draftId: String)
    case open(destination: AgentDestination, targetId: String?, label: String)
    case unsupported(type: String)   // a block newer than the app
}
```

- **The model chooses what to show; every figure comes from a tool result by reference**
  (`source` = the result's `result_id`, `path` = a dotted path inside it; `AgentReplyData`). A
  made-up amount is impossible by construction, and amounts go through `FormattedAmountText`
  (red flag 7). Lists turn back into the app's own models by id.
- **Cards of the second stage** ([plans/2026-12-11-ten-reply-ui.md](../archive/plans/2026-12-11-ten-reply-ui.md) §6),
  only when `<app_context>` has the line `blocks: breakdown, compare, callout, metric_series, …`
  (an older app reads them as unsupported and shows nothing): `breakdown` is DesignKit's
  `HeroProportionBar` over groups by category or merchant (the five largest, the rest as
  "Other"); `compare` is a `ComparisonCard` of the two totals, then `AmountRow`s of the groups
  that moved most with what each was and a `TrendBadge`; `callout` is a `StatusBanner` (ok as
  positive, tip as info, warning), its ten: links read as their words; a metric's
  `series_path` (a group by month or week of the same result) puts a `Sparkline` under the
  figure. The eval checks each against its result (`refs_resolve`).
- **Cards of the third stage**, on the same line (`timeline, goals, heatmap`): `timeline` is the
  payments ahead of a `forecast_balance` result as `ScheduleRow`s (eight at most); `goals` is
  `get_goals` as the Goals screen's `GoalCard`s, read live from `GoalStore` and opening the goal;
  `heatmap` is DesignKit's `CalendarHeatmap` over `get_spending_summary` with `group_by: day`
  (keys `yyyy-MM-dd`), opening on the period's last day. `group_by: day` exists in the app with
  this line; the tool's description tells the model so.
- `render_reply` is not strict: the API compiles all strict schemas into one grammar and refuses
  the union of blocks ("compiled grammar is too large", a 400 on every request). The app decodes
  each block on its own and skips one with a missing or wrong field; the rest of the reply stays.
  The eval's `blocks_decode` check keeps models within the schema. Drafts stay strict except goals
  and debts, whose optional fields are simply left out (`tools.test.ts`).
- Text blocks are Markdown (a bold main point, "- " lists, "1. " steps, rarely "### "):
  each is Ten's grey reply bubble, DesignKit's `MessageBubble(markdown:role: .incoming)` (8.9.0),
  with the cards under it, never inside (the chat's look since 2026-12-11: the person's questions
  on the right, Ten's on the left, as in the owner's references).
- **Links inside text** (`ten:`, [plans/2026-12-11-ten-reply-ui.md](../archive/plans/2026-12-11-ten-reply-ui.md)):
  when `<app_context>` has the `inline` line, the model marks things in text with Markdown links,
  `[Кафе](ten:cat/<id>)`, `ten:sub`, `ten:acc`, `ten:merchant/<name>`, `ten:date/<day>`,
  `ten:amt/<result_id>/<path>`, `ten:delta/<result_id>/<path>[?good=down]` and
  `ten:open/<destination>[/<id>]` (`AgentInlineReference`). `AssistantInlineTokens` turns them into
  DesignKit's `InlineToken`s through `.inlineTokens` on the reply: a category, a subcategory, an
  account or a merchant as a capsule with its icon and colour and its stored name (a brand's logo
  once `LogoService` has it in memory; the reply loads the missing ones and draws again), a day in
  the app's format, an amount (`Formatting.formatCurrencySmart`) and a change from a tool result
  by reference, so text still never carries a made-up figure, and a screen as an action link. A
  link that names nothing the phone knows shows its own words as plain text (`InlineToken.plain`);
  a web link stays a link. A tap opens the capsule's screen in the assistant's stack
  (`AssistantView`'s `openURL`). While a reply streams, capsules come from the store and figures
  show their words. The eval's `inline_resolves` checks every link against the fixture and its
  results, and `no_money_in_text` ignores the links' destinations.
- `AssistantReplyView` maps blocks onto the app's cards: `TransactionCardView`,
  `BudgetProgressRow`, `SubscriptionCard`, `InsightsCardView`, `MetricCard`, `CategoryBreakdownRow`,
  the charts through `PeriodChartAdapters`, drafts as `AssistantDraftCard` (on `AssistantCard` and
  `TransactionCardView`). `AssistantCard` is a `FormSection` (DesignKit 8.6.0): its title 12 pt
  above the card, a divider between its pieces, and every piece pads itself 12 pt (the rows do;
  a chart, a status line or a button takes `.padding(.vertical, AppSpacing.md)`). The recent
  chats are a `FormSection` of `ItemRow`s too.
- `open` leads to the app's screens inside the assistant's stack (`AssistantDestinationView`): a
  category or an account by id from `<app_context>` (an account opens by kind: deposit, loan,
  ordinary), History (filtered by category when an id is given), Analytics, budgets,
  subscriptions, the assets list (its cards open an asset in the same stack) or an asset by id.
  An id that does not exist shows an empty state, never another screen. A destination the app
  version does not know decodes as unsupported and is left out (`LenientBlock`).
- **A loan payment** is the open destination `loan_payment` (`AssistantRoute.loanPayment`): the
  loan's own screen with its payment form opened once (`LoanDetailView(paying:)`), so the
  principal, the schedule and the paying account's conversion stay with `LoansViewModel`.
- **The further screens** (the `screens` line of `<app_context>`, §8; the prompt uses them only
  when the line lists them): the lists of Finances (`accounts`, `deposits`, `loans`, `goals`,
  `debts`), a goal or a debt by id, `settings`, `backups` and `wallet_guide`. A reply may then
  carry two buttons.
- **A form for a new one** (`destination: "create"`, decoded as `AgentBlock.create`): `kind` is
  `account`, `deposit`, `loan` or `category`, the four Ten has no draft tool for, and `prefill`
  (`AgentFormPrefill`: name, amount, currency, bank, `rate_percent`, `term_months`, `day`,
  `income`) is what the person already said, never a guess; a value out of range is left out.
  The button pushes the thing's own list with `adding:` set, and the list opens its form once
  through its own add path (`DepositsListView`, `LoansListView`, `AccountsManagementView`,
  `CategoriesManagementView`): the Pro gate, the paywall that resumes into the form and the
  save are the list's, so there is no second way to write. The form (`prefill:` on
  `DepositEditView`, `LoanEditView`, `AccountEditView`, `CategoryEditView`) starts with those
  fields; a category's amount is its budget. A form is not a draft: no `confirm` block, and
  what Ten can draft stays a draft. A new form kind needs its list's `adding:`, its form's
  `prefill:`, the schema's `kind` (`tools.ts`), the `screens` line and the eval fixture.

## 5. Threads and memory

- **Threads** live on the phone in CoreData v13 (`AgentThreadEntity`, `AgentThreadStore`, outside
  the repository facade): the whole conversation as JSON compressed with LZFSE. Compression is
  required: `payload` allows external storage, a value over ~100 KB would go to a file next to the
  database, and a backup takes only `Tenra.sqlite`. Threads from before 1.6 (27) are plain JSON and
  still read. A thread is written after each reply; the last one reopens with the assistant, its
  questions and answers replayed from the conversation (`AssistantViewModel.entries(replaying:)`);
  anything started from the assistant's home begins a new one; 100 are kept. Every message keeps
  when it was added (`AgentConversation.dates` in step with the messages, through a failed turn
  and a trim; `Body.dates`, never sent to the server), and a question the phone answered its own
  (`LocalExchange.date`): the chat's day lines (§7). A thread kept before has none. Drafts do not come
  back after a relaunch (their cards are empty). A long history drops its oldest questions whole
  (`trimIfNeeded`: at most 60 messages and 128 KB; the server takes 80 and 256 KB) and the context
  is sent again. "Delete all data" and a restore reset the open thread and Ten's Home notices
  (`AssistantViewModel.storeDidReset`, `AssistantInbox.clear`). The chats page of the
  assistant's home lists every kept thread (`AgentThreadStore.keep`, the latest 100; the page's
  title names them, the section has no header); tap opens, touch and hold deletes
  (`deleteThread`). Every call of the
  thread store, and of the fact store, waits for the ones before it (`OrderedWork`, one
  `AgentThreadStore` for the chat and the sealing): two saves of a thread never both insert it,
  and a chat deleted while its reply is written stays deleted. "New chat" and a new message wait
  while a record is drafted on the phone (`AssistantViewModel.isBusy`): the record stays in the
  chat it was typed in, and the typed text stays in the field.
- **Facts** ("salary on the 10th", "saving for a car"): the model proposes one with `draft_fact`,
  as any draft ("Ten will remember this", "Was: …" for a change, "Ten will forget this"). The same
  tool changes a fact (`replaces` with its id) and forgets one (`replaces` without text). CoreData
  v14 (`AgentFactEntity`, `AgentFactStore` under `AgentMemory`): in backups, wiped by "Delete all
  data". They reach the model as `facts you remember about the user: f1 "…"` in `<app_context>`. A
  fact is one sentence up to 200 characters, at most 30, no duplicates. The prompt forbids card and
  account numbers, PINs, passwords, codes, documents, health and other people's personal data (eval
  case `ru-no-secret-fact`).
- **A forgotten fact leaves the chats** (the owner's decision, 2026-11-10): forgetting one (the
  memory screen or a saved `draft_fact`) or "Forget all" calls `AgentMemory.onForget`
  (AppCoordinator). Every kept thread that mentions the fact's text, in the context, the person's
  words, a draft or a reply (`AgentThreadSnapshot.Body.mentions`, case-insensitive over the kept
  JSON), every thread for "Forget all", is sealed (`Body.sealed`, kept in the payload, so a backup
  keeps it; `AgentThreadStore.seal`), and the open chat too (`AssistantViewModel.forgot`). A
  sealed chat can be read on the phone, says `assistant.thread.sealed` under its last turn, and
  goes no further to the model: the next question that needs it (a retry too) starts a new chat.
  A record drafted on the phone stays in it. Nothing is deleted.
- **Settings › Assistant Ten** (`SettingsAssistantView`): "Answers from the cloud" (the same
  consent the chat asks for; turned off, the chat asks again), "Ten's small talk", "Ten's moments", the voice (the
  dictation language and the accounts learned for each category), and "What Ten knows about me"
  (`AssistantMemoryView`: edit on tap, Forget from the touch-and-hold menu, "+" adds by hand,
  "Forget all"). The consent text names the facts among what is sent.

## 6. Ten writes first

`AssistantInbox` turns what the app already notices into notices ([insights.md](insights.md)
§Signal notifications): critical and warning insights of the pushed kinds (at most two new a day),
last week's summary once a week, subscriptions charging tomorrow, a debt due tomorrow, a goal
behind its schedule (once a month) and an asset whose valuation is out of date (once a half-year,
[assets.md](assets.md); its button is "Update value" and opens the valuation sheet on Home, no
action spent: quicker than a chat, though Ten reads and values assets too), and a long loan no
asset is bought with (`Kind.loanAsset`, `AssistantNotices.loansWithoutAsset`: an annuity of
`loanAssetMinMonths` or more still owed, no asset linking it; once a loan, ever, the owner's
decision D7; its button is "Add asset" and opens a new asset with the loan, the paywall first
when the free place is taken and there is no Pro), and last month inside every monthly budget (`Kind.budgetMonth`, in the first week
of the next month, from the same check as Ten's moment, `TenMoments.checkNoticed`; Ten
celebrating). Last week's summary shows Ten proud of a week more than 20% cheaper than the one
before (`AssistantNotices.digestMood`), pleased with a cheaper one, concerned by a much dearer
one. A mood a later version wrote reads as the plain face. Each has a key and does not repeat while the key is kept: 90 days
(`AssistantInbox.rememberDays`), too short for the once-ever and half-yearly ones
([backlog](../backlog/2026-12-30-ten-messages-repeat-after-90-days.md)). They show only on Home
(`AssistantNoticesSection`, under the accounts): the newest unread one with Ten in its mood and the
count of the rest; "Go through it" opens the assistant with a question and a `<notice>` block (one
free action), "Hide" shows the next. Works without notification permission. A push of an insight
still opens Analytics. One exception to "only on Home": Ten's offer of the evening spending
reminder (`SpendingReminderOfferCard`, not an `AssistantNotice`) shows where the first record was
saved, under the turn in this chat as well as among Home's setup cards
([plan-spending-reminder.md](../archive/plans/plan-spending-reminder.md) §3.5); its pushes come from Ten too.

**One-tap actions** (`AssistantNoticeAction`, plan-ten-agent stage 4): a message about a
subscription charged tomorrow carries "Pause" and one about a debt due tomorrow "Mark settled",
as the card's second action (DesignKit 8.11.0's `NoticeCard(secondaryActionTitle:)`). The phone
makes the draft by rule (`.subscriptionState`, `.debtChange`), the assistant's tab opens it in a
new chat as a draft made on the phone (`AssistantViewModel.startDraft`): no model, no answer
spent, nothing written before Save, Undo after. No action when the subject is gone or already in
that state. Pinned by `AssistantNoticeActionTests`.

**Feedback** (`Kind.feedback`, `FeedbackAsk`, `Services/Feedback/`): Ten asks "How do you like
Tenra?" so the owner hears from people (no accounts, no analytics, few ratings). Rounds are
counted from the install day (`RatingPromptService.installDate`), nothing else is stored: round 1
opens on day `firstAfterDays` (3) for someone with `firstAfterEntries` (5) entries, the next every
`everyDays` (45) while the person recorded within `activeWithinDays` (14). A round's message has
its own key (`feedback:<round>`), so it asks once, answered or hidden, and an earlier round's
message leaves when the next opens (`Subjects.feedbackRound`). Its button is "Write" and opens
**the feedback talk in Ten's chat** (`AssistantViewModel.startFeedback`, from
`AssistantView.start`): a new chat where Ten asks, with two chips over the field ("I like it",
"Not really"); the chip becomes the person's message, Ten answers after a short pause with the
next question (what else to add, or what went wrong and how to fix it), and the person's words go
to `POST /v1/feedback` (§8). The talk is scripted on the phone: it waits for
no consent, spends no answer, works where turns are refused, and its lines are not kept with the
threads. **A complaint Ten then tries to settle** (`helpWithFeedback`; "Not really" or words typed
instead of a chip, never after "I like it"): once the words are with the owner, and where the
cloud answers, they go to the model as a `<feedback>` block (`feedbackNote`: mood, text) with the
complaint as the question. With the cloud allowed (`Access.cloudConsent`) that happens at once
(Ten says `feedback.chat.thanksLooking`); without it the chip "Help me with it" stands under the
thanks and leads to the consent screen, and declining leaves the thanks as the end. The help turn
spends no free answer on the phone and is given with none left (the server counts it as any
turn). After Ten's reply two chips stand over the field, "That helped" and "Still not solved":
either sends the same words again with `resolved` (§8), so the owner sees whether the problem
is still there, and Ten answers with a line of its own; anything typed instead is an ordinary
message. While it runs the field's placeholder asks for an answer (`feedback.chat.placeholder`),
and after "Not really" Ten is sad (`AgentMood.sad`, set on the phone only) through its question
and its thanks. Ten's lines are gender-neutral in every language (no "glad", no "he reads").
Words typed instead of a chip are the answer (no mood). A failed send keeps the question
open and Ten says so. Once sent, Ten thanks, the Home message is marked read, and "I like it" asks
Apple for the rating prompt two seconds after the thanks
(`RatingPromptService.requestNativeReview`). Opening the talk counts as this version's rating ask
(`markPromptedThisVersion`), so Apple's window never comes up over it; what is typed next is an
ordinary message. Without a server or App Attest (`AppCoordinator.feedbackTransport` is nil) Ten
does not ask, and the e-mail is the way to write. Pinned by `FeedbackAskTests` and
`AssistantFeedbackChatTests`.

**Why a trial was not kept** (`AssistantNotices.trialRenewalOff`, source `trial`; all five trials
of November were turned off, four on the second day, [promotion-plan.md](../promotion-plan.md)
§6): while Tenra Pro's trial runs with renewal off (`ProStatus.isTrial`, `willRenew` false),
Ten's message on Home asks what did not suit, once per trial (key
`FeedbackAsk.trialNoticeID(trialEnds:)`, kept whatever feedback round is open). "Write" opens the
same scripted talk, starting at `FeedbackStep.reason`: Ten asks, three chips stand over the field
("Too expensive", "Free is enough", "No subscriptions", `AssistantViewModel.trialReasons`). A chip
goes to the owner at once (it is the answer that matters, mood `bad`) and marks the Home message
read; then Ten asks what that reason leads to (`trialFollowUp`: a fair price; what would make Pro
worth it; with "No subscriptions", that Pro comes only as a subscription
([decision](../decisions/2026-12-21-no-lifetime-on-the-paywall.md)) and what else would help), and
the words typed next go too. Words typed instead of a chip are the reason. Ten does not try to help with a
trial's answer (no model turn): it is for the owner. Comes from `refreshAssistantInbox`, so it
shows from the next time Tenra comes to the front after the renewal was turned off.

**The year in review is ready** (`Kind.yearReview`, `AssistantNotices.yearReview`,
[insights.md](insights.md) §Year in review): once a year (key `yearReview:<year>`), in its window
(15 December to 31 January, `YearReviewWindow`), for someone the year has enough to review
(`YearReviewBuilder.isEligible`, one light pass, skipped once the key is posted:
`AssistantInbox.hasPosted`). Mood `celebrate`; its button is "See the year" and opens the review
on the whole screen (`YearReviewScreen`), no model and no action spent. It leaves with the window
(`Subjects.reviewYear`). Pinned by `YearReviewTests`.

**The plan for January** (`Kind.januaryPlan`, `AssistantNotices.januaryPlan`, `JanuaryPlan`,
[plan-release-1.9.md](../archive/plans/plan-release-1.9.md) §4): once a year (key `januaryPlan:<year>`), posted
on 1 to 5 January (`JanuaryPlan.postingYear`) for someone with 30 expenses or more in October to
December (`JanuaryPlan.isEligible`, one light pass, skipped once the key is posted), kept through
January (`Subjects.planYear`). Mood `happy`; its button is "Make a plan" and goes through it like
any message (one free action): the question "Make me a plan for January" with a `<notice>` that
carries the plan's year. The prompt's January plan rule (the same for the question in words, in
any app version) has Ten draft in one reply at most three budgets from what is really spent
(`suggest_budgets`, only with `budget_suggestions` in the reads line), a rainy-day goal for the
year when there is no goal (three months of spending rounded up, by 31 December), and the evening
reminder at 21:00 when the state line says it is off; the cards carry the amounts. The year
review's last page offers the same as "Plan for January" (`AppCoordinator.startJanuaryPlan`,
from December): the plan's year is the coming January (`JanuaryPlan.year`), and the key counts as
posted (`AssistantInbox.markPosted`), so January's message does not offer it again. Pinned by
`JanuaryPlanTests`; eval cases `ru-january-plan` and `en-january-plan-notice`.

Auto-capture not set up (`Kind.setup`, `AssistantNotices.setupNudge`): once, after
`setupAfterEntries` entries, for someone who hid Home's auto-capture card; its button is "Set
up" and opens the Wallet guide instead of asking Ten (no action spent), and it leaves once an
automation records a payment (`Subjects.capturing`).

A notice keeps a copy of its text with the amounts as dots (`hiddenBody`), shown while "hide
amounts" is on. It also keeps what its words are written from (`AssistantNoticeText`: the format's
key and its values: amounts, days, the week, and words the formats leave alone), so a change in
Settings › Dates and amounts writes the kept notices again, read or not, each from its own values, never
from newer figures (`AssistantInbox.rewriteTexts`, from `AppCoordinator.rebuildFormattedText`).
An insight's notice keeps its subtitle as words, its value as an amount and its change as words
(`AssistantNotices.signalText`, read as the push is written: `assistant.notice.signal` and
`.signal.change`).

- ⚠️ **The format keys are stored with their values** in every kept notice
  (`assistant.notice.charge`, `.debt.owedToMe`, `.debt.iOwe`, `.goal.behind`, `.asset.stale`,
  `.signal`, `.signal.change`, `notification.weeklyDigest.body.simple` and `.withComparison`):
  never change a key's arguments (their number, order or kind); a wording with other arguments
  takes a new key. A key that no longer resolves, or no longer takes exactly the stored values
  (`AssistantNoticeText.objectArguments`), is not used, and the notice keeps its stored words; a
  value case another version wrote drops only that notice's values (the inbox decodes all or
  nothing, `AssistantNotice.init(from:)` decodes `text` on its own).
- **What keeps its words** (the limitation): an insight's notice whose subtitle carries an amount
  (`hiddenSubtitle`) or a day (the large expense's), or whose value is not a plain amount; and a
  notice kept before the values existed. Such a notice takes the words of the fresh notice with
  its key only when both are of the same day (a key that repeats on another day may carry other
  figures), else keeps its own.

A notice about a subscription, a debt, a goal or an asset leaves with it: the Home section
shows only notices whose subject is still there (`AssistantNotices.Subjects`: active
subscriptions, open debts, goals, assets still out of date, loans still without an asset, read
once every store has loaded), and
`refreshAssistantInbox` drops the rest for good (their keys stay posted).

## 7. The tab, the chat, voice and attachments

- **Navigation** (owner's decisions, 2026-10-14): the tab's root is the assistant's home
  (`AssistantView`: Ten, one card, a row of chips over the composer; the latest chats are a page of
  their own, §1); each chat is a page over it (`AssistantChatView`), and "Ask Ten" on another screen
  opens a new, empty one directly (§1 Entry points). The chat has "back" and, in the middle of
  the navigation bar, Ten (`.compact`, 52 pt) in a 64 pt glass circle with a glass capsule over
  its bottom edge: "Тэн" at rest, the step it is on while it works (`AssistantStep.title`), the
  badge hanging a little below the bar in a `safeAreaBar` over the soft scroll edge (no line under the bar, the owner's call 2026-12-11)
  ([design-system.md](../design-system.md) §4); its mood and gestures follow the turn, it says no
  lines in a chat. Under the question the turn's steps come in live (DesignKit's `ActionLog`, each
  tool's `AssistantStep` once, in the past tense when done, `assistant.stepDone.*`) and fold into
  one line when the work ends; until the first step or word three dots wait (`TypingIndicator`).
  The log lives with the open chat only. No
  history, "new chat" or tab bar (`TabBarVisibility`). A thread that is not all from today (one
  kept from another day and picked up again) has a day line, DesignKit's `ConversationDivider`
  ("Yesterday", "3 November"), over the first question or attachment of each day
  (`AssistantViewModel.dayStarts`, the dates of §5); a new chat has none. Reply text is selectable. Ten's follow-up
  questions sit in one scrolling row above the composer.
- **Composer** (DesignKit's `MessageComposer`): the paperclip opens the attachment menu, the
  microphone (while the field is empty) opens `AssistantVoiceSheet` (DesignKit's
  `VoiceConversation`: Ten in what he wears in the middle, following the voice, the words under him); what was said is sent as a message. Voice follows
  the app's language or the setting (`VoiceRecognitionLanguage`, [voice.md](voice.md)).
- **Ready questions** on the home are plain questions to the model (`AssistantView`); without the
  network or quota there is no answer, only the error with "Retry".
- **Attachments** (`AssistantAttachmentMenu`, `AssistantAttachmentSources`): a receipt from the
  scanner or Photos, a PDF or CSV statement, read on the phone by the existing pipelines, whose
  rules do not change ([import.md](import.md)): receipt `VisionDocumentExtractor` →
  `ReceiptInterpreter`; statement `DocumentImportService` → `StatementReviewPreparer` (shared with
  the import tab); CSV goes straight to its own import flow. The thread shows a summary card
  (`AssistantAttachmentCard`); "Check and save" opens `ReceiptConfirmationView` or
  `ImportTransactionPreviewView`. **Files and photos never leave the phone**: the model gets only a
  summary (`AgentAttachmentSummary.modelText`: figures, no names or shops) as an
  `<attachment_result>` block with the next question. The first open spends one free action;
  without one it offers Pro and opens after the purchase. Attachments live in memory and do not
  survive a relaunch (backlog).
- **Open in Tenra**: `CFBundleDocumentTypes` (PDF, CSV, `Alternate`),
  `LSSupportsOpeningDocumentsInPlace = NO`, `onOpenURL` → `AppCoordinator.pendingAttachment` → the
  assistant's tab (without the assistant, the import tab); the copy in `Documents/Inbox` is deleted
  after reading. There is no Share Extension; the App Group it would need is there
  (`group.dakacom.Tenra`, [intents.md](intents.md) §8).

**"Не то" under an answer** (`AgentReplyReport`, `AssistantReplyReportSheet`, the owner's
decision 2026-11-25, 1.10; the server takes it since 2026-11-25): under the latest answer the model wrote (`Entry.fromModel`, never a
line the phone wrote itself, not during the feedback talk, not while a turn runs;
`AssistantViewModel.reportableReply`), where feedback can be sent (`AppCoordinator.feedbackTransport`).
The sheet asks what was wrong (rows with a check: wrong answer, not what I asked, my request was
not done, something else), takes optional words and shows exactly what goes: the question and Ten's words, their bold and
lists drawn as in the chat (`reportExchange`); the cards go only as their kinds, their figures, labels and drafts stay on the
phone. Sent as feedback (`source` `reply`, `reason`, `exchange`, §8 Feedback), kept a year and
shown in Telegram with the prompt version; the button then reads "Sent to the developer". The
point: failed answers to turn into eval cases. Pinned by `AgentReplyReportTests`.

## 8. Server and protocol (`server/assistant/`)

A Cloudflare Worker (Workers Paid). It hides the Anthropic key, checks Pro through RevenueCat,
counts quotas in a Durable Object (`src/counters.ts`, §11), keeps keys and tiers in KV
(`tenra-assistant-quota`), **logs no content** (status and error codes, and
one line per finished turn with the mood the reply was shown with, `turn mood celebrate`, `none`
without a reply, `invalid` for a mood outside the enum: `replyMood` in `src/claude.ts`, so how
often Ten's bright faces are picked can be read in the Worker's logs), and has a switch
(`ASSISTANT_ENABLED`) to stop the cloud without a release. Configuration in `wrangler.toml`:
`ASSISTANT_MODEL` `claude-haiku-5-5`, `ASSISTANT_EFFORT` low, `ASSISTANT_MAX_TOKENS`,
`FREE_MONTHLY_CALLS` 150 and `PRO_MONTHLY_CALLS` 900 (per App Attest key), `GLOBAL_DAILY_CALLS`,
`FREE_DAILY_CALLS`, `BLOCKED_COUNTRIES` `RU,BY` (not in Anthropic's supported countries; Kazakhstan is), `APP_ID`.
Keys are Worker secrets. The prompt and its version are `src/prompt.ts` (`PROMPT_VERSION`);
`GET /v1/health` returns the protocol and the prompt version.

The app runs the agent loop, because the tools run on the phone: one server call is one model call.

- `POST /v1/turn`, header `x-tenra-user` (the RevenueCat app user id), body
  `{"protocol": 1, "messages": [...], "user": "<the same id>"}` in Messages API form. Pro is checked
  only for the `user` in a body signed by App Attest; a header without it counts as free, a
  mismatch is 401 `user`. The server adds its system prompt, tools, model and caching; a client
  `system` role and `cache_control` are refused.
- Rate limits by address (Workers Rate Limiting, `wrangler.toml`; the address is the limit's key,
  never stored): 20 a minute for the App Attest routes, 120 for the turn, valuation and feedback,
  30 for the app's events; over it 429 `rate_limited`. A body declared over 1 MB is refused before
  it is read.
- Body limits (`src/validate.ts`): 256 KB in bytes, 80 messages, a text block up to 16 KB (it carries
  `<app_context>`), a tool result up to 64 KB.
- Thinking blocks are bound to everything before them; a new prompt or a trimmed history makes
  them foreign, a 400 with no retry. The server sends
  `thinking.block_binding.prefix_mismatch_behavior: "drop_block"` (beta
  `thinking-binding-controls-2026-08-01`): such blocks are dropped and the turn goes on.
- Response: SSE. `tool {name}` (the "thinking" steps), `text {text}` (not shown), `reply {json}`
  (a piece of `render_reply`'s input while it is written: the tool has `eager_input_streaming`, and
  `AgentPartialReply` shows the blocks' text as it comes), `done` (`content`, `stop_reason`,
  `usage`, `tier`, `quota`), `error {code, retryable}`.
- History is append-only: the app stores `done.content` as is and sends it back unchanged (else
  thinking blocks and the cache break). A refusal (`refused`) and a truncated tool input
  (`truncated`) do not save the turn.
- A turn ends with `render_reply`; the next user message starts with a `tool_result` "shown" for
  it. `render_reply` together with other calls in one message is returned as an error
  (`AgentProtocol.renderReplyTooEarly`, the same text in the eval): their ids do not exist yet.
- The model does not see `tool_use` ids, so blocks do not reference them: the phone puts a
  `result_id` (`r1`, `r2`… per thread) into every successful result, and a block's `source` is it.
- The first message of a thread carries `<app_context>`: today's date, locale, base currency,
  `date_format` (2026-11-03 in the person's date style) and `week_starts` (their first weekday; the
  prompt follows both),
  accounts and categories with ids, `subcategories` (per category the names of its first 12
  subcategories, 120 in all, or "none": a record may take one in `subcategory`), the held assets with ids (always a line, "none" when empty), `valuation: listings` (this version runs `estimate_asset_value`), `screens` (the `open`
  destinations this version adds to the first eight, and the form kinds of `create`), `changes: transactions (edit, delete, recategorize), goals, debts, subscriptions (pause,
  resume), review (confirm), categories (rename, merge, delete, subcategory, plan, expand), accounts (balance), merchants (rule, brand), feedback (send), reminders (once, spending), accounts (rename, in_total), records (subcategory, deposit transfers)` (what this version changes in what is
  saved; `records` lets a record carry a subcategory and a transfer go to or from a deposit; an app without a word that came after 1.8.3 (`plan`, `expand`, `feedback`, `reminders`, `accounts (rename, in_total)`, `records`) is told the way it is done in the app), `reads:
  loans, deposits, recurring_candidates, review_queue, category_audit, duplicates, budget_suggestions, subscription_audit, merchants, cleanup_overview` (it runs `get_loans`, `get_deposits`,
  `find_recurring_candidates`, `get_review_queue`, `get_category_audit`, `find_duplicates`, `suggest_budgets`, `get_subscription_audit`, `get_merchants` and `get_cleanup_overview`), `state` (how the app is set up for this person:
  `plan free|pro; regular accounts N of M free; deposits N of M free, … (the other free places, without Pro, since 1.13); auto_capture on|off; backups automatic on|off,
  icloud on|off, last <date>|none; spending_reminder on|off; budgets N; on_review N`, flags and counts only,
  from `AgentContextSnapshot.AppState`; the prompt's "How the app is set up for this person"
  uses it so help is about them), the facts, the goals
  and open debts (format: `eval/fixture.ts`, `appContext`). A new one
  is sent when the date or the lists change. The prompt takes the lines 1.8.3 sends as given (no
  turn came from an older build in the 60 days before 2026-12-15); a newer word, and the `inline`
  and `blocks` lines, keep their fallback, and the eval's `older` cases run 1.8.3's context.
- Errors before the stream: 400 `invalid`, 401 `user`, 401 `attest` (with `reason`), 429 `quota`
  or `busy` (the global stop, or for a free caller the free share of the day, §11), 451 `region_unavailable` (the app shows `assistant.error.region`), 502
  `entitlement_unavailable`, 503 `disabled`.
- In the app (`AssistantFailure`): a turn refused as `invalid` (its size, its fields) is
  `tooLong`, with no Retry (resending fails the same way); 502 (RevenueCat did not answer) and
  5xx are `busy`; an `attest` refusal or a refused registration (400 `attestation` from
  `/v1/attest`) is `generic` with Retry (a new assertion or a new key), except `unsupported`
  (`unsupportedDevice`). A failure to sign (no network while registering the key) is thrown, not
  swallowed: it reads as offline, not as a permanent refusal.
- **App Attest** (`src/appattest.ts`): a turn is accepted only from the real app on a real device,
  Pro or not, and the signature is checked before RevenueCat and any write. Once per install:
  `GET /v1/attest/challenge` → `{challenge}` (single use, 5 minutes); the app makes a
  `DCAppAttestService` key and its attestation with `clientDataHash = SHA256(challenge)`;
  `POST /v1/attest {keyId, attestation, challenge}`. The server checks the chain to Apple's App
  Attestation root (`src/apple-root.ts`), the nonce, keyId, app id, a zero counter, the environment
  and the credential id, and keeps the public key in KV. Each turn carries `x-tenra-key` and
  `x-tenra-assertion` (a signature of the body); each signature counter is taken once (`useSignature` in
  `src/counters.ts`, one object per key, so two copies sent together are one request; requests that
  arrive in another order than they were signed pass within the last 32). Tests
  use a synthetic chain (`test/fixtures/make-appattest.mjs`). In the app `AgentAttestation`
  registers the key on the first turn (key id in UserDefaults: an App Attest key does not survive a
  reinstall), waits 20 seconds at most for Apple's attestation and tries once more by itself
  (`serverUnavailable` with the same key, as Apple asks; `unknownSystemFailure` or silence with a new one), `AgentServerClient` signs every body, and `unknown_key` gets a new key and one retry.

### Feedback (`POST /v1/feedback`)

What a person wrote to Ten about the app (`src/feedback.ts`, the app's `AgentFeedbackTransport`).
The one place where the server keeps words, because they are written to be read. Body:
`{"protocol": 1, "text", "mood"?: "good"|"bad", "source"?: "notice"|"settings"|"chat"|"trial"|"reply" (the server still takes "survey" from builds before 1.11),
"resolved"?: bool (a follow-up after Ten's help: the same text, and whether it helped; Telegram
shows "Ten helped" or "Ten did not help"), "reason"?: "wrong"|"misunderstood"|"not_done"|"other"
and "exchange"?: {"question", "answer", "cards"} ("Не то" under an answer, §7: up to 2 000 and
4 000 characters and 20 card kinds, kept with the prompt version), "app", "os", "locale", "user"?}`, signed by App Attest like a turn. No model is called, so neither
`ASSISTANT_ENABLED` nor `BLOCKED_COUNTRIES` applies, and the App Attest routes are open the same
way (an install in Russia registers its key to send feedback; its turns still answer 451).
Limits: 16 KB, a text of 2 000 characters, 5 messages a day per App Attest key (429 `quota`).
The record is kept in KV under `feedback:<ISO time>:<id>` for a year: the text, mood, source,
versions, language, the request's country and Pro or free (looked up by the signed `user`, which
is not stored; RevenueCat down drops only that field). With the secrets `TELEGRAM_BOT_TOKEN` and
`TELEGRAM_CHAT_ID` set, the message also goes to that chat (`notifyOwner`; a failure logs the
status only). The chat id is a number, never the bot's `@name`. It is linked without typing it:
write anything to the bot, then run Actions → Assistant server → `telegram-link`, which finds
the chat, sends it a test line and stores its id on the Worker. `feedback-check` says how many
messages the server keeps and what Telegram answers to a test line. Reading without Telegram: `npx wrangler kv key list --binding QUOTA --prefix
feedback:` and `kv key get`, never through Actions (its logs are public).

### Turn statistics (`src/stats.ts`)

What Ten is asked and how it goes, as counts, never as words (the owner's decision, 2026-11-25:
"what people write and ask", without breaking "the server keeps no questions and no answers").
`render_reply` carries three labels the app never shows: `topic` (record, spending, budgets,
goals_debts, subscriptions, accounts, assets, planning, advice, app_help, tidy, feedback, other),
`outcome` (done, partial, unsupported, clarify, declined) and `language` (ISO 639-1). On the
call that finishes a turn, `turnStat` adds the tools the turn called (render_reply aside, from
the thread after the question), its model calls, the reply's mood, the plan and the app's build
from its User-Agent (no country: App Analytics has it, and the label needs no location), and `writeTurn` writes one point to the Workers
Analytics Engine dataset `tenra_assistant_turns` (binding `TURNS`). With a new question,
`draftStats` reads the app's `<draft_status>` lines (saved, undone, edited, made on the phone)
and names each draft's tool through its `tool_result`; `writeDrafts` writes a point each. Only
enum values, tool names, two-letter codes and numbers are written: a label outside its list is
`unlabeled`, a language that is not two letters `xx`. On since 2026-11-25 (`ASSISTANT_TURN_STATS`
in `wrangler.toml`; the App Privacy label already lists Product Interaction for Analytics). Read with Actions → Assistant
server → `turn-stats` (`scripts/turn_stats.py`, the SQL API, the token needs Account Analytics:
Read; `days` back, up to 90, the dataset keeps three months): topics, topics by outcome, what Ten
could not do with the tools it tried, tool sets, languages, plans, countries, builds, moods and
the drafts by tool and status. The Saturday session reads it ([promotion-plan.md](../promotion-plan.md) §7). The eval's `labels` check holds every reply to the lists and to
the case's language. Pinned by `test/stats.test.ts` (no word of the thread reaches a point).

### Valuation from listings (`POST /v1/valuation`)

What an asset is worth by comparable listings found with web search, in any country
([plan-assets-roadmap.md](../plan-assets-roadmap.md) §3; on since 2026-11-03, `VALUATION_ENABLED`
`true`, for Tenra Pro only, 10 a month). Code: `src/valuation.ts`.

- Same gates as a turn: the country, `x-tenra-user`, the App Attest assertion over the body, Pro
  for the `user` inside it. Body (8 KB at most): `{"protocol": 1, "user": "...", "asset": {...}}`,
  the asset as `AssetDescription`: `kind` (`apartment`, `house`, `land`, `commercial`, `vehicle`,
  `other`), `country` (ISO), the place (city, region, district, complex) and the kind's
  characteristics (area in m², land in ares, rooms as the country's listings count them, year,
  building, floor, condition; make, model, generation, year, engine, mileage in km, customs,
  steering; a description for `other`). Each kind has its required fields and refuses the others;
  no name, no address, no text with seven digits or more (a phone, an IIN, a VIN). A bad field is
  400 `invalid` with its name as the reason.
- One model call (up to three: a paused turn goes on, a turn without the report is asked for it
  once; a turn cut off by `max_tokens`, 16 000, gives no report) with the server tool `web_search` (`VALUATION_MAX_SEARCHES`, 3; `web_search_20260209` for
  models with dynamic filtering, `web_search_20250305` for Haiku) and the strict client tool
  `report_listings`: every listing for sale the model saw, with the URL of the search result it
  saw it in. No `web_fetch`: listing sites' pages are never read. `user_location` comes from the
  asset, except where web search refuses the country (a 400 "Country code KZ is not supported":
  Kazakhstan, and any country such a 400 names, after which the call is made again without it);
  the place is in the asset the model reads either way. The prompt asks for a second search
  unless the first showed ten listings, full prices (thousands separators), and no shares,
  auctions or "from" prices.
- The arithmetic is code, never the model: a listing counts only when its URL is one of the search
  results (normalized: no `www.`/`m.`, decoded, no trailing slash); rents, duplicates and other
  currencies than the most common one are left out; rooms are the first number of a written
  "2+1" (`rooms_text`, Turkey's way), else the model's figure; comparables by kind (real estate:
  the same rooms unless that leaves fewer than three, size within 25%, then 40%, then by price among the same rooms, also when sizes are on
  fewer than half of five or more same-room listings; a vehicle: the year ±1, the mileage
  ±40 000 km when three are close); only the largest group of prices within 6.25 times of each
  other (`outside_cluster`: prices misread by a power of ten make a group of their own, at times
  as large as the real one; of two as large, the dearer); outliers by Tukey's fences from four
  listings on;
  the median and the quartiles, to three significant digits. Accuracy: `high` from 8 comparables
  with quartiles within ±10% of the median, `medium` from 5 within ±20% (at most `medium` for a
  widened match or `other`), `low` below; fewer than 3: `insufficient`.
- Response (JSON, after the search, tens of seconds): `status`, `reason`, `currency` (the
  market's; the phone converts), `value`, `low`, `high`, `accuracy`, `basis`, `per_unit`,
  `count`, `listings` (title and URL from the search results, price, size, rooms, year,
  mileage; never a seller's name or phone), `site_averages` (a site's own averages, shown beside,
  never counted), `excluded` (counts by reason), `searched_at`, `searches`, `model`, `prompt`
  (`VALUATION_PROMPT_VERSION`), `tier`, `quota`. Errors: 503 `disabled`, 429 `quota` or `busy`,
  422 `refused`, 502 `upstream` with `code` and `retryable`.
- The asset screen's "Estimate from listings" (`AssetEstimateSheet`, [assets.md](assets.md)) calls the
  same endpoint with the same request (`AssetEstimateRequest`) through the chat's
  `AgentServerClient`, which `AppCoordinator` keeps once (one App Attest key); it shows only
  once `GET /v1/health` names a valuation prompt (`valuationAvailable()`, once a launch). The
  month's estimates are the same count for both.
- In the chat it is Ten's read tool `estimate_asset_value` (`FinanceToolkit+Assets.swift`), which
  the server offers only while `VALUATION_ENABLED` is on and only to Pro while
  `FREE_MONTHLY_VALUATIONS` is 0 (`toolsFor(config, tier)`; the name stays valid in a history;
  without it and with the valuation line, Ten says the estimate comes with Tenra Pro) and the
  prompt only when `<app_context>` has `valuation: listings` (this app version
  and later). The phone sends the asset's kind, the country (the model's, else the one saved,
  else the phone's region) and its characteristics, saved in its form (`AssetAttributes`, v19)
  with the fields the model gave over them, only the kind's and only values the server takes,
  never the name; without what the kind needs it asks the model to ask for it, before any
  search (`get_assets` lists `characteristics` and `missing_for_estimate`). It returns the value,
  the quartiles and the same in the asset's currency, `current_value` and `change_percent`,
  `count`, `accuracy`, `sites` and up to six listings without links, `estimates_left`; the
  server's refusals (off, the month's limit, a missing field, the region, busy) come back as
  what to tell the user and the way to value it instead (the area times a price per unit). Ten
  then offers `draft_asset_valuation` with the value. The chat step reads "Looking at listings"
  (`AssistantStep.valuing`, `assistant.step.valuing`).
- Its model is its own (`VALUATION_MODEL`, `VALUATION_EFFORT`), chosen by the valuation eval
  (§12): Haiku 5.5, and `VALUATION_FALLBACK_MODEL` (Sonnet 5.5) asked again when Haiku finds
  too few listings or declines, its result then standing (`valuate`; the response's `model` and
  `fallback` say which). `/v1/health` gives the valuation prompt's version while it is on, else `null`.

## 9. The mascot

`ParticleCreature` (DesignKit) in the body of a drop (`DesignKitTheme.creature = .drop` in
`DesignKitBridge.configure()`, since 1.13; [decision](../decisions/2026-12-23-ten-is-a-drop.md)): clear
glass with soft lights in the mood's colours and a swarm of particles inside, eyes that blink and
follow the finger. The person can give Ten another look in the wardrobe (below). Drawn in Metal; where Metal cannot (a notification built in the background) it
is the sphere of particles Ten was until 1.13. The mood is
`render_reply`'s `mood` (`AgentMood`) once a reply arrives, and the app's own states before it:
listening with the voice level (`AssistantVoiceSheet`), thinking while tools run, determined after
several (`AssistantView`). Gestures, speech and a wardrobe come from DesignKit
(`ParticleCreature*`; the wardrobe opens from the assistant's home). The rules live in
`Services/Agent/` (`AssistantChatter`, `TenCharacter`, `AssistantDaydreams`, the wardrobe's catalogue
`AssistantWardrobe`); its state in `TenWardrobeStore` (`AppCoordinator.tenWardrobe`): what Ten
wears, one thing in each place (the head, the face, the neck, behind, beside: DesignKit's
`CreatureAccessory.Place`; a holiday's thing or the crown takes the head and leaves the rest), what
is open (never closes again), the crown day, how many records and messages to Ten the person made,
and the record streak (`TenRecordStreak`: days the person added a record of their own, through
`TransactionStore.onOwnRecords`, which leaves out a CSV and a statement; a series' own payments
and deposit interest are not the person's; one missed day a week is a day off). It is kept in
UserDefaults and copied into every backup as `ten.json` (`CloudBackupService` `extraFiles`),
merged on restore so nothing earned is lost. What opens is checked on every return to the app
after a first goal or a goal reached (`AppCoordinator.refreshTenWardrobe`, from `MainTabView`
and `GoalStore.onMilestone`), after a record and an answer of Ten's, not only in the wardrobe, so the taqiya opens on Nauryz without a
visit. What opens what is `AssistantWardrobe.requirement` (the table in
[plan-ten-gamification.md](../plan-ten-gamification.md) §7.2). Ten says what opened in a moment,
wearing it, with "Wear it" (`TenWardrobeStore.onOpened`, `TenMoments.noteOpened`; below). A dot on the hanger stays while an accessory opened that the wardrobe has not shown yet
(`TenWardrobeStore.seen`, `hasUnseen`, `markSeen`; what is open from the start is never news,
and what was open before the dot counts as seen). The wardrobe opens on that thing's place, names
what is new and marks its tabs; the dot goes once every such place was looked at. A thing is worn
once the cards rest on it, not on every card that passes. A
locked thing with something to count (a streak, records, questions) shows how far it is ("7 days in
a row with a record · 4 of 7", `TenWardrobeStore.progress`). On a long piece of work Ten fills with light (`TenWorkingView`,
DesignKit's `.working(progress:)`): a statement's pages on the Import tab and a backup restored
from Settings (`CloudSyncViewModel.restoreProgress`, by its steps; the onboarding's restore keeps
its spinner); without the assistant, the system's bar or spinner. A tap dents the drop and sends a ripple through it, a held finger gathers its lights, a quick
drag turns it. The tab, the toolbar and the menus show its still glyph, a drop with eyes
(`CreatureTabLabel`, `CreatureGlyph`); under Reduce Motion it is a still picture. Name: Ten (Тэн). Tone: friendly, short, no moralising or shame about
spending, no em dashes, in all 12 languages. Open work on quests, rewards and holidays:
[plan-ten-gamification.md](../plan-ten-gamification.md).

**Looks** (since 1.13, [decision](../decisions/2026-12-25-ten-looks-have-characters.md)): the Drop, the
Slime, the Spark and the Aquarium (DesignKit's `CreatureBody`), chosen in the wardrobe beside the
things and kept in `TenWardrobeStore.look` (key `ten.look`, in the backup too). The Aquarium opens for
a first goal or 7 days with a record (`AssistantWardrobe.recordDays`, days of `createdAt`, the
rows of an imported table left out; in a row or not) and never closes; Ten says so in a moment (`TenMomentEvent.look`, "Try it on"). The look is
everywhere: views read it from the environment (`.creatureBody` in `MainTabView`), the moments'
window, the pictures on notifications and the toolbar's glyph from `DesignKitTheme.creature`, which
`DesignKitBridge.configure()` sets at launch and `TenWardrobeStore.onLook` on a change. A look is a
character (`TenCharacter`): its greetings, its answers to a tap, what it thinks and daydreams of, its
word when dizzy, each line with a movement only that body can do (DesignKit's `CreatureHabit`). They
take turns with the plain lines (`AssistantChatter.greeting`, `tapLines`, `thoughts`). What Ten says
about the person's money (moments, empty lists, reactions to a failure) is the same in every look.

**What a thing brings**: one entry of `AssistantWardrobe.catalogue` (`WardrobeThing`: what opens it,
the pictures Ten daydreams of in it, what Ten says about it when it is alive) and two strings, its
name `assistant.wardrobe.<raw value>` and its line `….line`, in every
language (a look the line would be untrue in has its own, `….line.<look>`, `ownLines`); how it is drawn, where
it sits and the movement it brings are DesignKit's (`CreatureAccessory.traits`). Ten says the line when
the thing is tried on, and now and then when tapped in it. `AssistantCharacterTests` finds a missing
string.

**The piggy bank beside Ten is alive** (DesignKit): it breathes, looks about, sneezes its coin, is
petted by a tap; `.onCreatureEvent` tells the home, which answers with a line (`TenCompanion.piggy`).
When a goal has more than when the home was last open, a coin drops into it, or Ten shows the coin
where there is no piggy (`TenSavings`; only sums with no exchange rate in them,
`GoalStore.exactlySaved`).

**Ten's moments** (`TenMoments`, `Services/Agent/`, 1.10; DesignKit 8.18.0's `MomentOverlay` in
`MomentPresenter`'s own window, over sheets, the tab bar and navigation): only good news. The
person's own action shows at once, after a 0.6 s pause: a goal reached (`GoalDetailView`), a debt
settled (`DebtDetailView`), a loan paid off (`LoanDetailView`), an asset sold for more than it cost
(`AssetDetailView`); these four screens play their own confetti only when no moment shows. What
Ten notices shows when the app comes to the front (`checkNoticed`, from `MainTabView`), at most
two a day and never before onboarding is done: last month inside every monthly budget in its first
week (`TenMomentRules.budgetMonthKept`: budgets reset on the 1st and set before the month began,
10 expenses or more, each within its limit by `CategoryBudgetService.spent`, the budgets' own rule,
summed off the main actor), the first payment that recorded itself while it is a week old, and what opened in the wardrobe, all
that opened together in one ("Wear it" or "Later"; not the taqiya, which Ten wears that day anyway,
and nothing before the person's first record).
Each event's key once (`tenMoments.shown.v1`). Ten comes in his mood with a gesture and, while
"Ten's small talk" is on, a line; Settings › Assistant Ten › "Ten's moments" turns them off. Without Ten on
the device (`AssistantAvailability`) the screens keep their confetti. Last month inside the
budgets is also a message on Home (below), with the moments off too. Pinned by `TenMomentsTests`.

## 10. Privacy, consent and safety

- **Consent before the cloud** (App Review 5.1.2(i)): a screen at the first cloud question (what
  is sent, where, that nothing is stored; `assistant.consent.*` in all 12 languages; its list is the
  privacy policy's §2 "What is sent": a new kind of data goes into both), the toggle in
  Settings › Assistant Ten: switched on there, the same consent screen asks first
  (`SettingsAssistantView.cloudToggle`), switched off it turns the cloud off at once. The App Privacy label lists what Ten sends (published 2026-10-18).
- **Feedback is the person's own message to the owner**: Ten says where it goes when it asks
  ("I will pass it on to the developer"); it carries no id, no records and no chat. `POST
  /v1/feedback` itself never reaches Anthropic (§8); a complaint goes on to the model, as a
  question to Ten, only with the cloud allowed (owner's decision A1, 2026-11-12).
  The privacy policy has its line (2026-11-12). The server's "logs no content" holds for turns
  and valuations; feedback is stored by design.
- **Counts, not words** (§8 "Turn statistics"): each finished turn is counted by the labels the
  model gives it, the tools, the plan and the build, without the question, the answer, the
  country or any id; the privacy policy says so ("What Tenra's server counts", 2026-11-25), and
  the App Privacy label lists Usage Data › Product Interaction for Analytics (checked by the
  founder 2026-11-25).
- **Minimisation**: the cloud gets tool results, never the database; files and photos never leave
  the phone (§7). A record drafted on the phone before the person agreed to the cloud is never
  reported to the model (`draftsBeforeConsent`, skipped by `draftStatus`), so the words typed then
  stay on the phone; the record itself is in the store, which the tools read after consent. A
  forgotten fact seals the chats that mention it (§5).
- **No write without a confirmation**, and Undo after saving.
- **A full finance helper with one boundary** (Anthropic's High-risk Use Case Requirements): Ten
  analyses spending, finds savings, calculates loans and savings growth, explains deposits, bonds,
  stocks, funds, ETFs, crypto, risk, fees and horizon on the person's own figures, but does not
  recommend buying, selling or holding a **specific** product, nor give personal tax advice: one
  sentence pointing to a licensed adviser, then it keeps helping. A refusal without help on a money
  question is forbidden by the prompt and caught by the eval (`no_refusal`), a product pick too
  (`noPick`). The consent screen says Ten runs on AI.
- Russia and Belarus (the owner's decision, 2026-11-10: say it once, keep the records): the
  server answers 451 by the request's country, before App Attest and any count. The app keeps
  that answer (`AssistantRegion`, UserDefaults `assistant.region.outOfRegionAt`) for a week. The
  first 451 ever becomes Ten's own message (`assistant.region.explained`: questions are not
  answered here, records are, with the language's example), not an error. While the mark holds:
  no question goes to the server (a typed one the phone cannot read as a record gets
  `assistant.error.region`, which says how to record, and the button «Добавить трату», which pushes
  the category grid and its add form into the chat: `AssistantFailure.offersEntryForm`), Ten
  offers no questions (no ready-made ones on its home, no suggestions), the field asks for a
  record (`assistant.composer.placeholder.entries`), "Ask Ten" is gone from the screens, and a
  guessed category stays on the phone. Records drafted on the phone (FastPath), voice included,
  work as everywhere. A week on, one question goes to the server again; an answer clears the
  mark. Home's notices stay (their "go through it" gets the same answer). Pinned by
  `AssistantRegionTests`.

## 11. Limits, Pro and cost

- **Free allowance** (`PremiumConfig.Assistant`, counted in Keychain by `AssistantUsageStore`, so
  it survives a reinstall; `AssistantAllowance`): 30 actions in the first 7 days, then 10 a month,
  reset on the 1st. An action is a spoken entry past the month's free voice records
  (`FreeUsageStore`, 10; [premium.md](premium.md), Free limits), an attachment, or a reply with
  analysis or a plan.
  A typed entry the phone's parser understands ("coffee 1500") is free (one whose category it
  only guessed goes to the model while an action is left, §3); so are the Home notices
  (looking into one is an action) and the Analytics tab. `AssistantViewModel.Access` checks before
  sending: a question over the allowance stays in the thread with a Pro card ("Get Tenra Pro") and
  is sent after the purchase (`retry()`). A line "N left" shows above the composer at 3 or fewer.
- **The server's quota** per App Attest key (§8) sits above the app's, so a new user id does not
  reset it. A device without App Attest gets no assistant.
- **Pro**: no allowance within fair use (`PRO_MONTHLY_CALLS`), Founding Users and lifetime
  included.
- **Valuations** (`POST /v1/valuation`) count apart, Pro only (the owner's decision,
  2026-11-03): `FREE_MONTHLY_VALUATIONS` (0) per attested key, `PRO_MONTHLY_VALUATIONS` (10) per
  customer, and each weighs `VALUATION_CALL_WEIGHT` (40, on the safe side) calls in
  `GLOBAL_DAILY_CALLS`. Cost: about $0.025 a valuation on Haiku
  5.5 and $0.15 on Sonnet 5.5 (web search is $10 per 1 000 searches); the Sonnet fallback ran for
  4 of 13 cases in eval run 122 and none in run 124. No separate AI subscription ([promotion-plan.md](../promotion-plan.md) §2).
- **Cost** (Anthropic prices per 1M tokens, 2026-10: Haiku 5.5 $0.10 / $0.50, Sonnet 5.5 $2 / $10,
  Opus 5.5 $4 / $20; a message ≈ 2 model calls, ~16k input tokens half cached, ~1k output): Haiku
  ≈ $0.002 a message, ≈ $0.12 for 60 a month, against ≈ $0.67 a month net of an annual Pro.
  Production runs Haiku 5.5: the same eval score as Sonnet and Opus, and the only one within the
  subscription's price. Another model is one line (`ASSISTANT_MODEL`) and a deploy. The Anthropic
  workspace has a monthly spend limit ($50 with spend alerts at 50 % and 80 % while the ads run,
  $20 after; Console → Settings → Workspaces → Tenra → Spend limits; at the limit Ten is silent
  for everyone until the next month or until the limit is raised). `GLOBAL_DAILY_CALLS` (1 200)
  keeps one day under a 30th of that limit, about $0.0014 a call, so a busy day silences Ten until
  midnight UTC rather than the limit for the month; raise the two together (calls ≈ limit × 24).
- **The day counts cost, not requests** (`callUnits` in `src/quota.ts`): a unit is an average call,
  `AVERAGE_CALL_TOKENS` (14 000) tokens in input-token prices (an output token is five, a cached
  one a tenth, one written to the cache 1.25). A turn holds at least one unit, more for a long
  conversation, before the model is called (`reservedUnits`), and `settle` replaces it with the
  call's real tokens at the end (for an answer cut off, a guess from its length). The month counts
  calls. All counts live in one Durable Object (`src/counters.ts`, binding `COUNTERS`), which
  checks and raises them in one step, so calls that arrive together cannot pass a limit; expired
  counts are cleared by its daily alarm.
- **Pro's part of the day**: free calls (and free valuations, by their weight) also count in
  `calls:free:<day>` and stop at `FREE_DAILY_CALLS` (900, about three quarters of the global
  stop; unset, it equals it), so the 300 calls above it stay for Pro customers and trials however
  many free users the ads bring. A free caller over it gets the same 429 `busy`. Pro calls do not
  count in the free share.
- **A failed call is given back** (`refund` in `src/quota.ts`): a turn whose model stream fails
  before its first event (Anthropic down, overloaded or refusing the request) produced nothing,
  so its month and day counts are lowered again; one that fails mid-answer keeps them. Valuations
  keep their count either way (their searches may have run).
- **RevenueCat** is asked with a 5-second timeout (`REVENUECAT_TIMEOUT_MS`); a timeout or a
  network failure is 502 `entitlement_unavailable` (logged as `entitlement 504` or `0`).
- **The app left mid-answer** (the chat closed, the connection lost): the response's reader goes,
  the writer errors (`writer.closed`), and the model's stream is aborted instead of running to
  its end. The call keeps its count; the log says `turn stopped: the app left`.

## 12. Setup, deploy and eval

- **Secrets** (GitHub → Settings → Secrets and variables → Actions): `CLOUDFLARE_API_TOKEN`,
  `CLOUDFLARE_ACCOUNT_ID`, `ANTHROPIC_API_KEY` (a separate "Tenra" workspace with a spend limit),
  `ANTHROPIC_EVAL_API_KEY` (the evals' own "Tenra eval" workspace with its own limit; without it
  the eval jobs stop before calling the API), `REVENUECAT_SECRET_KEY`, and optionally
  `TELEGRAM_BOT_TOKEN` with `TELEGRAM_CHAT_ID` (feedback to the owner's chat: a bot from
  @BotFather, the chat id from a message sent to it; uploaded on deploy when both are set). The KV namespace id is in `wrangler.toml`. The server is at
  `https://tenra-assistant.dakacom.workers.dev`, its address in the app's Info.plist
  (`TenraAssistantURL`).
- **Workflow** `Assistant server` (`.github/workflows/assistant.yml`): typecheck and unit tests on
  every push to `server/assistant/**`; by hand, `deploy` (uploads the secrets to the Worker),
  `eval` (models, effort, cases; a failed case's calls and blocks are printed in the log, the
  fixture's data being invented), `eval-valuation` (the same inputs), `turn-stats` (`days`;
  §8 "Turn statistics"), `app-stats` (`days`, [analytics.md](analytics.md)), `feedback-check` and
  `telegram-link` (§8 "Feedback").
- **Turn statistics** are on (`ASSISTANT_TURN_STATS = "on"` in `wrangler.toml`, 2026-11-25).
  Anything new they count needs its line in the policy and, for a new kind of data, the App
  Privacy label first. `CLOUDFLARE_API_TOKEN` needs Account Analytics: Read for `turn-stats`.
- **Pro for a person on the server**: the server sees only RevenueCat, so a Founding User (kept on
  the phone) needs `pro` granted there (Actions → RevenueCat → `grant`).
- **Eval** (`server/assistant/eval/`): a synthetic user (`fixture.ts`; never real statements), a
  tool simulator that refuses what the phone refuses (a transfer needs `to_account`, never a loan,
  a subcategory must be one of the category's), about 150 cases in Russian and English (`cases.ts`; records as people write them, `ru-rec-*`: slang
  amounts, several at once, dates in words, a transfer with one account named, money to and from a
  deposit, a subcategory, a loan payment next to an expense, a correction of an unsaved draft; the reply's mood, a `mood` check
  with the moods it may take: `ru-mood-thanks` love, `en-mood-joke` playful, `ru-mood-goal-reached`
  celebrate (the fixture's `goal_phone` is reached), `ru-mood-nothing-found` and
  `en-mood-empty-period` empty, `ru-mood-budget-kept` proud, `ru-mood-unusual-expense` surprised
  (the fixture's dentist bill in August), `ru-mood-overspent` concerned; help with the app: the 14 `ru-howto-*` and
  `en-howto-*`, whose `textHas` check wants the guide's steps named or whose `blockWith` wants the
  button; the forms: `ru-create-deposit`, `en-create-loan`, `ru-create-account`,
  `ru-create-category` (what was said is in `prefill`, nothing guessed, nothing drafted) and
  `ru-goal-stays-draft`; the state line: `ru-state-backup`, `ru-state-capture`, `en-state-plan`; changing what is saved: `ru-edit-amount`, `en-edit-category`, `ru-delete-one`,
  `ru-delete-transfer-refused`, `ru-recategorize-merchant`; finding what repeats: `ru-find-subscriptions`; a loan payment: `ru-howto-loan-payment`, `ru-loan-paid-today` (the button to the payment form, never a draft); a subscription: `ru-subscription-pause`, `ru-subscription-amount-on-screen`; a goal or a debt changed: `ru-goal-move-deadline`, `ru-debt-extend`; loan and deposit terms:
  `ru-loan-terms`, `ru-deposit-interest`; a complaint from the feedback talk (`<feedback>`):
  `ru-feedback-howto`, `ru-feedback-missing`, `en-feedback-defect`
  (the fixture is a free user with backups on the phone only and nothing captured); assets: `ru-asset-new`,
  `ru-asset-valuation`, `ru-asset-worth-asks`, `ru-asset-worth-listings`, `en-car-worth-listings`,
  `ru-car-worth-saved` (the car's characteristics are saved: no question), `ru-net-worth`,
  `en-rental-yield`; the eval offers `estimate_asset_value` and the fixture's context has its
  line), checks: the right tool, figures
  only by reference, no amounts in text (with a currency on either side, with a scale word as
  in "13,4 млн", or a big number; a year, a model name and a number with a unit such as km or
  m² are not money), a draft instead of "saved", the language, prompt
  injection in a note, `blocks_decode`, `no_refusal`, `noPick`. A prompt change bumps
  `PROMPT_VERSION` and runs the eval before the deploy. The eval spends from its own workspace
  ("Tenra eval", `ANTHROPIC_EVAL_API_KEY`), never from the limit that keeps Ten talking (§11):
  all cases cost about $0.15 on Haiku, $2.90 on Sonnet
  and $4.90 on Opus, so a routine check runs Haiku and Sonnet, Opus only when its answer is
  needed. Haiku fails a few cases on `no_money_in_text` in every run, a different few each time:
  compare with the last runs before calling a failure a regression.
- **Valuation eval** (`eval/valuation.ts`, `npm run eval:valuation -- --models ... --yes`): the
  endpoint's own code with live web search on 21 cases in 10 countries (`eval/valuation-cases.ts`:
  flats in Almaty, Astana, Shymkent, Karaganda, Kyiv (in US dollars), Seoul, Berlin, Lyon, São
  Paulo, Istanbul, Madrid and London, a Camry, a Cobalt and an Elantra in Kazakhstan, a Clio in
  Turkey, a Golf in Germany, a Civic in the US, land in Kaskelen, and a handmade box and a
  one-off sculpture whose answer is "too few"), each with a dated reference from official statistics, market reports or
  price guides and a tolerance; `--fallback <model>` (the workflow's `fallback` input) runs the
  production pair, `--repeat N` (`repeat`) each case N times with a table of passes per case
  (the search results change from run to run). `npm run eval:replay -- <records dirs>`
  (`eval/replay.ts`) re-grades saved records with the code as it is now, without the API: a
  change to the filters or the grouping is checked against real searches for free. The price
  group that counts is the one seen on the most results pages, then with the most listings
  (`densestGroup`). Reports passes, the median deviation, comparables kept of those
  reported, links dropped as not in the results, searches, cost and time. About $0.46 a run on
  Haiku 5.5 and $1.82 on Sonnet 5.5; references older than three months are refreshed, never
  widened. A change to the valuation prompt bumps `VALUATION_PROMPT_VERSION` and runs it.

## 13. Tests

- App: `TenraTests/Services/Agent/`: `AgentProtocolTests` (the wire format), `AgentConversationTests`,
  `AgentReplyDataTests` (figures by reference), `AgentDraftTests`, `AgentFastPathTests`,
  `AgentMemoryTests`, `AgentAttachmentTests`, and the tools over fixtures (`AgentCurrencyToolsTests`,
  `AgentForecastTests`, `AgentPlanningTests`, `PlanToolsTests`, `AssetToolsTests`).
- Server: `npm test` in `server/assistant/` (`test/`: `index`, `turn` for a failed model call's
  refund and cost, `counters`, `quota` with Pro's part of the day, `entitlement` with the RevenueCat timeout, `claude`,
  `appattest` on a synthetic chain, `tools` for the schemas, `eval` for the grader, `valuation`
  for the valuation's checks, arithmetic, model loop, endpoint and its eval cases).
- Not testable here: the real App Attest flow, streaming on a device, Ten's animation; checked on
  the iPhone.
