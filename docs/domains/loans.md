# Loans Domain

Payment tracking, manual payments, linking, and amortization.

## Persistence

`LoanInfo` (`Models/Transaction.swift`) is stored as JSON in `AccountEntity.loanInfoData`, like `DepositInfo` ([deposits.md](deposits.md)): a new field goes into the JSON with a decode default, no schema change.

## LoanPaymentService

`nonisolated enum` providing:
- annuity formula
- amortization schedule
- payment breakdown
- early repayment
- linking-recalc helpers

## Auto-Calculate `monthlyPayment`

`LoanInfo.init` auto-calculates `monthlyPayment` when `nil` is passed.

⚠️ **Pass `nil` to force recalculation** after principal/rate/term changes.

## No Auto-Reconciliation

Loan payments are **never** generated automatically. The user records every payment manually via `makeManualPayment` (or links an existing expense via `LoanLinkPaymentsView`).

Rationale: real-world loan payments rarely match the calculated annuity exactly (users round up, pay early, vary amounts), so generated payments would diverge from the real bank withdrawals. Deposits do auto-post interest ([deposits.md](deposits.md)); loans are user-driven.

## Amortization schedule replay

`generateAmortizationSchedule` replays the loan from `originalPrincipal`, applying early repayments in
date order with the monthly payment in force in each month: `applyEarlyRepayment` records it as
`EarlyRepayment.paymentBefore`, and an entry without it gets it recomputed the way `applyEarlyRepayment`
computes it. `LoansViewModel.markPaymentsPaid` copies `remainingBalance` and interest from these rows, so
the replay must match what was really paid. `nextPaymentDate` clamps the payment day inside each month
separately (day 31 → Feb 28 → Mar 31) and returns today when the payment is due today.
Pinned by `LoanScheduleReplayTests`.

## Paid-off Lifecycle

A loan is **closed** when `LoanInfo.isPaidOff` — i.e. `remainingPrincipal <= LoanInfo.paidOffThreshold` (0.01). There is **no persisted closed flag**: the status is derived so it can never drift from the balance when a payment is edited, unlinked, or the amount is corrected. Threshold rather than `<= 0` because annuity rounding and FX leave sub-cent residue on the final payment, which would pin a loan "active" at a displayed debt of 0.00 forever.

One loan still being paid is free (`FreeLimit.loans` over `activeLoans`): a paid off one gives its place back ([premium.md](premium.md), Free limits).

Convenience accessors on `Account`: `isPaidOffLoan`, `isActiveLoan` (both `false` for non-loan accounts).

⚠️ **Every loan aggregate must read `LoansViewModel.activeLoans`, not `loans`.** A closed loan contributes 0 debt but keeps a non-zero `monthlyPayment` forever — summing `loans` inflates "Monthly" and the active count. Current call sites: `LoansListView.loansSummary`, `LoansListView.currentMonthStatuses`, `LoansListView.activeLoans` (Pay All), `LoansCardView`. `LoansCardView` deliberately keys its empty state on `loans.isEmpty` (any loans at all) so a user whose loans are all paid off still sees the card.

Closed loans surface in `LoansListView` under a collapsed "Closed" section (DesignKit's `ExpandableSection`, 8.25.0: its title in h4 with the count, opening without clipping the cards' glass, which the system `DisclosureGroup` did), below the active cards and outside the type filter's card list (`filteredClosedLoans` applies the same type filter separately).

`LoanDetailView` when closed: `primaryAction`/`secondaryAction` are `nil` (paying a zero balance would drive `remainingPrincipal` negative and silently reopen the loan), "Change Rate" is hidden, the hero subtitle becomes "Closed <date>" (from `lastPaymentDate`), and a one-shot success banner fires on the `false → true` edge of `isPaidOffLoan`. The amortization schedule and payment history stay fully readable.

## Its asset

Above its cards, `LoanDetailView` shows the asset bought with the loan (an asset whose
`linkedLoanAccountId` is the loan; a row that opens it), or, while the loan is owed, "Add asset",
which opens the asset form with the loan picked ([assets.md](assets.md) §Screens). Ten writes once
about a long annuity without an asset (`AssistantNotices.loansWithoutAsset`,
[assistant.md](assistant.md) §6).

## This Month's Payment Status

