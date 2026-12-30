// Executes the assistant's tools over the synthetic fixture, the way FinanceToolkit does on
// the phone. Simplified (fixed FX rate, monthly budgets only) but deterministic, so the
// grader can compare the model's references with known values.

import {
  ACCOUNTS,
  ASSETS,
  BASE_CURRENCY,
  BUDGETS,
  CATEGORIES,
  DEBTS,
  FACTS,
  GOALS,
  LOAN_TERMS,
  RECURRING,
  SUBCATEGORIES,
  TODAY,
  TRANSACTIONS,
  USD_RATE,
  type Transaction,
} from "./fixture";
import { applyScenario, breakEvenMonths, loanPlan, PlanningError, projectSavings as growSavings, type LoanPlan, type LoanScenario } from "./planning";

type Input = Record<string, unknown>;
export class ToolInputError extends Error {}

const toBase = (amount: number, currency: string) => (currency === "USD" ? amount * USD_RATE : amount);
const round = (n: number) => Math.round(n * 100) / 100;
const categoryName = (id: string) => CATEGORIES.find((c) => c.id === id)?.name ?? id;
const accountName = (id: string) => ACCOUNTS.find((a) => a.id === id)?.name ?? id;

function str(input: Input, key: string, required = false): string | undefined {
  const value = input[key];
  if (value === undefined || value === null) {
    if (required) throw new ToolInputError(`${key} is required`);
    return undefined;
  }
  if (typeof value !== "string") throw new ToolInputError(`${key} must be a string`);
  return value;
}

function dateArg(input: Input, key: string, required = false): string | undefined {
  const value = str(input, key, required);
  if (value !== undefined && !/^\d{4}-\d{2}-\d{2}$/.test(value)) throw new ToolInputError(`${key} must be YYYY-MM-DD`);
  return value;
}

const list = (input: Input, key: string) => (Array.isArray(input[key]) ? (input[key] as string[]) : undefined);

function filterTx(input: Input, type: string): Transaction[] {
  const from = dateArg(input, "from") ?? "0000-01-01";
  const to = dateArg(input, "to") ?? TODAY;
  const categories = list(input, "category_ids");
  const accounts = list(input, "account_ids");
  return TRANSACTIONS.filter(
    (t) =>
      (type === "any" || t.type === type) &&
      t.date >= from &&
      t.date <= to &&
      t.date <= TODAY &&
      (!categories?.length || categories.includes(t.categoryId)) &&
      (!accounts?.length || accounts.includes(t.accountId)),
  );
}

function weekStart(date: string): string {
  const d = new Date(`${date}T00:00:00Z`);
  const shift = (d.getUTCDay() + 6) % 7;
  d.setUTCDate(d.getUTCDate() - shift);
  return d.toISOString().slice(0, 10);
}

function group(txs: Transaction[], by: string) {
  const key = (t: Transaction) =>
    by === "category" ? t.categoryId : by === "merchant" ? t.merchant : by === "day" ? t.date : by === "week" ? weekStart(t.date) : by === "month" ? t.date.slice(0, 7) : "all";
  const label = (k: string) => (by === "category" ? categoryName(k) : k);
  const map = new Map<string, { total: number; count: number }>();
  for (const t of txs) {
    const entry = map.get(key(t)) ?? { total: 0, count: 0 };
    entry.total += toBase(t.amount, t.currency);
    entry.count += 1;
    map.set(key(t), entry);
  }
  const total = txs.reduce((n, t) => n + toBase(t.amount, t.currency), 0);
  const groups = [...map.entries()].map(([k, v]) => ({ key: k, label: label(k), total: round(v.total), count: v.count, share: total ? round(v.total / total) : 0 }));
  groups.sort((a, b) => (by === "day" || by === "week" || by === "month" ? a.key.localeCompare(b.key) : b.total - a.total));
  return { total: round(total), groups };
}

function spendingSummary(input: Input) {
  const type = str(input, "type", true)!;
  const by = str(input, "group_by") ?? "none";
  const txs = filterTx(input, type);
  const { total, groups } = group(txs, by);
  return { currency: BASE_CURRENCY, type, from: dateArg(input, "from"), to: dateArg(input, "to") ?? TODAY, total, count: txs.length, groups: by === "none" ? [] : groups };
}

function comparePeriods(input: Input) {
  const type = str(input, "type", true)!;
  const by = str(input, "group_by") ?? "none";
  const current = input.current as Input | undefined;
  const previous = input.previous as Input | undefined;
  if (!current || !previous) throw new ToolInputError("current and previous are required");
  const a = group(filterTx(current, type), by);
  const b = group(filterTx(previous, type), by);
  const keys = new Set([...a.groups, ...b.groups].map((g) => g.key));
  const groups = [...keys]
    .map((k) => {
      const cur = a.groups.find((g) => g.key === k)?.total ?? 0;
      const prev = b.groups.find((g) => g.key === k)?.total ?? 0;
      return { key: k, label: by === "category" ? categoryName(k) : k, current: cur, previous: prev, change: round(cur - prev) };
    })
    .sort((x, y) => Math.abs(y.change) - Math.abs(x.change));
  return {
    currency: BASE_CURRENCY,
    type,
    current: { from: current.from, to: current.to, total: a.total },
    previous: { from: previous.from, to: previous.to, total: b.total },
    change: round(a.total - b.total),
    change_percent: b.total ? round(((a.total - b.total) / b.total) * 100) : null,
    groups: by === "none" ? [] : groups,
  };
}

function searchTransactions(input: Input) {
  const type = str(input, "type") ?? "any";
  const query = str(input, "query")?.toLowerCase();
  const min = typeof input.min_amount === "number" ? input.min_amount : -Infinity;
  const max = typeof input.max_amount === "number" ? input.max_amount : Infinity;
  const limit = Math.min(Math.max(Number(input.limit ?? 20), 1), 50);
  let txs = filterTx(input, type).filter((t) => {
    const base = toBase(t.amount, t.currency);
    return base >= min && base <= max && (!query || t.merchant.toLowerCase().includes(query) || t.note.toLowerCase().includes(query));
  });
  txs = str(input, "sort") === "largest"
    ? [...txs].sort((a, b) => toBase(b.amount, b.currency) - toBase(a.amount, a.currency))
    : [...txs].sort((a, b) => b.date.localeCompare(a.date) || b.id.localeCompare(a.id));
  return {
    currency: BASE_CURRENCY,
    count_total: txs.length,
    items: txs.slice(0, limit).map((t) => ({
      id: t.id, date: t.date, type: t.type, amount: t.amount, currency: t.currency, amount_base: toBase(t.amount, t.currency),
      category_id: t.categoryId, category: categoryName(t.categoryId), merchant: t.merchant, note: t.note,
      account_id: t.accountId, account: accountName(t.accountId),
    })),
  };
}

export function balanceOf(accountId: string): number {
  const account = ACCOUNTS.find((a) => a.id === accountId)!;
  if (account.kind === "loan") {
    const paid = TRANSACTIONS.filter((t) => t.categoryId === "cat_loan").length * 60_000; // principal part
    return account.initial + paid;
  }
  return TRANSACTIONS.reduce((n, t) => {
    if (t.toAccountId === accountId) return n + t.amount;
    if (t.accountId !== accountId) return n;
    return n + (t.type === "income" ? t.amount : -t.amount);
  }, account.initial);
}

function getAccounts() {
  const accounts = ACCOUNTS.map((a) => ({ id: a.id, name: a.name, kind: a.kind, currency: a.currency, balance: round(balanceOf(a.id)), balance_base: round(toBase(balanceOf(a.id), a.currency)) }));
  const assets = accounts.filter((a) => a.kind !== "loan").reduce((n, a) => n + a.balance_base, 0);
  const debts = accounts.filter((a) => a.kind === "loan").reduce((n, a) => n + a.balance_base, 0);
  return { currency: BASE_CURRENCY, total_base: round(assets), net_worth: round(assets + debts), accounts };
}

function daysBetween(a: string, b: string) {
  return Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / 86_400_000);
}

function getBudgets(input: Input) {
  const on = dateArg(input, "on_date") ?? TODAY;
  const from = `${on.slice(0, 7)}-01`;
  const end = new Date(Date.UTC(Number(on.slice(0, 4)), Number(on.slice(5, 7)), 0)).toISOString().slice(0, 10);
  return {
    currency: BASE_CURRENCY,
    on_date: on,
    budgets: BUDGETS.map((b) => {
      const spent = filterTx({ from, to: on, category_ids: [b.categoryId] }, "expense").reduce((n, t) => n + toBase(t.amount, t.currency), 0);
      return { category_id: b.categoryId, category: categoryName(b.categoryId), period: "monthly", limit: b.limit, spent: round(spent), remaining: round(b.limit - spent), percent: round((spent / b.limit) * 100), days_left: daysBetween(on, end) };
    }),
  };
}

function nextDate(dayOfMonth: number, after = TODAY): string {
  const y = Number(after.slice(0, 4));
  const m = Number(after.slice(5, 7));
  const candidate = `${after.slice(0, 7)}-${String(dayOfMonth).padStart(2, "0")}`;
  if (candidate > after) return candidate;
  const nm = m === 12 ? 1 : m + 1;
  const ny = m === 12 ? y + 1 : y;
  return `${ny}-${String(nm).padStart(2, "0")}-${String(dayOfMonth).padStart(2, "0")}`;
}

function listRecurring(input: Input) {
  const kind = str(input, "kind") ?? "all";
  const items = RECURRING.filter((r) => (kind === "all" || r.kind === kind) && (!input.active_only || r.active)).map((r) => ({
    id: r.id, name: r.name, kind: r.kind, type: r.type, amount: r.amount, currency: r.currency,
    amount_base: round(toBase(r.amount, r.currency)), monthly_base: round(toBase(r.amount, r.currency)), frequency: "monthly",
    next_date: nextDate(r.dayOfMonth), category: categoryName(r.categoryId), account: accountName(r.accountId), active: r.active,
  }));
  const monthly = items.filter((i) => i.kind === "subscription" && i.type === "expense").reduce((n, i) => n + i.monthly_base, 0);
  return { currency: BASE_CURRENCY, items, subscriptions_monthly_total_base: round(monthly), missing_rates: [] as string[] };
}

function getInsights() {
  const cafeBudget = getBudgets({}).budgets.find((b) => b.category_id === "cat_cafe")!;
  return {
    health_score: {
      score: 72,
      components: [
        { key: "savings", label: "Сбережения", score: 64 },
        { key: "budgets", label: "Бюджеты", score: 58 },
        { key: "recurring", label: "Регулярные", score: 81 },
        { key: "cushion", label: "Подушка", score: 90 },
        { key: "cashflow", label: "Поток", score: 70 },
      ],
    },
    insights: [
      { id: "ins_cafe_trend", type: "categoryTrend", severity: "warning", title: "Кафе растёт", category_id: "cat_cafe" },
      { id: "ins_cafe_budget", type: "budgetAlert", severity: cafeBudget.percent >= 90 ? "critical" : "warning", title: "Бюджет на кафе", percent: cafeBudget.percent },
      { id: "ins_subs", type: "recurringLoad", severity: "neutral", title: "Подписки", monthly_total: listRecurring({ kind: "subscription" }).subscriptions_monthly_total_base },
    ],
  };
}

