# Document Import

Bank statements (PDF) and paper receipts (camera) both land in the same
three-stage pipeline. Read this before touching anything in
`Tenra/Services/Import/`.

## Pipeline

| Stage | Types | Notes |
|---|---|---|
| Acquisition | `DocumentPicker`, `DocumentScannerView` | PDF file or VisionKit camera scan. |
| Extraction | `PDFTextLayerExtractor`, `VisionDocumentExtractor` | Both produce `DocumentSnapshot`. Text-layer PDFs skip OCR entirely. |
| Interpretation | `ColumnRoleResolver`, `IntelligentColumnRoleResolver`, `StatementInterpreter`, `ReceiptInterpreter` | Consume only `DocumentSnapshot`. |

`DocumentImportService` is the single orchestrator. `PDFService` only rasterises pages.

**A PDF is a statement or a receipt** (`DocumentImportService.importDocument` → `DocumentContent`).
Every bank's PDF is different, and a bank app's receipt of one payment or transfer has no table of
operations. When the statement path finds none (`noTextFound`, `layoutNotRecognized`) and the
text reads as one payment (`ReceiptInterpreter.looksLikeOnePayment`: one page, at most three dated
lines, a labelled total or recipient), it goes to `ReceiptInterpreter`; any other PDF keeps the
statement's error, never becomes a one-payment draft. A table whose rows were all skipped stays a
statement, so its diagnostics show. The recipient is the name after a label at the start of a line
("Получатель", "Получатель платежа", "Кому", "Алушы", "Recipient", "Payee"): after a colon, in the
next column (the text layer joins columns with a space, so "Получатель Иван И."; the name starts
with a capital) or on the next line when the label stands alone. "Продавец" and "Магазин" also
start a shop's own lines, so only "label:" or the label alone count for them. A recipient wins over
the model's merchant too and sets `ReceiptDraft.isRecipient`. A fee line ("комиссия",
"commission", "fee") is never the amount, unless it is a total that includes the fee ("Итого с
учётом комиссии"; "Сумма" alone is any amount on a bank receipt). Pinned by
`DocumentImportServiceTests` and `ReceiptInterpreterTests`.

**"Open in Tenra"** (`CFBundleDocumentTypes`, `AppCoordinator.pendingAttachment`): where the
assistant runs, it attaches the file; elsewhere `MainTabView` opens the action tab's Import page and
`OCRTab` hands the PDF to `PDFImportCoordinator(incomingFile:)` (one file is free, then Tenra Pro, as the tab is: [premium.md](premium.md), Free limits).
Either way the copy in Documents/Inbox is deleted once read (`DocumentImportService.discardCopy`).
A CSV opened without the assistant is not taken yet.

**Statement reminder** (`StatementImportReminder`, `Services/Notifications/`): payments outside
Apple Pay reach Tenra only with a statement, so after a statement import (the review screen saved
at least one row) Tenra reminds the person to import the next one every 7 days by default
(Settings → Export and import: off, every week, every 2 weeks, every month; owner's decision of
2026-10-20). The reminders count from the day of the last import, at 10:00; the next 3 are
scheduled ahead and rescheduled whenever Tenra comes to the front, after an import and when the
interval changes. None before the first statement import; sent only with notification permission
(never asked for here). Pinned by `StatementImportReminderTests`.
`StatementReviewPreparer` turns its outcome into what the review screen needs (suggested
categories, subcategory and transfer history, the statement's account, the rows that start
unchecked), for both entry points: the import tab (`PDFImportCoordinator`) and the assistant's
attachments (`AssistantAttachmentSources`: scanner or photos for a receipt, a PDF statement, a
CSV into its own flow, and files opened in Tenra from another app through
`CFBundleDocumentTypes`; the copy read there is deleted once read). The assistant shows a summary
card and opens the same review screens; the model sees only the summary
([assistant.md](assistant.md) §7).

## Rules

1. **`DocumentSnapshot` is the seam.** Nothing in interpretation may import
   Vision, PDFKit, or UIKit. This is what makes the parsers unit-testable.
2. **Apple Intelligence is never required.** Every path must produce a result
   when `IntelligenceAvailability.status` is not `.available`. Roughly half the
   install base has no Apple Intelligence.
3. **Apple Intelligence infers layout, not values, for statements.** It receives
   the header plus sample rows and returns column indices. All amounts are
   then parsed deterministically. Do not switch to per-row LLM extraction: a
   200-row statement exceeds the context window, and a model re-typing amounts
   can corrupt them.
4. **Receipts are the opposite case.** The payload is small and layouts vary
   wildly, so `ReceiptInterpreter` asks the model for the values directly, with
   `heuristicDraft` as the guaranteed floor. It logs `IntelligenceAvailability.supportsVision`
   on every intelligent run (Console.app, subsystem `Tenra`, category `ReceiptInterpreter`).
5. **Never drop a row silently.** Anything the interpreter cannot use goes into
   `ParsedStatement.skipped` with a localized reason and is shown in
   `ImportDiagnosticsView`.
6. **No hardcoded bank, currency, or date format.** `ColumnRoleResolver`,
   `DateTokenParser`, and `MoneyTokenParser` carry every format assumption, and
   each is pinned by tests. Supporting a new bank means adding a test case
   there, not a branch elsewhere.
7. **`useLanguageCorrection` stays off** (`VisionDocumentExtractor`). Statement and receipt
   content is mostly numbers, merchant names, and reference codes; language correction
   silently rewrites them.

## Header-anchored tables (`StatementTableAssembler`)

Real statements rarely start a page with the table header (it can sit under an account
summary), and their cells wrap or are vertically centered across several lines. Splitting
lines by gaps alone loses merchant names, turns summary lines into fake rows and scatters
wrapped cells across columns.

When `ColumnRoleResolver.transactionHeaderDateIndex` finds a header line (date keyword + amount
keyword, no digits) anywhere in the document, `PDFTextLayerExtractor` hands its lines to the
pure `StatementTableAssembler` instead:

- **Records**: a date line is a line whose first word under the date header is a bare date.
  Wrapped lines between two date lines split at the widest vertical gap (record padding); when
  no gap stands out (a steady line pitch) they continue the record above. Lines above the first
  and below the last date line join only as a chain of close steps (1.25× the widest wrap step
  seen), and a line with a word straddling a column river stops the chain (footnotes, page
  headers). A centered record broken by the page end is carried to the next page's first record.
- **Columns**: the boundary between two header cells is the middle of the least-covered x run
  between their centers, measured on date lines and the lines between them. Header text position
  itself is not trusted (a bank may center a header far from its column's text).
- **Numbers**: date and amount columns take words from the date line only (or a line level with
  it), so a stray wrapped line never changes an amount. `isNumericCell` allows at most 3 letters;
  plain `looksLikeMoney` would call reference-number details numeric and drop their wraps.
- Lines above the first header never become rows, and a header-less continuation page reuses the
  last layout. No header anywhere: the gap-split tables are used.

`StatementTableAssemblerTests` holds anonymized geometry of two real layouts (Kaspi Gold,
Freedom Card); the statements themselves are personal and never in the repo.

## Operation column (Покупка / Перевод / Пополнение / Снятие)

When a statement has a separate transaction-type column (Kaspi: "Операция" next to "Детали"),
`ColumnRoleResolver` assigns it `ColumnRoles.operation` and `StatementInterpreter` keeps the raw text
in `ParsedTransaction.operation`. `StatementOperationKind.classify` maps it (multilingual keywords) to
purchase / transfer / top-up / cash withdrawal / other. Money-movement rows carry the statement's own
label in the description ("Перевод · <name>"); purchases stay bare merchant names. Cash withdrawals
start unchecked on the review screen: the cash is spent later and logged separately, so importing the
withdrawal as an expense would count it twice. Own-account moves (`.ownAccountTransfer`: Kaspi
"Перевод на свой счет" / "Поступление со своего счета", or a transfer/top-up whose details name a
deposit, like Freedom's "Перевод вклада по Договору") start unchecked for the same reason, with their
own hint. `classify(operation:details:)` reads the details only for transfers, top-ups and "other",
never for purchases (a merchant name is not a marker). Ordinary transfers and top-ups stay checked (a
transfer to a person is real spending). Pinned by `StatementOperationTests`.

Descriptions: a details cell that is a whole payment order ("Плательщик: ... Назначение: ФИО: ...
Мобильный: ...") shrinks to the counterparty's name, and IBAN account numbers are stripped as
noise.

## Statement account, transfers and learning (review screen)

- **Statement account.** `StatementBankDetector` finds the bank by the web domain its pages print
  ("www.kaspi.kz", "bankffin.kz" → registry `ffin.kz`; bank NAMES are not searched, since a
  statement is full of purchases at shops named after other banks) and matches it to an account
  by logo, then by name. The review screen shows it as "Счёт выписки"; every row in that currency
  goes there. Duplicate and transfer detection run in the view (`.task(id:)` on the statement
  account), because they depend on it.
- **Other side of a transfer.** `ImportTransferMatcher`: a row whose operation can be a transfer
  (not a purchase or cash withdrawal) and a saved plain expense/income on another regular account
  with the opposite direction, same amount and currency, within 2 days (`dayWindow`), are one
  transfer. Saving converts the saved transaction into the transfer (same id and date) and does not
  add the row. A saved transfer that already covers the row makes it start unchecked. Saved rows
  that are themselves a move from a deposit ("Перевод вклада по Договору") are never a
  counterpart: a chain deposit → card → other bank → a person repeats one amount on one day and
  would pair the wrong rows.
- **Learned transfers.** `ImportTransferHistory` reads the user's saved transfers: an outgoing row on
  account A with a description that was saved as a transfer A → B is suggested as that transfer again.
  Plain spending/income with the same description votes against it, so it never overrides a merchant.
  Like category history there is no rule store: changing a row back teaches it too.
- **Subcategories.** The review row has a subcategory picker (linked subcategories of the category,
  or all when none is linked). `CategorySuggestionService.historySubcategory` suggests one per
  (type, merchant, category) from existing links. Saving links it to the row and to the category.
- **Saving.** `ImportCommitPlanner` (pure) turns row decisions into add / add-as-transfer / convert
  operations; `ImportCommitter` runs them, batch-writes subcategory links and calls
  `ImportBalanceCompensation.apply(saved:convertedLegs:)`, which covers a transfer's target
  account too and, for a conversion, only the statement account's new leg. The review then
  closes, and VoiceOver hears "Import complete, N operations" (DesignKit's
  `AccessibilityAnnouncer`, `ImportTransactionPreviewView.importedAnnouncement`).
- **Guards against wrong matches.** A saved row with a real category is a transfer counterpart only
  when its description reads like a money movement (a salary under "Зарплата" never becomes half of
  a transfer). Loan payments recorded through the loans screen (`accountId` = the paying account)
  cover the statement's plain expense row (`ImportDuplicateDetector.Reason.loanPayment`, ±3 days,
  exact amount). Every hint names the saved entry it matched ("Похоже, уже добавлено: «<description>»,
  <date>"; the category when the entry has no description), so a coincidence can be told
  from a real duplicate on the spot.
- **Balance check.** `StatementBalanceParser` reads the closing balance the statement prints: a
  labelled line ("Доступно на <date>: + <amount> ₸", latest date wins, since some banks print the
  opening one too) or an account-table row ("KZ… KZT <amount> ₸", dated by the period end; the row's
  ISO code beats the symbol, "¥" is also CNY). Only amounts with cents count. The review header shows
  it next to the statement account's balance at that date after import: the current balance rolled
  back past later transactions, plus the checked rows up to that date
  (`ImportReconciliation.importEffect`, pre-creation rows excluded like the compensation does).
  "Сходится" or "В Tenra меньше/больше на X" update live as rows are checked, so misses that row
  matching cannot catch (amount off by a few tenge, two days late, entered on another account, rows
  on the account's creation day entered after the balance) show before saving.

Pinned by `ImportLearningTests`, `ImportCommitterTests`, `ImportBalanceCompensationTests`,
`ImportDuplicateDetectorTests`, `StatementBalanceParserTests`.

## Category suggestions

Recognition output stays uncategorized (`ParsedTransactionMapper`); categories are
suggested at review time, because an empty category drops a row out of every category
aggregate and budget. `CategorySuggestionProvider` (`Services/Categories/`) fills the
pickers in `ImportTransactionPreviewView` and `ReceiptConfirmationView`, tier by tier:

0. **Merchant memory** (expense only, batch `suggestions`): the category the user chose for the
   merchant (`MerchantCategoryMemory`: Wallet payments, To review, the merchant's edit sheet),
   if it still exists. It beats history: it is the latest explicit choice, history the most
   frequent one.
1. **History**: the category the user used most for the same merchant and type
   (`CategorySuggestionService.buildHistoryIndex`, built in `Task.detached` on every
   import and never cached, so it always reflects the store). This tier is the
   "learning": accepted suggestions become history, no separate store exists.
2. **Brand list** (expense only): `CategorySuggestionService.brandPresets` maps known
   merchants to `CategoryPreset` ids, resolved to the user's localized preset name.
   It is an array of pairs, not a dictionary literal (Red Flag 16). Add merchants there.
3. **Voice keywords** (expense only): `VoiceInputParser.keywordCategory(in:)`.

Merchants are compared after `normalizedMerchant` (letters only, lowercased); keywords
of 4 characters or fewer must match a whole word. Every candidate goes through
`TransactionDraftService.resolveCategory`; landing on "Other" counts as no suggestion.
Picking a category on one review row fills the other rows of the same merchant that the
user has not set by hand. Rows whose category is not one of the user's categories save
as uncategorized, because `TransactionStore.validate` would reject them and the import
loop would drop them.

4. **Apple Intelligence** (`IntelligentCategorySuggester`, `Services/Categories/`): only for rows
   the three tiers above left empty (cash withdrawals and own-account moves excluded), and only
   when `IntelligenceAvailability.isAvailable`. It runs AFTER the review screen appears
   (`.task`) and fills rows batch by batch, marked "Подобрано Apple Intelligence" until the user
   changes them; a slow model never delays the import. The answer schema is a run-time
   `DynamicGenerationSchema` `anyOf` over the user's own category names plus `NONE`, so the model
   cannot invent a category. Merchants are deduplicated by `normalizedMerchant` and sent 15 per
   request, one fresh `LanguageModelSession` each, greedy sampling. Two failed batches end the run
   (an unsupported language fails all of them alike). An accepted answer becomes history, so the
   same merchant is not asked again next time. Receipts ask it for the merchant when nothing else
   matched. Console.app, subsystem `Tenra`, category `CategoryIntelligence` logs batch sizes,
   timings and failures. Language caveat: Apple Intelligence must be enabled, which needs a
   supported device language; for a Russian-language iPhone it is usually off and the tier is
   simply skipped. Pinned (deterministic half) by `IntelligentCategorySuggesterTests`.

## Receipts

`ReceiptConfirmationView` requires the user to pick the destination account before the
recognized transaction can be added: a receipt carries no account information of its own.
Statements are reviewed as transaction cards in `ImportTransactionPreviewView`.

## Apple Pay payments the statement does not show

The Wallet action ([intents.md](intents.md) §6.1) saves a payment without asking, and the Wallet
trigger also fires for a declined one. `WalletStatementCheck.missing` lists the payments it saved
on the statement's account (`WalletCaptureStore.transactionIds`) that no expense row of the same
amount within a day accounts for, each row taken once. Only payments in the account's currency
(a foreign one appears converted), dated from the statement's first row to 2 days before its last
(a charge can post later). The review screen shows their count under the balance check; the sheet
(`WalletMissingPaymentsView`) lists them as History rows: tap edits, a long press deletes with the usual
confirmation. Nothing is deleted on its own. Pinned by `WalletStatementCheckTests`.

## Balance on import

An account's balance is `initialBalance + Σ realized transactions` with no creation-date cutoff, and
accounts are usually created with the user's REAL current balance. `ImportBalanceCompensation.apply`
(`Services/Balance/`) runs after the review screen saves rows: for each touched account it shifts
`initialBalance` by the contribution of rows dated strictly BEFORE the account's creation day (they are
already in the entered balance), persisted through `BalanceCoordinator.persistInitialBalance`. Rows on or
after the creation day are new money movement and still move the balance. Accounts with
`shouldCalculateFromTransactions` are never compensated. The CSV path into existing accounts does not use
it. Pinned by `ImportBalanceCompensationTests`.

## Tests

Deterministic parts are pinned in `TenraTests/Services/Import/` (one suite per type: the token
parsers, `DateOrderDetector`, `ColumnRoleResolver`, the validation of `IntelligentColumnRoleResolver`'s answers,
`PDFTextLayerExtractor`, `StatementTableAssembler`, `StatementInterpreter`,
`StatementOperationKind`, `StatementBalanceParser`, `ReceiptInterpreter`'s deterministic path,
`ParsedTransactionMapper`, `DocumentImportService`, duplicates, learning and the committer), plus
`TenraTests/Services/ImportBalanceCompensationTests.swift`,
`IntelligentCategorySuggesterTests.swift` and `Categories/CategorySuggestion*Tests.swift`. The
Vision and Apple Intelligence paths are not unit testable (device and model dependent); they
degrade into the tested deterministic paths.