`LoanMonthStatusService` (pure, `Services/Loans/`) gives each active loan `LoanMonthStatus`: `.paid(nextDueDate:)` or `.unpaid(dueDate:isOverdue:)`, shown by `LoanMonthStatusBadge` under the type badge in `LoanCard` and in the `LoanDetailView` hero. Pinned by `LoanMonthStatusTests`.

- **Paid** = this month's payments add up to the month's amount due (the sum of the operations, not one operation). The sum covers every `.loanPayment` **and** `.loanEarlyRepayment` with `targetAccountId == loan.id` dated from the 1st through today (future-dated rows are not realized), each in the loan's currency via `LoanPaymentService.recordedPayment`: a payment in another currency converts through the conversion it was saved with (`TransactionConversion.storedRate`: the row's equivalent, or the paying account's leg when that account is in the loan's currency), else at `RateSnapshot`, else unconverted (red flag 6: never `convertedAmount ?? amount` as is). Paid when `amountDue - sum <= LoanInfo.paidOffThreshold`.
- **Amount due** = `amountDue(info, remainingPrincipal:)`: the monthly payment capped at what was owed when the month began plus its interest. "Owed when the month began" is `remainingPrincipal` with this month's payments undone (`LoanPaymentService.remainingBefore`), so paying the last 12 000 in two halves still asks for 12 000 instead of re-capping at what is left after the first half.
- **Partial payments** leave the month `.unpaid(…, leftToPay:)`, `leftToPay` = amount due minus this month's payments, in the loan's currency. The badge still says "Not paid".
- **"Mark as paid"** in the schedule (payments made outside the app, no transaction) makes the month paid through `LoanInfo.markedPaidThrough` (the date of the last row marked paid, written only by `LoansViewModel.markPaymentsPaid`, nil after a reset to nothing paid) on or after the 1st. Marked through a later row, the months up to it are paid too. `lastPaymentDate` plays **no** part: payments write it as well. ⚠️ A row marked paid while `markedPaidThrough` did not exist has it nil and shows "Not paid" until it is marked again (Mark as unpaid, then Mark as paid).
- **No status (nil)**: paid off, not started (payment `i` falls `startDate + i` months, so payment #1 is the month after the start month), or past the last scheduled month (`termMonths`). These loans are not counted.
- **Due date**: `paymentDay` clamped to the month's length. `nextDueDate` (this month's while unpaid, even when overdue; next month's once paid) replaces `nextPaymentDate` in the card footer and hero subtitle.
- **Summary**: "Unpaid this month" in `LoansListView` = `unpaidTotal`, the `leftToPay` of every `.unpaid` loan (what is still due after this month's partial payments, never below zero), converted to the base currency through `RateSnapshot` (missing rate: unconverted amount, the canonical cold-cache fallback). Hidden when no active loan has a status.
- **Freshness**: computed in `body`, not cached. The views read `transactions` (re-render on any add/edit/delete; `mutationVersion` is `@ObservationIgnored`), `currencyRatesVersion` (statuses and summary: payments in another currency) and `baseCurrency`, and keep `today` in `@State` refreshed by `UIApplication.significantTimeChangeNotification` (midnight, or on return to the foreground after it), so a new month never shows last month's statuses.

## Deleting a Payment — rollback

A loan's state lives in `LoanInfo` (remaining principal, interest paid, payments made, last payment date, early repayments), written when a payment is recorded. Deleting the payment takes its effect off the loan: `TransactionStore.apply(.deleted)` calls `rollBackLoanPayment` (`TransactionStore+LoanPayments.swift`), and the loan's balance is its `remainingPrincipal`, so it follows. Every delete path goes through it: a single delete (the row's context menu, history, the loan screen), an account deleted with its transactions (`deleteTransactions(forAccountId:)`; deleting the paying card rolls its loans back), series delete / stop / pause.

⚠️ `.bulkDeleted` never carries a payment to a loan that still exists: `deleteTransactionsInBulk` (`TransactionStore+BulkMutations.swift`) sends those one by one through `.deleted`, in order, and bulk-deletes the rest. Payments to a loan deleted in the same call join the bulk (no rollback for a loan that goes).

`LoanPaymentService.reversingPayment` (pure, pinned by `LoanPaymentRollbackTests`):

| Deleted | Undone |
|---|---|
| `.loanPayment` | principal part back on the debt, interest part off `totalInterestPaid`, `paymentsMade - 1`; `lastPaymentDate` (only when it was this payment's date) = the latest remaining regular payment or `markedPaidThrough`, else nil |
| `.loanEarlyRepayment` | amount back on the debt, its `EarlyRepayment` entry removed (same date and amount), the term (`EarlyRepayment.termBefore`) or the monthly payment (`paymentBefore`) restored, `endDate` recomputed |

- **Split of a regular payment**: the inverse of `createManualPayment`: owed before = (owed after + amount) / (1 + monthly rate), interest = its rate, rounded like the forward split. The payments dated after the deleted one are undone first (`remainingBefore`) to find what was owed when it was made. Exact for the latest payment; the later payments keep the split they were recorded with (no replay), so deleting an old annuity payment differs slightly from a "never happened" replay.
- **Never above `originalPrincipal`** (a "Mark as unpaid" reset to nothing paid already gave everything back), floors at 0 for the counters.
- An early repayment without `termBefore` / `paymentBefore`, or with a later one of the same kind on top of it, is re-planned from the restored principal (`monthsToRepay` / `calculateMonthlyPayment`); the next entry of the same kind inherits the removed one's `paymentBefore` / `termBefore`, so the schedule replay stays right.
- "Mark as paid" is untouched (`markedPaidThrough`): the marked month stays paid.
- The loan's balance follows (`BalanceCoordinator.updateForAccount` + `setInitialBalance`, as `updateLoan` does). The accounts are saved by one debounced (300 ms) `persistAccountsToRepository()` per burst (`loanRollbackPersistTask`): `CoreDataSaveCoordinator` drops a `saveAccounts` while another is in progress, so a save per deleted row could swallow the save of an account delete that follows.
- ⚠️ Editing a payment's amount or date still doesn't touch `LoanInfo` (only the month status follows, it reads the transactions); deleting an edited payment reverses its current amount.

## Deleting a Loan — two intents

⚠️ **`deleteTransactions(forAccountId:)` matches BOTH `accountId` and `targetAccountId`**, so it also deletes the bank-side payments that funded the loan. Loan payments are real expenses on real accounts, so `LoanDetailView` asks (an `.alert`) with two paths:

| Action | Behavior |
|---|---|
| **Delete, keep payments** | `LoansViewModel.deleteLoanPreservingPayments` — each `.loanPayment` / `.loanEarlyRepayment` becomes an `.expense` on its original source bank (`targetAccountId` cleared), then the account is deleted. |
| **Delete everything** | `deleteTransactions(forAccountId:)` **first**, then `deleteLoan` (deleting the account first leaves the balance pass with dangling references). |

Conversion rules in `deleteLoanPreservingPayments`:
- Category is preserved **only if it still exists in the expense catalog** — `TransactionStore.validate` rejects an `.expense` whose category isn't in `categories`. Otherwise it falls back to `""` (uncategorized is explicitly allowed).
- A payment with no resolvable bank account is left pointing at the loan and swept by the trailing `deleteTransactions(forAccountId:)`: it had no bank leg, so it can't become an expense and nothing is lost.

## Transaction Orientation Contract

⚠️ **`accountId = SOURCE bank, targetAccountId = LOAN`** for `.loanPayment` and `.loanEarlyRepayment`.

This mirrors `.expense` semantics: the user-facing "from" is the bank where money leaves; the loan is the destination (debt being repaid). All UI lookups assume this orientation:
- Hero / row card "from" account = `accountId`
- Loan brand icon = `targetAccountId`'s account
- `LoansViewModel.linkTransactions` rewrites converted expenses with `accountId = original bank, targetAccountId = loan`
- `BalanceCalculationEngine` decrements both `accountId` (bank) and `targetAccountId` (loan principal)

**Migration:** `AppCoordinator.flipLoanPaymentOrientationIfNeeded()` rewrites rows stored the other way round once at startup, gated by the `tenra.migration.loanOrientationFlip.v1` flag; rows whose `accountId` doesn't point at a loan are skipped.

## Loan Account is Technical — never in user pickers

Loan accounts are containers for debt obligations and **must not** appear in user-facing account selectors for `.income`/`.expense`/`.internalTransfer` flows.

✅ Pickers MUST source from `accountsViewModel.regularAccounts` (excludes loans + deposits) when:
- Adding a new income/expense (`TransactionAddModal`, `TransactionAddCoordinator.rankedAccounts`)
- Voice input quick-save and confirmation (`VoiceInputView`, `VoiceInputConfirmationView`)
- Loan payment "from" picker (`LoanPaymentView.availableAccounts`)

A transfer or a top-up (`AccountActionViewModel.transferableAccounts`) offers deposits too, never a loan ([accounts.md](accounts.md)).

✅ When editing an existing transaction, use `accountsViewModel.accountsForTransactionEdit(tx:)` — this includes the linked loan/deposit when the tx is a system type and otherwise returns regulars only.

Loan accounts are reachable through:
- `LoanDetailView` (their own detail screen)
- `AccountFilterView` (history filter, where loans are explicitly grouped)
- `LinkPaymentsView` (when linking expenses to a loan)

## Category & Hero on Loan Transactions

`Transaction.category` stores a **technical key** (`"Loan Payment"`). UI resolves it through `CategoryDisplay.displayName(for:type:)` so users see localized strings ("Платёж по кредиту" / "Loan payment").

The `TransactionEditView` allows users to override the category with any `.expense`-type custom category (controlled by `TransactionType.categoryPickerSourceType` — loan and most deposit ops surface the expense catalog). Hero icon resolution:

1. If user picked a custom expense category → use that category's icon + color
2. Otherwise → use the linked loan account's brand icon (e.g., `halykbank.kz` logo)
3. Final fallback → `creditcard.fill` SF Symbol

`CategoryStyleCache.systemTypeStyle(category:type:)` provides a baked-in style for system types when the user is on the technical default; the regular custom-category path takes over once a real category is chosen.

**Colour:** loan payments and early repayments have their own type colour, `TransactionDisplayHelper.loanPaymentColor` (`AppColors.Status.warning`, orange: a debt obligation, not an error, and no other type uses it). It tints the row's `creditcard.fill` fallback and the plate behind the loan's own icon (`systemTypeStyle`), and the "Loan payment" slice and icon in Insights (`InsightsService.syntheticCategoryStyle`). The amount stays `.primary`, like every outflow (`TransactionDisplayHelper.amountColor`).

## Every Financial Mutation Creates a Transaction

| Method | Transaction Type |
|--------|------------------|
| `makeManualPayment` | `.loanPayment` |
| `makeEarlyRepayment` | `.loanEarlyRepayment` |

Both return `Transaction?` for the caller to persist, nil for a future date: a payment lowers `remainingPrincipal` at once, so it can't be dated ahead of the money leaving the bank.

## Manual Payment Form (`LoanPaymentView`)

- **Default amount** = the most recent linked payment for this loan (real users round up; the prior actual is a better suggestion than the calculated annuity). Falls back to `loanInfo.monthlyPayment`.
- **Optional note** maps to `Transaction.description`.
- **Source picker** lists only `regularAccounts`.
- **Pay All** (`LoanPayAllView`) supports per-loan amount overrides via inline `TextField`s; defaults follow the same "last actual" logic via `LoansListView.lastPaidAmounts(for:)`.

## Link-Payments UI

Existing transactions are linked to a loan, a subscription, a deposit or a merchant through one shared view, `LinkPaymentsView` (`Views/Components/LinkPayments/LinkPaymentsView.swift`): filters, sheets, search, caches, background scan, haptics. Wrappers: `LoanLinkPaymentsView` (`Options.loan`), `SubscriptionLinkPaymentsView` (`Options.subscription`), `DepositLinkInterestView` (`Options.deposit`), the merchant screen's "Link payments" (`Options.merchant`). A transaction's subcategories for the subcategory filter and the search are the linked ones (`TransactionStore.subcategoryIdsByTransactionId`) plus the legacy `Transaction.subcategory`: the legacy field alone is empty for anything tagged in a form or by the import.

⚠️ **Don't duplicate the state machine**: wrap `LinkPaymentsView` with a `findCandidates` and a `performLink` `@Sendable` closure.

Matchers behind `findCandidates`, all `nonisolated enum`s with `findCandidates(…, mode: AmountMatchMode)`:

| Matcher | File | Default mode |
|---|---|---|
| `SubscriptionTransactionMatcher` | `Services/Recurring/SubscriptionTransactionMatcher.swift` (also defines `AmountMatchMode`: `.all` / `.tolerance` ±30 % / `.exact`) | `.tolerance` |
| `LoanTransactionMatcher` | `Services/Loans/LoanTransactionMatcher.swift` | `.tolerance` |
| `DepositInterestMatcher` | `Services/Deposits/DepositInterestMatcher.swift` | `.all` |

A new matcher follows the same signature.