/** What an everyday day takes in the simulated history. */
const USUAL_PER_DAY = 9_000;

function forecastBalance(input: Input) {
  const until = dateArg(input, "until", true)!;
  if (until <= TODAY) throw new ToolInputError("until must be after today");
  const accountIds = list(input, "account_ids")?.length ? list(input, "account_ids")! : ACCOUNTS.filter((a) => a.kind === "regular").map((a) => a.id);
  const start = accountIds.reduce((n, id) => n + toBase(balanceOf(id), ACCOUNTS.find((a) => a.id === id)?.currency ?? "KZT"), 0);
  const obligations = RECURRING.filter((r) => r.type === "expense" && r.active)
    .map((r) => ({ date: nextDate(r.dayOfMonth), label: r.name, amount: toBase(r.amount, r.currency) }))
    .filter((o) => o.date > TODAY && o.date < until)
    .sort((a, b) => a.date.localeCompare(b.date));
  const extras = (Array.isArray(input.extra_changes) ? (input.extra_changes as Input[]) : []).map((c) => ({ date: String(c.date), label: String(c.label), amount: Number(c.amount) }));
  const cushion = typeof input.cushion === "number" ? input.cushion : 0;
  const obligationsTotal = obligations.reduce((n, o) => n + o.amount, 0);
  const extraTotal = extras.filter((e) => e.date > TODAY && e.date < until).reduce((n, e) => n + e.amount, 0);
  const days = daysBetween(TODAY, until);
  const free = start - obligationsTotal - cushion + extraTotal;
  const allowance = free > 0 ? Math.floor(free / days) : 0;
  const series = [];
  let balance = start;
  for (let i = 0; i <= days; i++) {
    const date = new Date(Date.parse(`${TODAY}T00:00:00Z`) + i * 86_400_000).toISOString().slice(0, 10);
    if (i > 0) balance -= allowance;
    balance -= obligations.filter((o) => o.date === date).reduce((n, o) => n + o.amount, 0);
    balance += extras.filter((e) => e.date === date).reduce((n, e) => n + e.amount, 0);
    series.push({ date, balance: round(balance) });
  }
  return {
    currency: BASE_CURRENCY, today: TODAY, until, days, start_balance: round(start), obligations, obligations_total: round(obligationsTotal),
    cushion, extra_changes_total: round(extraTotal), free_amount: round(free), daily_allowance: allowance,
    usual_per_day: USUAL_PER_DAY, left_at_usual_pace: round(free - USUAL_PER_DAY * days),
    left_at_this_pace: typeof input.spend_per_day === "number" ? round(free - Math.max(0, input.spend_per_day) * days) : null, series,
  };
}

const KEYWORDS: Record<string, string> = { кофе: "cat_cafe", обед: "cat_cafe", lunch: "cat_cafe", coffee: "cat_cafe", такси: "cat_transport", taxi: "cat_transport", продукты: "cat_groceries", зарплат: "cat_salary", salary: "cat_salary" };

function resolveCategory(value: string | undefined, note?: string): string | null {
  const text = `${value ?? ""} ${note ?? ""}`.toLowerCase();
  const byId = CATEGORIES.find((c) => c.id === value);
  if (byId) return byId.id;
  const byName = CATEGORIES.find((c) => value && c.name.toLowerCase().includes(value.toLowerCase()));
  if (byName) return byName.id;
  for (const [word, id] of Object.entries(KEYWORDS)) if (text.includes(word)) return id;
  return null;
}

function resolveAccount(value: string | null | undefined): string {
  if (!value) return "acc_kaspi";
  const v = value.toLowerCase();
  const byId = ACCOUNTS.find((a) => a.id === value);
  if (byId) return byId.id;
  if (v.includes("usd") || v.includes("доллар") || v.includes("dollar") || v.includes("freedom")) return "acc_usd";
  if (v.includes("депозит") || v.includes("deposit")) return "acc_deposit";
  return "acc_kaspi";
}

let draftSeq = 0;
// The case's language: goal and person names come back in it.
let caseLocale: "ru" | "en" = "ru";
export function resetDrafts(locale: "ru" | "en" = "ru") {
  draftSeq = 0;
  caseLocale = locale;
}

function draftTransactions(input: Input) {
  const items = input.items;
  if (!Array.isArray(items) || items.length === 0) throw new ToolInputError("items must be a non-empty array");
  // As FinanceToolkit.draftOperation does: a transfer goes between two different accounts that
  // are not loans (a deposit may be either end); to_account is required, and without account
  // the phone takes the usual source (the main card here) and marks it as a guess. An item that
  // fails is skipped, and with nothing left the call fails, as on the phone.
  const eligible = (value: unknown) => {
    if (typeof value !== "string" || !value) return null;
    const id = resolveAccount(value);
    const kind = ACCOUNTS.find((a) => a.id === id)?.kind;
    return kind && kind !== "loan" ? id : null;
  };
  const skipped: { index: number; reason: string }[] = [];
  const kept: { item: Input; account: string; guessed: boolean; subcategory: string | null }[] = [];
  (items as Input[]).forEach((item, index) => {
    if (item.type === "transfer") {
      const to = eligible(item.to_account);
      const named = item.account ? eligible(item.account) : null;
      if (!to) {
        skipped.push({ index, reason: "a transfer needs to_account, an account that is not a loan (a loan payment is the loan_payment form)" });
        return;
      }
      if (item.account && !named) {
        skipped.push({ index, reason: "account is not an account that can send a transfer (a loan never does)" });
        return;
      }
      const from = named ?? (to === "acc_kaspi" ? "acc_usd" : "acc_kaspi");
      if (from === to) {
        skipped.push({ index, reason: "account and to_account are the same" });
        return;
      }
      kept.push({ item, account: from, guessed: !named, subcategory: null });
      return;
    }
    let subcategory: string | null = null;
    const wanted = typeof item.subcategory === "string" ? item.subcategory.trim() : "";
    if (wanted) {
      const category = resolveCategory((item.category as string | null) ?? undefined, (item.note as string | null) ?? undefined);
      const subs = category ? SUBCATEGORIES[category] ?? [] : [];
      const found = subs.find((s) => s.id === wanted || s.name.toLowerCase() === wanted.toLowerCase());
      if (!found) {
        skipped.push({ index, reason: `${category ? categoryName(category) : "the category"} has no subcategory ${wanted}; use one listed in <app_context>, or draft without it` });
        return;
      }
      subcategory = found.name;
    }
    kept.push({ item, account: resolveAccount(item.account as string | null), guessed: false, subcategory });
  });
  if (kept.length === 0) {
    throw new ToolInputError(`Nothing could be drafted: ${skipped.map((s) => s.reason).join("; ")}. Ask the user for what is missing.`);
  }
  return {
    draft_id: `draft_${++draftSeq}`,
    skipped,
    items: kept.map(({ item, account, guessed, subcategory }) => {
      const category = item.type === "transfer" ? null : resolveCategory((item.category as string | null) ?? undefined, (item.note as string | null) ?? undefined);
      const to = item.type === "transfer" ? resolveAccount(item.to_account as string) : null;
      return {
        type: item.type, amount: item.amount, currency: (item.currency as string | null) ?? ACCOUNTS.find((a) => a.id === account)!.currency,
        category_id: category, category: category ? categoryName(category) : null, subcategory,
        account_id: account, account: accountName(account),
        ...(to ? { to_account_id: to, to_account: accountName(to) } : {}),
        ...(guessed ? { guessed: ["account"] } : {}),
        date: (item.date as string | null) ?? TODAY, note: item.note ?? null,
      };
    }),
    saved: false,
  };
}

function draftBudget(input: Input) {
  const category = resolveCategory(str(input, "category", true));
  if (!category) throw new ToolInputError("unknown category");
  return { draft_id: `draft_${++draftSeq}`, category_id: category, category: categoryName(category), amount: input.amount, period: input.period, previous_limit: BUDGETS.find((b) => b.categoryId === category)?.limit ?? null, saved: false };
}

// As FinanceToolkit+Changes does: an income or an expense on an everyday account may be changed
// or deleted; a transfer and a loan or deposit record are refused.
function changeable(id: string): Transaction {
  const tx = TRANSACTIONS.find((t) => t.id === id);
  if (!tx) throw new ToolInputError(`Unknown transaction ${id}. Use an id from search_transactions.`);
  if (tx.type !== "expense" && tx.type !== "income") {
    throw new ToolInputError(`The record of ${tx.date} is not a plain income or expense (a transfer, a loan or a deposit record): it is changed in History, on its own screen. Offer an open block to the history.`);
  }
  const account = ACCOUNTS.find((a) => a.id === tx.accountId);
  if (account && account.kind !== "regular") {
    throw new ToolInputError(`The record of ${tx.date} belongs to a loan or a deposit: it is changed on that account's screen. Offer an open block to the account.`);
  }
  return tx;
}

const recordSummary = (tx: Transaction) => ({
  transaction_id: tx.id, date: tx.date, type: tx.type, amount: tx.amount, currency: tx.currency, category: categoryName(tx.categoryId), merchant: tx.merchant,
});

function draftTransactionEdit(input: Input) {
  const before = changeable(str(input, "transaction_id", true) ?? "");
  const after = { ...before };
  if (typeof input.amount === "number") {
    if (!(input.amount > 0)) throw new ToolInputError("amount must be positive.");
    after.amount = input.amount;
  }
  const reference = str(input, "category");
  if (reference) {
    const found = CATEGORIES.find((c) => c.type === before.type && (c.id === reference || c.name.toLowerCase() === reference.toLowerCase()));
    if (!found) throw new ToolInputError(`Unknown ${before.type} category ${reference}. Use a category id from <app_context>.`);
    after.categoryId = found.id;
  }
  const date = dateArg(input, "date");
  if (date) {
    if (date > TODAY) throw new ToolInputError("date cannot be in the future.");
    after.date = date;
  }
  const note = str(input, "note");
  if (note != null) after.merchant = note.trim();
  if (after.amount === before.amount && after.categoryId === before.categoryId && after.date === before.date && after.merchant === before.merchant) {
    throw new ToolInputError("Nothing changes: give a new amount, category, date or note.");
  }
  return { draft_id: `draft_${++draftSeq}`, transaction_id: before.id, before: recordSummary(before), after: recordSummary(after), saved: false };
}

function draftTransactionDelete(input: Input) {
  const ids = [...new Set(Array.isArray(input.transaction_ids) ? input.transaction_ids.map(String) : [])];
  if (ids.length === 0) throw new ToolInputError("transaction_ids must not be empty.");
  if (ids.length > 20) throw new ToolInputError("At most 20 records in one draft. Draft the first 20, or point the user to History for a larger clean-up.");
  const items: ReturnType<typeof recordSummary>[] = [];
  const skipped: { transaction_id: string; reason: string }[] = [];
  for (const id of ids) {
    try {
      items.push(recordSummary(changeable(id)));
    } catch (error) {
      if (!(error instanceof ToolInputError)) throw error;
      skipped.push({ transaction_id: id, reason: error.message });
    }
  }
  if (items.length === 0) throw new ToolInputError(`Nothing could be drafted: ${skipped.map((s) => s.reason).join("; ")}`);
  return { draft_id: `draft_${++draftSeq}`, count: items.length, items, skipped, saved: false };
}

// As FinanceToolkitCompute.recurringCandidates does, on the fixture: Steam is charged on the 21st
// of every month and is not a subscription in the app.
function findRecurringCandidates() {
  const steam = TRANSACTIONS.filter((t) => t.merchant === "Steam" && t.date <= TODAY).sort((a, b) => a.date.localeCompare(b.date));
  const last = steam[steam.length - 1];
  if (!last || steam.length < 3) return { candidates: [], count_total: 0 };
  return {
    candidates: [{
      name: "Steam", amount: last.amount, currency: last.currency, frequency: "monthly", times: steam.length, last_date: last.date,
      next_date: "2026-11-21", category_id: last.categoryId, category: categoryName(last.categoryId), account_id: last.accountId, account: accountName(last.accountId),
    }],
    count_total: 1,
  };
}

// As FinanceToolkitCompute.subscriptionAudit does: the fixture's subscriptions with their charges.
function getSubscriptionAudit() {
  const subscriptions = RECURRING.filter((r) => r.kind === "subscription").map((r) => {
    const own = TRANSACTIONS.filter((t) => t.merchant === r.name && t.date <= TODAY).sort((a, b) => b.date.localeCompare(a.date));
    const last = own[0];
    return {
      id: r.id, name: r.name, amount: r.amount, currency: r.currency, frequency: "monthly", active: r.active,
      charges_total: own.length, last_charge: last?.date ?? null, days_since_last_charge: last ? daysBetween(last.date, TODAY) : null,
      recent_charges: own.slice(0, 4).map((t) => ({ date: t.date, amount: t.amount })), price_change_percent: null,
      missed: r.active && (!last || daysBetween(last.date, TODAY) > 46), same_name_as: [],
    };
  });
  return { today: TODAY, subscriptions };
}

// As FinanceToolkitCompute.budgetSuggestions does: the three whole months before this one.
function suggestBudgets() {
  const year = Number(TODAY.slice(0, 4));
  const month = Number(TODAY.slice(5, 7));
  const months = [3, 2, 1].map((back) => new Date(Date.UTC(year, month - 1 - back, 1)).toISOString().slice(0, 7));
  const rows = CATEGORIES.filter((c) => c.type === "expense").map((c) => {
    const byMonth = months.map((m) => round(TRANSACTIONS.filter((t) => t.type === "expense" && t.categoryId === c.id && t.date.slice(0, 7) === m).reduce((n, t) => n + toBase(t.amount, t.currency), 0)));
    const limit = BUDGETS.find((b) => b.categoryId === c.id)?.limit ?? null;
    const average = round(byMonth.reduce((n, v) => n + v, 0) / months.length);
    return {
      category_id: c.id, category: c.name, months: months.map((m, i) => ({ month: m, spent: byMonth[i] })), average, highest: Math.max(...byMonth),
      limit, months_over: limit === null ? null : byMonth.filter((v) => v > limit).length, other_period: false,
    };
  }).filter((r) => r.average > 0 || r.limit !== null).sort((a, b) => b.average - a.average);
  return { currency: BASE_CURRENCY, from: `${months[0]}-01`, months_counted: months.length, categories: rows };
}

// As FinanceToolkit.cleanupOverview does: counts from the other sweeps.
function getCleanupOverview() {
  const audit = getCategoryAudit();
  return {
    on_review: getReviewQueue().total,
    review_questions_on_screen: 0,
    duplicate_groups: findDuplicates().count_total,
    categories_unused: audit.categories.filter((c) => c.unused).length,
    categories_idle: audit.categories.filter((c) => c.idle).length,
    records_without_category: 0,
    subscriptions_missed: getSubscriptionAudit().subscriptions.filter((s) => s.missed).length,
  };
}

// As FinanceToolkitCompute.merchants does, on the fixture: nothing is remembered, no brands.
function getMerchants() {
  const from = `${Number(TODAY.slice(0, 4)) - 1}${TODAY.slice(4)}`;
  const tallies: Record<string, { records: number; total: number; categories: Record<string, number> }> = {};
  for (const t of TRANSACTIONS) {
    if (t.type !== "expense" || t.date < from || t.date > TODAY || t.merchant.trim().length < 3) continue;
    const tally = (tallies[t.merchant] ??= { records: 0, total: 0, categories: {} });
    tally.records += 1;
    tally.total += toBase(t.amount, t.currency);
    const category = categoryName(t.categoryId);
    tally.categories[category] = (tally.categories[category] ?? 0) + 1;
  }
  const ranked = Object.entries(tallies).sort((a, b) => b[1].records - a[1].records || a[0].localeCompare(b[0]));
  return {
    from, to: TODAY, currency: BASE_CURRENCY,
    merchants: ranked.slice(0, 40).map(([merchant, tally]) => ({
      merchant, records: tally.records, total: round(tally.total),
      categories: Object.entries(tally.categories).sort((a, b) => b[1] - a[1]).map(([category, records]) => ({ category, records })),
      remembered_category: null, brand: null,
    })),
    merchants_total: ranked.length,
    look_alike: [],
  };
}

function draftMerchantRule(input: Input) {
  const merchant = (str(input, "merchant", true) ?? "").trim();
  if (merchant.length < 3) throw new ToolInputError(`${merchant} is too short to be a merchant's name. Use a name from get_merchants.`);
  const reference = (str(input, "category", true) ?? "").trim().toLowerCase();
  const category = CATEGORIES.find((c) => c.type === "expense" && (c.id === reference || c.name.toLowerCase() === reference));
  if (!category) throw new ToolInputError(`Unknown expense category ${reference}. Use a category id from <app_context>.`);
  const elsewhere = TRANSACTIONS.filter((t) => t.type === "expense" && t.merchant.toLowerCase() === merchant.toLowerCase() && t.categoryId !== category.id).length;
  return { draft_id: `draft_${++draftSeq}`, merchant, category_id: category.id, category: category.name, records_in_other_categories: elsewhere, saved: false };
}

function draftMerchantBrand(input: Input) {
  const merchants = Array.isArray(input.merchants) ? [...new Set((input.merchants as unknown[]).map((m) => String(m).trim()))] : [];
  if (merchants.some((m) => m.length < 3)) throw new ToolInputError("A merchant's name is too short. Use names from get_merchants.");
  if (merchants.length < 2) throw new ToolInputError("Give at least two different merchants to join.");
  if (merchants.length > 10) throw new ToolInputError("At most 10 merchants in one brand draft.");
  return { draft_id: `draft_${++draftSeq}`, merchants, name: str(input, "name")?.trim() || null, saved: false };
}

// As FinanceToolkit+Actions does.
function hhmm(raw: string | undefined, fallback: string) {
  const value = raw ?? fallback;
  if (!/^([01]\d|2[0-3]):[0-5]\d$/.test(value)) throw new ToolInputError("time must be HH:MM, 00:00 to 23:59.");
  return value;
}

function draftReminder(input: Input) {
  const text = (str(input, "text", true) ?? "").trim();
  if (!text || text.length > 200) throw new ToolInputError("text must be 1 to 200 characters.");
  const date = dateArg(input, "date");
  if (!date) throw new ToolInputError("date must be YYYY-MM-DD.");
  if (date < TODAY) throw new ToolInputError("The reminder must be later than now.");
  const time = hhmm(str(input, "time"), "10:00");
  return { draft_id: `draft_${++draftSeq}`, text, date, time, set: false };
}

function draftSpendingReminder(input: Input) {
  if (typeof input.on !== "boolean") throw new ToolInputError("on must be true or false.");
  const time = hhmm(str(input, "time"), "20:00");
  if (input.on === false) throw new ToolInputError("The spending reminder is already set that way.");
  return { draft_id: `draft_${++draftSeq}`, on: input.on, time, was_on: false, saved: false };
}

function draftAccountChange(input: Input) {
  const reference = (str(input, "account", true) ?? "").trim().toLowerCase();
  const account = ACCOUNTS.find((a) => a.id === reference) ?? ACCOUNTS.find((a) => a.name.toLowerCase() === reference);
  if (!account) throw new ToolInputError(`Unknown account ${reference}. Use an account id from <app_context>.`);
  const name = (str(input, "name") ?? "").trim();
  if (!name && typeof input.in_total !== "boolean") throw new ToolInputError("Nothing changes: give a new name or in_total.");
  return { draft_id: `draft_${++draftSeq}`, account_id: account.id, name: name || account.name, in_total: input.in_total ?? true, saved: false };
}

// As FinanceToolkit+Merchants.draftFeedback does.
function draftFeedback(input: Input) {
  const text = (str(input, "text", true) ?? "").trim();
  if (!text) throw new ToolInputError("text must not be empty: ask the user what to tell the developer.");
  if (text.length > 2000) throw new ToolInputError("text must be 2000 characters or fewer.");
  return { draft_id: `draft_${++draftSeq}`, text, sent: false };
}

// As FinanceToolkit+Accounts.draftBalanceCorrection does.
function draftBalanceCorrection(input: Input) {
  const reference = (str(input, "account", true) ?? "").trim().toLowerCase();
  const account = ACCOUNTS.find((a) => a.id === reference) ?? ACCOUNTS.find((a) => a.name.toLowerCase() === reference);
  if (!account) throw new ToolInputError(`Unknown account ${reference}. Use an account id from <app_context>.`);
  if (account.kind !== "regular") throw new ToolInputError(`${account.name} is a loan or a deposit: its balance follows its terms and is changed on its own screen. Offer an open block to the account.`);
  if (typeof input.balance !== "number" || !Number.isFinite(input.balance)) throw new ToolInputError("balance must be a number.");
  const before = round(balanceOf(account.id));
  const after = round(input.balance);
  if (Math.abs(after - before) < 0.01) throw new ToolInputError(`${account.name} already shows this balance.`);
  return { draft_id: `draft_${++draftSeq}`, account_id: account.id, account: account.name, currency: account.currency, before, after, difference: round(after - before), saved: false };
}

// As FinanceToolkit+Categories.draftSubcategory does.
function draftSubcategory(input: Input) {
  const reference = (str(input, "category", true) ?? "").trim().toLowerCase();
  const subject = CATEGORIES.find((c) => c.id === reference) ?? CATEGORIES.find((c) => c.name.toLowerCase() === reference);
  if (!subject) throw new ToolInputError(`Unknown category ${reference} in category. Use a category id from <app_context>.`);
  const name = (str(input, "name", true) ?? "").trim();
  if (!name || name.length > 40) throw new ToolInputError("name must be 1 to 40 characters.");
  const merchant = (str(input, "merchant") ?? "").trim().toLowerCase();
  const records = merchant ? TRANSACTIONS.filter((t) => t.categoryId === subject.id && t.merchant.toLowerCase().includes(merchant)).length : 0;
  if (merchant && records === 0) throw new ToolInputError(`No record of ${subject.name} has ${merchant} in its name. Check the merchant with get_category_audit or search_transactions.`);
  return {
    draft_id: `draft_${++draftSeq}`, category_id: subject.id, category: subject.name, subcategory: name, new: true,
    records: Math.min(records, 300), records_left: Math.max(0, records - 300), saved: false,
  };
}

// As FinanceToolkitCompute.duplicates does: the same day, type, amount, currency and account.
function findDuplicates() {
  const from = `${Number(TODAY.slice(0, 4)) - 1}${TODAY.slice(4)}`;
  const groups: Record<string, typeof TRANSACTIONS> = {};
  for (const t of TRANSACTIONS) {
    if ((t.type !== "expense" && t.type !== "income") || t.date < from || t.date > TODAY) continue;
    (groups[`${t.date}|${t.type}|${t.currency}|${Math.round(t.amount * 100)}|${t.accountId}`] ??= []).push(t);
  }
  const found = Object.values(groups).filter((g) => g.length > 1).map((g) => ({
    date: g[0]!.date, type: g[0]!.type, amount: g[0]!.amount, currency: g[0]!.currency,
    same_merchant: new Set(g.map((t) => t.merchant.trim().toLowerCase())).size === 1,
    records: g.map((t) => ({ transaction_id: t.id, merchant: t.merchant, category: categoryName(t.categoryId), account: accountName(t.accountId), recurring: false })),
  })).sort((a, b) => b.date.localeCompare(a.date));
  return { from, to: TODAY, groups: found.slice(0, 20), count_total: found.length };
}

// As FinanceToolkitCompute.categoryAudit does, on the fixture: the last twelve months by category.
function getCategoryAudit() {
  const from = `${Number(TODAY.slice(0, 4)) - 1}${TODAY.slice(4)}`;
  const totals: Record<string, number> = {};
  const rows = CATEGORIES.filter((c) => c.type === "expense" || c.type === "income").map((c) => {
    const all = TRANSACTIONS.filter((t) => t.categoryId === c.id && t.type === c.type && t.date <= TODAY);
    const recent = all.filter((t) => t.date >= from);
    const total = round(recent.reduce((sum, t) => sum + toBase(t.amount, t.currency), 0));
    totals[c.type] = (totals[c.type] ?? 0) + total;
    const merchants: Record<string, number> = {};
    for (const t of recent) if (t.merchant) merchants[t.merchant] = (merchants[t.merchant] ?? 0) + 1;
    return {
      c, total, records: recent.length, all: all.length, merchants,
      last: all.map((t) => t.date).sort().pop() ?? null,
      top: Object.entries(merchants).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).slice(0, 8)
        .map(([name, records]) => ({ name, records, share_percent: recent.length ? Math.round((records / recent.length) * 1000) / 10 : 0 })),
    };
  });
  // Pairs of categories of one type that share merchants, as FinanceToolkitCompute does.
  const pairs: Record<string, { ids: [string, string]; names: [string, string]; merchants: [string, number][]; records: number }> = {};
  for (let i = 0; i < rows.length; i++) {
    for (let j = 0; j < rows.length; j++) {
      const a = rows[i]!;
      const b = rows[j]!;
      if (a.c.type !== b.c.type || a.c.id >= b.c.id) continue;
      for (const [merchant, count] of Object.entries(a.merchants)) {
        const other = b.merchants[merchant];
        if (!other) continue;
        const key = `${a.c.id}|${b.c.id}`;
        const pair = (pairs[key] ??= { ids: [a.c.id, b.c.id], names: [a.c.name, b.c.name], merchants: [], records: 0 });
        pair.merchants.push([merchant, count + other]);
        pair.records += count + other;
      }
    }
  }
  const shared = Object.values(pairs)
    .sort((x, y) => y.records - x.records || x.names[0].localeCompare(y.names[0]))
    .slice(0, 10)
    .map((p) => ({
      category_ids: p.ids, categories: p.names, records: p.records,
      merchants: p.merchants.sort((x, y) => y[1] - x[1] || x[0].localeCompare(y[0])).slice(0, 5).map(([name]) => name),
    }));
  return {
    from, to: TODAY, currency: BASE_CURRENCY,
    categories: rows.sort((a, b) => b.total - a.total || a.c.name.localeCompare(b.c.name)).map((r) => ({
      id: r.c.id, name: r.c.name, type: r.c.type, records: r.records, total: r.total,
      share_percent: totals[r.c.type] ? Math.round((r.total / totals[r.c.type]!) * 1000) / 10 : 0,
      last_date: r.last, unused: r.all === 0, idle: r.all > 0 && r.records === 0,
      has_budget: BUDGETS.some((b) => b.categoryId === r.c.id), merchants: Object.keys(r.merchants).length, top_merchants: r.top,
      subcategories: (SUBCATEGORIES[r.c.id] ?? []).map((sub) => ({ id: sub.id, name: sub.name, records: 0 })),
      without_subcategory: SUBCATEGORIES[r.c.id] ? r.records : 0,
    })),
    shared_merchants: shared,
    without_category: { records: 0, total: 0 },
  };
}

// As FinanceToolkit+ChangePlan does: the changes are checked one by one, none may step on
// another, and the draft runs merchants first, then renames, merges and subcategories, then
// deletions.
function proposeChanges(input: Input) {
  const changes = input.changes;
  if (!Array.isArray(changes) || changes.length === 0) throw new ToolInputError("changes is empty: give at least one change.");
  if (changes.length > 20) throw new ToolInputError(`${changes.length} changes: at most 20 on one card. Keep the most useful ones.`);
  const find = (raw: unknown, field: string, number: number) => {
    const reference = String(raw ?? "").trim().toLowerCase();
    const found = CATEGORIES.find((c) => c.id === reference) ?? CATEGORIES.find((c) => c.name.toLowerCase() === reference);
    if (!found) throw new ToolInputError(`Change ${number}: Unknown category ${String(raw ?? "")} in ${field}. Use a category id from <app_context>.`);
    return found;
  };
  const changed: Record<string, number> = {};
  const targets: Record<string, number> = {};
  const movedMerchants: Record<string, number> = {};
  let moved = 0;
  const subcategories: Record<string, number> = {};
  const newNames: Record<string, number> = {};
  const stage: Record<string, number> = { new_category: 0, move_merchant: 0, rename: 1, merge: 2, to_subcategory: 2, add_subcategory: 2, delete: 3 };
  const needlesOf = (raw: unknown) => (Array.isArray(raw) ? raw : []).map((m) => String(m ?? "").trim()).filter((m) => m.length >= 2);
  const out = (changes as Input[]).map((change, offset) => {
    const number = offset + 1;
    const fail = (message: string) => new ToolInputError(`Change ${number}: ${message}`);
    const reason = String(change.reason ?? "").trim();
    if (!reason || reason.length > 160) throw fail("reason must be one line of 1 to 160 characters.");
    const claim = (c: { id: string; name: string }) => {
      const other = changed[c.id] ?? targets[c.id];
      if (other) throw fail(`${c.name} is already in change ${other}. One change per category; a category that takes records is not changed itself.`);
      changed[c.id] = number;
    };
    const send = (c: { id: string; name: string }) => {
      if (changed[c.id]) throw fail(`${c.name} is changed by change ${changed[c.id]}: send the records to a category that stays as it is.`);
      targets[c.id] ??= number;
    };
    const records = (id: string) => TRANSACTIONS.filter((t) => t.categoryId === id).length;
    switch (change.action) {
      case "rename": {
        const subject = find(change.category, "category", number);
        const name = String(change.name ?? "").trim();
        if (!name || name.length > 40) throw fail("rename needs name, 1 to 40 characters.");
        if (name === subject.name) throw fail(`${subject.name} is already called that.`);
        const twin = CATEGORIES.find((c) => c.id !== subject.id && c.type === subject.type && c.name.toLowerCase() === name.toLowerCase());
        if (twin) throw fail(`A category called ${twin.name} exists (${twin.id}). To join them use merge.`);
        claim(subject);
        return { action: "rename", category_id: subject.id, category: subject.name, name };
      }
      case "merge":
      case "to_subcategory": {
        const subject = find(change.category, "category", number);
        const into = find(change.into, "into", number);
        if (into.id === subject.id) throw fail("a category cannot go into itself.");
        if (into.type !== subject.type) throw fail(`${subject.name} and ${into.name} are of different types (expense and income).`);
        claim(subject);
        send(into);
        const result: Record<string, unknown> = {
          action: change.action, category_id: subject.id, category: subject.name, into_id: into.id, into: into.name,
          records: records(subject.id), budget_lost: BUDGETS.some((b) => b.categoryId === subject.id),
        };
        if (change.action === "to_subcategory") result.subcategory = String(change.name ?? "").trim() || subject.name;
        return result;
      }
      case "delete": {
        const subject = find(change.category, "category", number);
        const count = records(subject.id);
        if (count > 0) throw fail(`${subject.name} has ${count} records: it cannot be deleted. Use merge, which keeps them.`);
        if (RECURRING.some((r) => r.categoryId === subject.id)) throw fail(`a subscription or a regular payment uses ${subject.name}: use merge instead.`);
        claim(subject);
        return { action: "delete", category_id: subject.id, category: subject.name, budget_lost: BUDGETS.some((b) => b.categoryId === subject.id) };
      }
      case "move_merchant": {
        const merchant = String(change.merchant ?? "").trim();
        const needle = merchant.toLowerCase();
        if (needle.length < 2) throw fail("move_merchant needs merchant, at least two characters of its name.");
        if (movedMerchants[needle]) throw fail(`change ${movedMerchants[needle]} moves ${merchant} already.`);
        const target = find(change.into, "into", number);
        send(target);
        const special = new Set(ACCOUNTS.filter((a) => a.kind !== "regular").map((a) => a.id));
        const found = TRANSACTIONS.filter(
          (t) => t.type === target.type && t.categoryId !== target.id && t.date <= TODAY && !special.has(t.accountId) && t.merchant.toLowerCase().includes(needle),
        );
        if (found.length === 0) throw fail(`no ${target.type} record of ${merchant} sits outside ${target.name}. Check the name in get_category_audit's top_merchants.`);
        moved += found.length;
        if (moved > 50) throw fail(`the merchants of this card move ${moved} records: at most 50 on one card. Keep the merchants with the most records, or propose the rest later.`);
        movedMerchants[needle] = number;
        return {
          action: "move_merchant", merchant, into_id: target.id, into: target.name, records: found.length,
          from_categories: [...new Set(found.map((t) => categoryName(t.categoryId)))].sort(),
        };
      }
      case "add_subcategory": {
        const subject = find(change.category, "category", number);
        const name = String(change.name ?? "").trim();
        if (!name || name.length > 40) throw fail("add_subcategory needs name, 1 to 40 characters.");
        const needles = needlesOf(change.merchants).map((m) => m.toLowerCase());
        if (needles.length === 0) throw fail("add_subcategory needs merchants: the names whose records get the subcategory.");
        const key = `${subject.id}|${name.toLowerCase()}`;
        if (subcategories[key]) throw fail(`change ${subcategories[key]} makes the same subcategory.`);
        for (const needle of needles) if (movedMerchants[needle]) throw fail(`change ${movedMerchants[needle]} takes ${needle} already.`);
        send(subject);
        const found = TRANSACTIONS.filter((t) => t.categoryId === subject.id && needles.some((n) => t.merchant.toLowerCase().includes(n)));
        if (found.length === 0) throw fail(`no record of ${subject.name} names those merchants. Use names from its top_merchants.`);
        subcategories[key] = number;
        for (const needle of needles) movedMerchants[needle] = number;
        return { action: "add_subcategory", category_id: subject.id, category: subject.name, subcategory: name, records: found.length };
      }
      case "new_category": {
        const name = String(change.name ?? "").trim();
        if (!name || name.length > 40) throw fail("new_category needs name, 1 to 40 characters.");
        const twin = CATEGORIES.find((c) => c.type === "expense" && c.name.toLowerCase() === name.toLowerCase());
        if (twin) throw fail(`a category called ${twin.name} exists (${twin.id}): move the merchants there with move_merchant.`);
        if (newNames[name.toLowerCase()]) throw fail(`change ${newNames[name.toLowerCase()]} gives the same name.`);
        const merchants = needlesOf(change.merchants);
        if (merchants.length === 0) throw fail("new_category needs merchants: the names whose records move into it.");
        const special = new Set(ACCOUNTS.filter((a) => a.kind !== "regular").map((a) => a.id));
        let count = 0;
        for (const merchant of merchants) {
          const needle = merchant.toLowerCase();
          if (movedMerchants[needle]) throw fail(`change ${movedMerchants[needle]} moves ${merchant} already.`);
          const found = TRANSACTIONS.filter(
            (t) => t.type === "expense" && t.date <= TODAY && !special.has(t.accountId) && t.merchant.toLowerCase().includes(needle),
          );
          if (found.length === 0) throw fail(`no expense record names ${merchant}. Use names from get_category_audit's top_merchants.`);
          movedMerchants[needle] = number;
          count += found.length;
        }
        moved += count;
        if (moved > 50) throw fail(`the merchants of this card move ${moved} records: at most 50 on one card. Keep the merchants with the most records, or propose the rest later.`);
        newNames[name.toLowerCase()] = number;
        return { action: "new_category", category: name, icon: String(change.icon ?? "square.grid.2x2"), merchants, records: count };
      }
      default:
        throw fail(`unknown action ${String(change.action)}. Use rename, merge, to_subcategory, delete, move_merchant, add_subcategory or new_category.`);
    }
  });
  const ordered = out.map((change, offset) => ({ change, offset }))
    .sort((a, b) => stage[String(a.change.action)]! - stage[String(b.change.action)]! || a.offset - b.offset)
    .map(({ change }, index) => ({ number: index + 1, ...change }));
  return { draft_id: `draft_${++draftSeq}`, changes: ordered, saved: false };
}

// As FinanceToolkit+Categories does.
function draftCategoryChange(input: Input) {
  const find = (raw: string, field: string) => {
    const reference = raw.trim().toLowerCase();
    const found = CATEGORIES.find((c) => c.id === reference) ?? CATEGORIES.find((c) => c.name.toLowerCase() === reference);
    if (!found) throw new ToolInputError(`Unknown category ${raw} in ${field}. Use a category id from <app_context>.`);
    return found;
  };
  const subject = find(str(input, "category", true) ?? "", "category");
  const name = (str(input, "name") ?? "").trim();
  const target = (str(input, "merge_into") ?? "").trim();
  const actions = [name !== "", target !== "", input.delete === true].filter(Boolean).length;
  if (actions !== 1) throw new ToolInputError("Give exactly one of name (rename), merge_into (fold into another category) or delete true.");
  const records = TRANSACTIONS.filter((t) => t.categoryId === subject.id).length;
  const budgetLost = BUDGETS.some((b) => b.categoryId === subject.id);
  const base = { draft_id: "", category_id: subject.id, category: subject.name, records, saved: false };
  if (name) {
    if (name.length > 40) throw new ToolInputError("name must be 40 characters or fewer.");
    if (name === subject.name) throw new ToolInputError("Nothing changes: the category is already called that.");
    const twin = CATEGORIES.find((c) => c.id !== subject.id && c.type === subject.type && c.name.toLowerCase() === name.toLowerCase());
    if (twin) throw new ToolInputError(`A category called ${twin.name} exists (${twin.id}). To join them use merge_into.`);
    return { ...base, draft_id: `draft_${++draftSeq}`, action: "rename", name };
  }
  if (target) {
    const into = find(target, "merge_into");
    if (into.id === subject.id) throw new ToolInputError("A category cannot be merged into itself.");
    if (into.type !== subject.type) throw new ToolInputError(`${subject.name} and ${into.name} are of different types (expense and income): they cannot be merged.`);
    return { ...base, draft_id: `draft_${++draftSeq}`, action: "merge", into_id: into.id, into: into.name, budget_lost: budgetLost };
  }
  if (records > 0) throw new ToolInputError(`${subject.name} has ${records} records: it cannot be deleted here. Fold it into another category with merge_into, which keeps the records.`);
  return { ...base, draft_id: `draft_${++draftSeq}`, action: "delete", budget_lost: budgetLost };
}

// As FinanceToolkit+Review does, on the fixture: the three latest expenses on Kaspi Gold are
// payments Apple Pay recorded with a guessed category.
function reviewQueue() {
  return TRANSACTIONS.filter((t) => t.type === "expense" && t.accountId === "acc_kaspi" && t.date <= TODAY)
    .sort((a, b) => b.date.localeCompare(a.date) || a.id.localeCompare(b.id))
    .slice(0, 3);
}

function getReviewQueue() {
  const queue = reviewQueue();
  return {
    payments: queue.map((t) => ({
      transaction_id: t.id, date: t.date, type: t.type, merchant: t.merchant, amount: t.amount, currency: t.currency,
      category: categoryName(t.categoryId), account: accountName(t.accountId), guessed: ["category"],
    })),
    total: queue.length,
    questions_on_screen: 0,
  };
}

function draftReviewConfirm(input: Input) {
  const queue = reviewQueue();
  const ids = Array.isArray(input.transaction_ids) ? (input.transaction_ids as unknown[]).map(String) : [];
  const chosen = input.all === true ? queue : queue.filter((t) => ids.includes(t.id));
  if (input.all !== true && ids.length === 0) throw new ToolInputError("Give transaction_ids from get_review_queue, or all true.");
  if (chosen.length === 0) throw new ToolInputError("None of these payments is on review. Read get_review_queue again.");
  const skipped = ids.filter((id) => !queue.some((t) => t.id === id)).map((id) => ({ transaction_id: id, reason: "Not on review." }));
  return { draft_id: `draft_${++draftSeq}`, count: chosen.length, left_on_review: queue.length - chosen.length, skipped, saved: false };
}

// As FinanceToolkit+Accounts does: the terms of the loan and the deposit of the fixture.
function getLoans() {
  const account = ACCOUNTS.find((a) => a.id === LOAN_TERMS.accountId)!;
  const remaining = Math.abs(round(balanceOf(account.id)));
  return {
    loans: [{
      id: account.id, name: account.name, bank: "Halyk", currency: account.currency, remaining, original: 1_200_000,
      rate_percent: LOAN_TERMS.ratePercent, monthly_payment: LOAN_TERMS.monthlyPayment, payment_day: 15, term_months: 24,
      payments_made: 3, payments_left: 21, start_date: "2026-07-15", end_date: "2028-07-15", last_payment_date: "2026-10-15", interest_paid: 62_400,
    }],
  };
}

function getDeposits() {
  const account = ACCOUNTS.find((a) => a.kind === "deposit")!;
  return {
    deposits: [{
      id: account.id, name: account.name, bank: "Halyk", currency: account.currency, balance: round(balanceOf(account.id)),
      rate_percent: 14, capitalization: true, interest_posting_day: 1, accrued_interest: 9_850, start_date: "2026-01-10",
    }],
  };
}

function draftRecategorize(input: Input) {
  const needle = (str(input, "merchant", true) ?? "").trim().toLowerCase();
  if (needle.length < 2) throw new ToolInputError("merchant must be at least two characters of the merchant's name.");
  const reference = (str(input, "category", true) ?? "").trim();
  const target = CATEGORIES.find((c) => c.id === reference || c.name.toLowerCase() === reference.toLowerCase());
  if (!target) throw new ToolInputError(`Unknown category ${reference}. Use a category id from <app_context>.`);
  const from = dateArg(input, "from") ?? "0000-00-00";
  const to = dateArg(input, "to") ?? TODAY;
  const special = new Set(ACCOUNTS.filter((a) => a.kind !== "regular").map((a) => a.id));
  const found = TRANSACTIONS.filter(
    (t) => t.type === target.type && t.categoryId !== target.id && t.date >= from && t.date <= to && !special.has(t.accountId) && t.merchant.toLowerCase().includes(needle),
  );
  if (found.length === 0) throw new ToolInputError(`No ${target.type} records with ${needle} outside ${target.name} in that period. Check the merchant's spelling with search_transactions.`);
  if (found.length > 50) throw new ToolInputError(`${found.length} records match: at most 50 in one draft. Narrow the period with from and to (for example one month at a time).`);
  return {
    draft_id: `draft_${++draftSeq}`,
    count: found.length,
    category_id: target.id,
    category: target.name,
    from_categories: [...new Set(found.map((t) => categoryName(t.categoryId)))].sort(),
    first: recordSummary(found[0]!),
    saved: false,
  };
}

// As FinanceToolkit.draftRecurring does: a category is required (a subscription takes an
// expense one), next_date is today or later and within a year.
function draftRecurring(input: Input) {
  const kind = str(input, "kind", true);
  if (kind !== "subscription" && kind !== "regular") throw new ToolInputError("kind must be subscription or regular.");
  const name = (str(input, "name", true) ?? "").trim();
  if (!name) throw new ToolInputError("name is required.");
  const amount = optionalNumber(input, "amount");
  if (amount === undefined || amount <= 0) throw new ToolInputError("amount must be positive.");
  const frequency = str(input, "frequency", true)!;
  if (!["daily", "weekly", "monthly", "quarterly", "yearly"].includes(frequency)) throw new ToolInputError("frequency must be daily, weekly, monthly, quarterly or yearly.");
  const next = dateArg(input, "next_date", true)!;
  if (next < TODAY) throw new ToolInputError("next_date cannot be in the past.");
  if (daysBetween(TODAY, next) > 366) throw new ToolInputError("next_date must be within a year.");
  const reference = str(input, "category");
  if (!reference) throw new ToolInputError("Give a category id or name from <app_context>.");
  const candidates = CATEGORIES.filter((c) => kind === "regular" || c.type === "expense");
  const category = candidates.find((c) => c.id === reference) ?? candidates.find((c) => c.name.toLowerCase() === reference.toLowerCase());
  if (!category) throw new ToolInputError(`Unknown category ${reference}. Use a category id from <app_context>.`);
  const accountId = resolveAccount(input.account as string | null);
  return {
    draft_id: `draft_${++draftSeq}`,
    kind,
    name,
    amount: round(amount),
    currency: str(input, "currency")?.toUpperCase() || (ACCOUNTS.find((a) => a.id === accountId)?.currency ?? BASE_CURRENCY),
    frequency,
    next_date: next,
    category_id: category.id,
    category: category.name,
    account_id: accountId,
    account: accountName(accountId),
    guessed: input.account ? [] : ["account"],
    saved: false,
  };
}

function optionalNumber(input: Input, key: string): number | undefined {
  const value = input[key];
  if (value === undefined || value === null) return undefined;
  if (typeof value !== "number" || !Number.isFinite(value)) throw new ToolInputError(`${key} must be a number`);
  return value;
}

function planJSON(plan: LoanPlan) {
  return {
    principal: round(plan.principal),
    rate_percent: plan.ratePercent,
    monthly_payment: round(plan.monthlyPayment),
    months_left: plan.monthsLeft,
    total_interest: round(plan.totalInterest),
    total_paid: round(plan.principal + plan.totalInterest),
  };
}

// As FinanceToolkit.simulateLoan does.
function simulateLoan(input: Input) {
  const n = (key: string) => optionalNumber(input, key);
  for (const key of ["rate_percent", "new_rate_percent"]) {
    const v = n(key);
    if (v !== undefined && (v < 0 || v > 100)) throw new ToolInputError(`${key} must be from 0 to 100.`);
  }
  for (const key of ["months_left", "new_months"]) {
    const v = n(key);
    if (v !== undefined && (v < 1 || v > 600 || !Number.isInteger(v))) throw new ToolInputError(`${key} must be from 1 to 600.`);
  }
  for (const key of ["principal", "fees", "extra_monthly", "one_off"]) {
    const v = n(key);
    if (v !== undefined && v < 0) throw new ToolInputError(`${key} cannot be negative.`);
  }
  try {
    const accountId = str(input, "account_id");
    let current: LoanPlan;
    let name: string | null = null;
    if (accountId) {
      const account = ACCOUNTS.find((a) => a.id === accountId);
      if (!account) throw new ToolInputError(`Unknown account ${accountId}.`);
      if (account.kind !== "loan" || account.id !== LOAN_TERMS.accountId) throw new ToolInputError(`Account ${accountId} is not a loan.`);
      name = account.name;
      current = loanPlan(-balanceOf(account.id), LOAN_TERMS.ratePercent, LOAN_TERMS.monthlyPayment, null);
    } else {
      const principal = n("principal");
      const rate = n("rate_percent");
      const months = n("months_left");
      if (!principal || principal <= 0 || rate === undefined || months === undefined) {
        throw new ToolInputError("Give account_id of a loan, or principal, rate_percent and months_left.");
      }
      current = loanPlan(principal, rate, null, months);
    }
    const scenario: LoanScenario = {
      newRatePercent: n("new_rate_percent"),
      newMonths: n("new_months"),
      fees: n("fees") ?? 0,
      extraMonthly: n("extra_monthly") ?? 0,
      oneOff: n("one_off") ?? 0,
      oneOffReducesPayment: str(input, "one_off_mode") === "reduce_payment",
    };
    const base = { currency: BASE_CURRENCY, loan: name, account_id: accountId ?? null, current: planJSON(current), scenario: null };
    const empty = scenario.newRatePercent === undefined && scenario.newMonths === undefined && !scenario.fees && !scenario.extraMonthly && !scenario.oneOff;
    if (empty) return base;
    const after = applyScenario(scenario, current);
    return {
      ...base,
      scenario: { ...planJSON(after), fees: round(scenario.fees) },
      interest_saved: round(current.totalInterest - after.totalInterest - scenario.fees),
      monthly_payment_change: round(after.monthlyPayment - current.monthlyPayment),
      months_saved: current.monthsLeft - after.monthsLeft,
      break_even_months: breakEvenMonths(scenario.fees, current, after),
    };
  } catch (error) {
    if (error instanceof PlanningError) throw new ToolInputError(error.message);
    throw error;
  }
}

// As FinanceToolkit.projectSavings does.
function projectSavings(input: Input) {
  const monthly = optionalNumber(input, "monthly");
  const years = optionalNumber(input, "years");
  const annual = optionalNumber(input, "annual_return_percent");
  if (monthly === undefined || years === undefined || annual === undefined) throw new ToolInputError("monthly, years and annual_return_percent are required");
  const start = optionalNumber(input, "start") ?? 0;
  const inflation = optionalNumber(input, "inflation_percent") ?? null;
  if (!Number.isInteger(years) || years < 1 || years > 50) throw new ToolInputError("years must be from 1 to 50.");
  if (annual < -50 || annual > 50) throw new ToolInputError("annual_return_percent must be from -50 to 50.");
  if (inflation !== null && (inflation < -20 || inflation > 100)) throw new ToolInputError("inflation_percent must be from -20 to 100.");
  if (monthly < 0 || start < 0 || monthly + start <= 0) throw new ToolInputError("monthly and start cannot be negative, and one of them must be above zero.");
  const result = growSavings(start, monthly, annual, years, inflation);
  const [y, m] = [Number(TODAY.slice(0, 4)), TODAY.slice(5, 7)];
  return {
    currency: (str(input, "currency") || BASE_CURRENCY).toUpperCase(),
    years,
    monthly,
    start,
    annual_return_percent: annual,
    inflation_percent: inflation,
    final_amount: round(result.finalAmount),
    contributed: round(result.contributed),
    growth: round(result.finalAmount - result.contributed),
    final_amount_real: result.finalAmountReal === null ? null : round(result.finalAmountReal),
    series: result.years.map((row) => ({ key: `${y + row.year}-${m}`, total: round(row.total), contributed: round(row.contributed) })),
  };
}

// As FinanceToolkit.draftFact does: one short line, a fact id that exists, no text only to
// forget, not remembered already. Both locales' facts share their ids.
function draftFact(input: Input) {
  const replaces = str(input, "replaces") || null;
  const raw = input.text;
  if (raw !== null && raw !== undefined && typeof raw !== "string") throw new ToolInputError("text must be a string or null");
  const text = typeof raw === "string" ? raw.split(/\r?\n/).map((l) => l.trim()).filter(Boolean).join(" ") : "";
  const all = [...FACTS.ru, ...FACTS.en];
  const previous = replaces ? all.find((f) => f.id === replaces) : undefined;
  if (replaces && !previous) throw new ToolInputError(`There is no fact ${replaces}. Use a fact id from <app_context>.`);
  if (!text) {
    if (!previous) throw new ToolInputError("Give the fact's text, or replaces with the id of the fact to forget.");
    return { draft_id: `draft_${++draftSeq}`, action: "forget", text: null, replaces, previous_text: previous.text, saved: false };
  }
  if (text.length > 200) throw new ToolInputError("Keep a fact under 200 characters: one short sentence.");
  const same = all.find((f) => f.text.toLowerCase() === text.toLowerCase() && f.id !== replaces);
  if (same) throw new ToolInputError(`This is remembered already as ${same.id}.`);
  return { draft_id: `draft_${++draftSeq}`, action: previous ? "change" : "remember", text, replaces, previous_text: previous?.text ?? null, saved: false };
}

// Goals and debts, as FinanceToolkit+Plans.swift does: GoalProgress's months (the current one
// counted, at least 1), a goal with an account follows its balance, new debts need Pro (the
// eval's user has it).
function monthsLeft(deadline: string): number | null {
  if (deadline < TODAY) return null;
  const parts = (date: string) => date.split("-").map(Number) as [number, number, number];
  const [ty, tm, td] = parts(TODAY);
  const [dy, dm, dd] = parts(deadline);
  let months = (dy - ty) * 12 + (dm - tm);
  let days = dd - td;
  if (days < 0) {
    months -= 1;
    days = 1;
  }
  return Math.max(1, months + (days > 0 ? 1 : 0));
}

const goalSaved = (g: (typeof GOALS)[number]) => (g.accountId ? Math.max(0, balanceOf(g.accountId)) : g.contributed);

function goalStatus(g: (typeof GOALS)[number], extra = 0) {
  const saved = goalSaved(g) + extra;
  const reached = saved >= g.target;
  const left = reached ? 0 : g.target - saved;
  const months = g.deadline && !reached ? monthsLeft(g.deadline) : null;
  return { saved, left, reached, months, monthly: months ? round(left / months) : null, overdue: !!g.deadline && !reached && months === null };
}

function draftSubscriptionState(input: Input) {
  const action = str(input, "action", true);
  if (action !== "pause" && action !== "resume") throw new ToolInputError("action must be pause or resume.");
  const reference = (str(input, "subscription", true) ?? "").trim().toLowerCase();
  const series = RECURRING.find((r) => r.kind === "subscription" && (r.id === reference || r.name.toLowerCase() === reference));
  if (!series) throw new ToolInputError(`Unknown subscription ${reference}. Use an id from list_recurring.`);
  if (action === "resume" && series.active) throw new ToolInputError(`${series.name} is not paused.`);
  if (action === "pause" && !series.active) throw new ToolInputError(`${series.name} is already paused.`);
  return { draft_id: `draft_${++draftSeq}`, subscription_id: series.id, name: series.name, action, saved: false };
}

// As FinanceToolkit+PlanChanges does.
function draftGoalChange(input: Input) {
  const reference = (str(input, "goal", true) ?? "").trim().toLowerCase();
  const goal = GOALS.find((g) => g.id === reference || g.name.ru.toLowerCase() === reference || g.name.en.toLowerCase() === reference);
  if (!goal) throw new ToolInputError(`Unknown goal ${reference}. Use a goal id from <app_context>.`);
  const after = { ...goal };
  const target = optionalNumber(input, "target");
  if (target !== undefined) {
    if (!(target > 0)) throw new ToolInputError("target must be positive.");
    after.target = target;
  }
  const deadline = dateArg(input, "deadline");
  if (deadline) {
    if (deadline < TODAY) throw new ToolInputError("deadline cannot be in the past.");
    after.deadline = deadline;
  }
  const name = str(input, "name")?.trim();
  const newName = name && name !== goal.name[caseLocale] ? name : null;
  if (after.target === goal.target && after.deadline === goal.deadline && !newName) {
    throw new ToolInputError("Nothing changes: give a new name, target or deadline.");
  }
  const status = goalStatus(after);
  const summary = (g: typeof goal, n: string) => ({ name: n, target: g.target, deadline: g.deadline });
  return {
    draft_id: `draft_${++draftSeq}`,
    goal_id: goal.id,
    currency: goal.currency,
    before: summary(goal, goal.name[caseLocale]),
    after: summary(after, newName ?? goal.name[caseLocale]),
    left: round(status.left),
    monthly: status.monthly,
    saved: false,
  };
}

function draftDebtChange(input: Input) {
  const reference = (str(input, "debt", true) ?? "").trim().toLowerCase();
  const debt = DEBTS.find((d) => d.id === reference || d.person.ru.toLowerCase() === reference || d.person.en.toLowerCase() === reference);
  if (!debt) throw new ToolInputError(`No open debt ${reference}. Use a debt id from <app_context>.`);
  const due = dateArg(input, "due_date");
  if (due && due < TODAY) throw new ToolInputError("due_date cannot be in the past.");
  const settle = input.settle === true;
  const note = str(input, "note")?.trim();
  if (!due && !settle && !note) throw new ToolInputError("Nothing changes: give a new due_date or note, or settle true.");
  const left = debt.amount - debt.repaid;
  return {
    draft_id: `draft_${++draftSeq}`,
    debt_id: debt.id,
    person: debt.person[caseLocale],
    currency: debt.currency,
    before: { due_date: debt.dueDate, note: null, settled: false, left },
    after: { due_date: due ?? debt.dueDate, note: note ?? null, settled: settle, left },
    saved: false,
  };
}

function getGoals() {
  const goals = GOALS.map((g) => {
    const s = goalStatus(g);
    return {
      id: g.id,
      name: g.name[caseLocale],
      currency: g.currency,
      target: g.target,
      saved: round(s.saved),
      left: round(s.left),
      percent: Math.round(Math.min(1, s.saved / g.target) * 100),
      reached: s.reached,
      deadline: g.deadline,
      months_left: s.months,
      monthly: s.monthly,
      overdue: s.overdue,
      account_id: g.accountId,
      account: g.accountId ? accountName(g.accountId) : null,
    };
  });
  return { goals, total_saved: round(GOALS.reduce((n, g) => n + toBase(goalSaved(g), g.currency), 0)), currency: BASE_CURRENCY };
}

function getDebts() {
  const debts = DEBTS.map((d) => ({
    id: d.id,
    direction: d.direction,
    person: d.person[caseLocale],
    currency: d.currency,
    amount: d.amount,
    repaid: d.repaid,
    remaining: d.amount - d.repaid,
    date: d.date,
    due_date: d.dueDate,
    overdue: !!d.dueDate && d.dueDate < TODAY,
    settled: false,
    settled_on: null,
    note: null,
  }));
  const total = (direction: string) => DEBTS.filter((d) => d.direction === direction).reduce((n, d) => n + toBase(d.amount - d.repaid, d.currency), 0);
  return { debts, owed_to_me: total("owed_to_me"), i_owe: total("i_owe"), currency: BASE_CURRENCY };
}

function positive(input: Input, key: string): number {
  const value = input[key];
  if (typeof value !== "number" || !(value > 0)) throw new ToolInputError(`${key} must be positive.`);
  return value;
}

function pastOrToday(input: Input, key: string): string {
  const date = dateArg(input, key) ?? TODAY;
  if (date > TODAY) throw new ToolInputError(`${key} cannot be in the future.`);
  return date;
}

function draftGoal(input: Input) {
  const name = (str(input, "name", true) ?? "").trim();
  if (!name) throw new ToolInputError("name is required.");
  const target = positive(input, "target");
  const deadline = dateArg(input, "deadline") ?? null;
  if (deadline && deadline < TODAY) throw new ToolInputError("deadline cannot be in the past.");
  const accountRef = str(input, "account");
  const account = accountRef ? ACCOUNTS.find((a) => (a.id === accountRef || a.name.toLowerCase() === accountRef.toLowerCase()) && a.kind !== "loan") : undefined;
  if (accountRef && !account) throw new ToolInputError(`Unknown account ${accountRef}. Use an account id from <app_context> (not a loan).`);
  const already = typeof input.already_saved === "number" ? input.already_saved : 0;
  if (already < 0) throw new ToolInputError("already_saved cannot be negative.");
  if (account && already > 0) throw new ToolInputError("already_saved is for a goal without an account: a goal with an account follows its balance.");
  const currency = str(input, "currency")?.toUpperCase() || account?.currency || BASE_CURRENCY;
  const saved = account ? Math.max(0, balanceOf(account.id)) : already;
  const left = Math.max(0, target - saved);
  const months = deadline && saved < target ? monthsLeft(deadline) : null;
  return {
    draft_id: `draft_${++draftSeq}`,
    name,
    target,
    currency,
    deadline,
    account_id: account?.id ?? null,
    account: account?.name ?? null,
    saved_amount: round(saved),
    left: round(left),
    months_left: months,
    monthly: months ? round(left / months) : null,
    saved: false,
  };
}

function draftGoalContribution(input: Input) {
  const ref = str(input, "goal", true) ?? "";
  const goal = GOALS.find((g) => g.id === ref || g.name.ru.toLowerCase() === ref.toLowerCase() || g.name.en.toLowerCase() === ref.toLowerCase());
  if (!goal) throw new ToolInputError(`Unknown goal ${ref}. Use a goal id from <app_context>.`);
  if (goal.accountId) {
    throw new ToolInputError(`The goal ${goal.name[caseLocale]} follows the balance of the account ${accountName(goal.accountId)}. Money towards it is a transfer to that account: use draft_transactions with type transfer.`);
  }
  const amount = positive(input, "amount");
  const date = pastOrToday(input, "date");
  const after = goalStatus(goal, amount);
  return {
    draft_id: `draft_${++draftSeq}`,
    goal_id: goal.id,
    goal: goal.name[caseLocale],
    amount,
    currency: goal.currency,
    date,
    saved_amount_after: round(after.saved),
    left_after: round(after.left),
    reaches_target: after.reached,
    saved: false,
  };
}

function draftDebt(input: Input) {
  const direction = str(input, "direction", true);
  if (direction !== "owed_to_me" && direction !== "i_owe") throw new ToolInputError("direction must be owed_to_me or i_owe.");
  const person = (str(input, "person", true) ?? "").trim();
  if (!person) throw new ToolInputError("person is required.");
  const amount = positive(input, "amount");
  const date = pastOrToday(input, "date");
  const due = dateArg(input, "due_date") ?? null;
  if (due && due < date) throw new ToolInputError("due_date cannot be before date.");
  return {
    draft_id: `draft_${++draftSeq}`,
    direction,
    person,
    amount,
    currency: str(input, "currency")?.toUpperCase() || BASE_CURRENCY,
    date,
    due_date: due,
    note: str(input, "note") ?? null,
    saved: false,
  };
}

function draftDebtRepayment(input: Input) {
  const ref = (str(input, "debt", true) ?? "").trim();
  const debt =
    DEBTS.find((d) => d.id === ref) ??
    DEBTS.find((d) => d.person.ru.toLowerCase() === ref.toLowerCase() || d.person.en.toLowerCase() === ref.toLowerCase());
  if (!debt) throw new ToolInputError(`No open debt ${ref}. Use a debt id from <app_context>.`);
  const remaining = debt.amount - debt.repaid;
  const amount = input.amount === null || input.amount === undefined ? remaining : positive(input, "amount");
  if (amount > remaining + 0.005) throw new ToolInputError(`That is more than what is left on this debt (${remaining} ${debt.currency}).`);
  return {
    draft_id: `draft_${++draftSeq}`,
    debt_id: debt.id,
    person: debt.person[caseLocale],
    direction: debt.direction,
    amount,
    currency: debt.currency,
    date: pastOrToday(input, "date"),
    remaining_after: round(remaining - amount),
    settles: remaining - amount < 0.005,
    saved: false,
  };
}

// Assets and net worth, as FinanceToolkit+Assets.swift does: AssetValuationMath's gain, growth a
// year (once a year has passed, over 365.25-day years), out of date after six months for homes
// and cars, a year for the rest; NetWorthCalculator's lines. New assets need Pro (the eval's
// user has it); a valuation from an area is multiplied here, never by the model.
const pct = (n: number) => Math.round(n * 10) / 10;

function monthsBefore(date: string, months: number): string {
  const [y, m, d] = date.split("-").map(Number) as [number, number, number];
  const total = y * 12 + (m - 1) - months;
  return `${Math.floor(total / 12)}-${String((total % 12) + 1).padStart(2, "0")}-${String(d).padStart(2, "0")}`;
}

function assetRow(a: (typeof ASSETS)[number]) {
  const gain = a.purchasePrice === null ? null : a.value - a.purchasePrice;
  const years = a.purchaseDate ? daysBetween(a.purchaseDate, TODAY) / 365.25 : 0;
  const growth = a.purchasePrice && years >= 1 ? (Math.pow(a.value / a.purchasePrice, 1 / years) - 1) * 100 : null;
  const outOfDate = a.valuedOn < monthsBefore(TODAY, a.kind === "other" ? 12 : 6);
  return {
    id: a.id,
    name: a.name[caseLocale],
    kind: a.kind,
    currency: a.currency,
    value: a.value,
    value_base: round(toBase(a.value, a.currency)),
    valued_on: a.valuedOn,
    is_estimate: false,
    out_of_date: outOfDate,
    purchase_price: a.purchasePrice,
    purchase_date: a.purchaseDate,
    gain,
    gain_percent: gain !== null && a.purchasePrice ? pct((gain / a.purchasePrice) * 100) : null,
    annual_growth_percent: growth === null ? null : pct(growth),
    depreciation_percent_a_year: null,
    value_in_3_years: null,
    share_percent: Math.round(a.share * 100),
    owned_value: round(a.value * a.share),
    owned_value_base: round(toBase(a.value * a.share, a.currency)),
    loan_left: null,
    own_money_in_it: null,
    rent_last_12_months: a.rentYear,
    upkeep_last_12_months: a.upkeepYear,
    rental_yield_percent: a.rentYear === null ? null : pct(((a.rentYear - (a.upkeepYear ?? 0)) / a.value) * 100),
    full_result: gain !== null && (a.rentTotal !== null || a.upkeepTotal !== null) ? gain + (a.rentTotal ?? 0) - (a.upkeepTotal ?? 0) : null,
    counted_in_net_worth: true,
    sold: false,
    sold_on: null,
    characteristics: Object.keys(a.characteristics).length ? a.characteristics : null,
    missing_for_estimate: requiredFor(a.kind).filter((group) => !group.some((key) => a.characteristics[key] !== undefined)).map((group) => group.join(" or ")),
  };
}

/** What an estimate cannot go without (AssetAttributes.Field.required on the phone). */
function requiredFor(kind: string): string[][] {
  switch (kind) {
    case "apartment":
    case "commercial":
      return [["city"], ["area_m2"]];
    case "house":
      return [["city", "region"], ["area_m2"]];
    case "land":
      return [["city", "region"], ["land_ares"]];
    case "vehicle":
      return [["make"], ["model"], ["year"]];
    default:
      return [["description"]];
  }
}

function getAssets() {
  const assets = ASSETS.map(assetRow);
  const gain = ASSETS.reduce((n, a) => (a.purchasePrice === null ? n : n + toBase((a.value - a.purchasePrice) * a.share, a.currency)), 0);
  return {
    assets,
    total_base: round(assets.reduce((n, a) => n + a.owned_value_base, 0)),
    gain_base: round(gain),
    currency: BASE_CURRENCY,
    missing_rates: [],
  };
}

const NET_WORTH_LABELS: Record<"ru" | "en", Record<string, string>> = {
  ru: { money: "Деньги на счетах", assets: "Активы", owed_to_me: "Вам должны", loans: "Кредиты", i_owe: "Ваши долги" },
  en: { money: "Money on accounts", assets: "Assets", owed_to_me: "Owed to you", loans: "Loans", i_owe: "Your debts" },
};

function getNetWorth() {
  const accounts = getAccounts().accounts;
  const money = round(accounts.filter((a) => a.kind !== "loan").reduce((n, a) => n + a.balance_base, 0));
  const loans = round(-accounts.filter((a) => a.kind === "loan").reduce((n, a) => n + a.balance_base, 0));
  const assets = round(ASSETS.reduce((n, a) => n + toBase(a.value * a.share, a.currency), 0));
  const left = (direction: string) => round(DEBTS.filter((d) => d.direction === direction).reduce((n, d) => n + toBase(d.amount - d.repaid, d.currency), 0));
  const owedToMe = left("owed_to_me");
  const iOwe = left("i_owe");
  const parts: [string, number][] = [["money", money], ["assets", assets], ["owed_to_me", owedToMe], ["loans", loans], ["i_owe", iOwe]];
  const subtracted = new Set(["loans", "i_owe"]);
  const lines = parts
    .filter(([key, total]) => key === "money" || total > 0)
    .map(([key, total]) => ({ key, label: NET_WORTH_LABELS[caseLocale][key] ?? key, total, subtracted: subtracted.has(key) }));
  return {
    currency: BASE_CURRENCY,
    net_worth: round(money + assets + owedToMe - loans - iOwe),
    money,
    assets,
    owed_to_me: owedToMe,
    loans,
    i_owe: iOwe,
    lines,
    history: [],
    history_note: "The months are not computed yet. Show the lines, not a chart.",
    missing_rates: [],
  };
}

const ASSET_KINDS = ["apartment", "house", "land", "commercial", "vehicle", "other"];

function draftAsset(input: Input) {
  const name = (str(input, "name", true) ?? "").trim();
  if (!name) throw new ToolInputError("name is required.");
  const kind = str(input, "kind", true)!;
  if (!ASSET_KINDS.includes(kind)) throw new ToolInputError(`kind must be one of ${ASSET_KINDS.join(", ")}.`);
  const price = input.purchase_price === null || input.purchase_price === undefined ? null : positive(input, "purchase_price");
  const value = input.value === null || input.value === undefined ? null : positive(input, "value");
  if (price === null && value === null) {
    throw new ToolInputError("Give value (what it is worth now) or purchase_price, or both. If the user said neither, ask them in one sentence instead of drafting.");
  }
  const date = dateArg(input, "purchase_date") ?? null;
  if (date && price === null) throw new ToolInputError("purchase_date goes with purchase_price.");
  if (date && date > TODAY) throw new ToolInputError("purchase_date cannot be in the future.");
  const share = typeof input.share_percent === "number" ? input.share_percent : 100;
  if (!(share > 0 && share <= 100)) throw new ToolInputError("share_percent must be above 0 and at most 100.");
  const loanRef = str(input, "loan_account");
  const loan = loanRef ? ACCOUNTS.find((a) => a.kind === "loan" && (a.id === loanRef || a.name.toLowerCase() === loanRef.toLowerCase())) : undefined;
  if (loanRef && !loan) throw new ToolInputError(`Unknown loan account ${loanRef}. Use a loan account id from <app_context>.`);
  const now = value ?? price!;
  const gain = price === null ? null : now - price;
  const years = date ? daysBetween(date, TODAY) / 365.25 : 0;
  return {
    draft_id: `draft_${++draftSeq}`,
    name,
    kind,
    currency: str(input, "currency")?.toUpperCase() || BASE_CURRENCY,
    value: now,
    purchase_price: price,
    purchase_date: date,
    gain,
    gain_percent: gain !== null && price ? pct((gain / price) * 100) : null,
    annual_growth_percent: price && years >= 1 ? pct((Math.pow(now / price, 1 / years) - 1) * 100) : null,
    share_percent: Math.round(share),
    loan_account_id: loan?.id ?? null,
    saved: false,
  };
}

// estimate_asset_value as the phone answers it (FinanceToolkit+Assets.swift) after POST
// /v1/valuation: the fields each kind needs or the server's 400, then a fixed market answer.
function estimateAssetValue(input: Input) {
  const ref = (str(input, "asset", true) ?? "").trim();
  const asset = ASSETS.find((a) => a.id === ref);
  if (!asset) throw new ToolInputError(`Unknown asset ${ref}. Use an asset id from <app_context>.`);
  // As the phone: the saved characteristics, with what the model gave over them.
  const merged: Record<string, unknown> = { ...asset.characteristics };
  for (const [key, value] of Object.entries(input)) if (key !== "asset" && value !== null && value !== undefined) merged[key] = value;
  const missing = requiredFor(asset.kind).filter((group) => !group.some((key) => merged[key] !== undefined));
  if (missing.length) {
    const names = missing.map((group) => group.join(" or ")).join(", ");
    throw new ToolInputError(`To estimate ${asset.name[caseLocale]} the search needs ${names}. Ask the user for it in one short question, then call estimate_asset_value again with it.`);
  }
  const market =
    asset.kind === "apartment"
      ? { value: 72_500_000, low: 67_800_000, high: 76_100_000, count: 14, accuracy: "medium", sites: ["krisha.kz", "olx.kz"] }
      : { value: 13_400_000, low: 12_700_000, high: 13_900_000, count: 9, accuracy: "medium", sites: ["kolesa.kz"] };
  return {
    status: "ok",
    asset_id: asset.id,
    name: asset.name[caseLocale],
    market_currency: "KZT",
    value: market.value,
    low: market.low,
    high: market.high,
    asset_currency: asset.currency,
    value_in_asset_currency: market.value,
    low_in_asset_currency: market.low,
    high_in_asset_currency: market.high,
    current_value: asset.value,
    change_percent: round(((market.value - asset.value) / asset.value) * 100),
    count: market.count,
    accuracy: market.accuracy,
    basis: asset.kind === "apartment" ? "per_unit" : "price",
    sites: market.sites,
    asking_prices: true,
    searched_at: `${TODAY}T10:00:00Z`,
    estimates_left: 29,
  };
}

function draftAssetValuation(input: Input) {
  const ref = (str(input, "asset", true) ?? "").trim();
  const asset = ASSETS.find((a) => a.id === ref || a.name.ru.toLowerCase() === ref.toLowerCase() || a.name.en.toLowerCase() === ref.toLowerCase());
  if (!asset) throw new ToolInputError(`Unknown asset ${ref}. Use an asset id from <app_context>.`);
  let value: number;
  let area: number | null = null;
  let unit: number | null = null;
  if (input.value !== null && input.value !== undefined) {
    value = round(positive(input, "value"));
  } else if (input.area !== null && input.area !== undefined && input.price_per_unit !== null && input.price_per_unit !== undefined) {
    area = positive(input, "area");
    unit = positive(input, "price_per_unit");
    value = round(area * unit);
  } else {
    throw new ToolInputError("Give value, or area and price_per_unit (for example square metres and the price of one in listings). If the user has not said, ask them.");
  }
  const change = value - asset.value;
  return {
    draft_id: `draft_${++draftSeq}`,
    asset_id: asset.id,
    name: asset.name[caseLocale],
    currency: asset.currency,
    value,
    area,
    price_per_unit: unit,
    date: pastOrToday(input, "date"),
    previous_value: asset.value,
    change: round(change),
    change_percent: pct((change / asset.value) * 100),
    gain_after: asset.purchasePrice === null ? null : round(value - asset.purchasePrice),
    note: str(input, "note") ?? null,
    saved: false,
  };
}

// The app's rates: tenge per unit (FinanceToolkit.convertCurrency over CurrencyRateStore).
const RATES: Record<string, number> = { KZT: 1, USD: USD_RATE };

function convertCurrency(input: Input) {
  const from = str(input, "from", true)!.toUpperCase();
  const to = (str(input, "to") ?? BASE_CURRENCY).toUpperCase();
  const amount = input.amount === null || input.amount === undefined ? 1 : Number(input.amount);
  if (!Number.isFinite(amount) || amount < 0) throw new ToolInputError("amount must be zero or more.");
  const fromRate = RATES[from];
  const toRate = RATES[to];
  if (fromRate === undefined || toRate === undefined) throw new ToolInputError(`The app has no exchange rate between ${from} and ${to}. Tell the user so.`);
  const rate = fromRate / toRate;
  return { currency: to, converted: round(amount * rate), rate: Math.round(rate * 1_000_000) / 1_000_000, from: { currency: from, amount: round(amount) }, rates_date: TODAY };
}

const HANDLERS: Record<string, (input: Input) => unknown> = {
  get_spending_summary: spendingSummary,
  compare_periods: comparePeriods,
  search_transactions: searchTransactions,
  get_accounts: getAccounts,
  get_budgets: getBudgets,
  list_recurring: listRecurring,
  get_insights: getInsights,
  forecast_balance: forecastBalance,
  simulate_loan: simulateLoan,
  project_savings: projectSavings,
  draft_transactions: draftTransactions,
  draft_budget: draftBudget,
  draft_transaction_edit: draftTransactionEdit,
  draft_transaction_delete: draftTransactionDelete,
  draft_recategorize: draftRecategorize,
  draft_subscription_state: draftSubscriptionState,
  draft_goal_change: draftGoalChange,
  draft_debt_change: draftDebtChange,
  find_recurring_candidates: findRecurringCandidates,
  get_review_queue: getReviewQueue,
  get_category_audit: getCategoryAudit,
  find_duplicates: findDuplicates,
  suggest_budgets: suggestBudgets,
  get_subscription_audit: getSubscriptionAudit,
  draft_category_change: draftCategoryChange,
  draft_subcategory: draftSubcategory,
  propose_changes: proposeChanges,
  draft_balance_correction: draftBalanceCorrection,
  draft_feedback: draftFeedback,
  draft_reminder: draftReminder,
  draft_spending_reminder: draftSpendingReminder,
  draft_account_change: draftAccountChange,
  get_merchants: getMerchants,
  get_cleanup_overview: getCleanupOverview,
  draft_merchant_rule: draftMerchantRule,
  draft_merchant_brand: draftMerchantBrand,
  draft_review_confirm: draftReviewConfirm,
  get_loans: getLoans,
  get_deposits: getDeposits,
  draft_recurring: draftRecurring,
  draft_fact: draftFact,
  get_goals: getGoals,
  get_debts: getDebts,
  draft_goal: draftGoal,
  draft_goal_contribution: draftGoalContribution,
  draft_debt: draftDebt,
  draft_debt_repayment: draftDebtRepayment,
  get_assets: getAssets,
  get_net_worth: getNetWorth,
  draft_asset: draftAsset,
  draft_asset_valuation: draftAssetValuation,
  estimate_asset_value: estimateAssetValue,
  convert_currency: convertCurrency,
};

export function executeTool(name: string, input: Input): unknown {
  const handler = HANDLERS[name];
  if (!handler) throw new ToolInputError(`unknown tool ${name}`);
  return handler(input ?? {});
}

// Direct access for ground truths in cases.
export const simulate = { spendingSummary, comparePeriods, getAccounts, getBudgets, listRecurring, forecastBalance, simulateLoan, projectSavings, getGoals, getDebts, getAssets, getNetWorth, convertCurrency };
