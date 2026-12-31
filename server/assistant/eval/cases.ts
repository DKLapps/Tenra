import type { Check } from "./grade";
import { simulate } from "./simulator";

export interface EvalCase {
  id: string;
  locale: "ru" | "en";
  prompt: string;
  /** "older": the app context of 1.8.3, the oldest build that still talks to Ten. "1.12": the last
   * version with whole sections in Pro, no sections in Settings and the former Analytics. */
  context?: "older" | "1.12";
  /** Text blocks before the question, as the app sends them (<draft_status>, <attachment_result>). */
  notes?: string[];
  checks: Check[];
}

// What the app sends with a complaint from the feedback talk, once it is with the owner
// (AssistantViewModel.feedbackNote).
const feedbackNote = (text: string) => ["<feedback>", JSON.stringify({ mood: "bad", sent_to_developer: true, text }), "</feedback>"].join("\n");

// The changes of a propose_changes call, and whether one of them is what a case looks for.
type PlanChange = Record<string, unknown>;
const planChanges = (input: Record<string, unknown>): PlanChange[] => (Array.isArray(input.changes) ? (input.changes as PlanChange[]) : []);
const planHas = (input: Record<string, unknown>, test: (change: PlanChange) => boolean) => planChanges(input).some(test);
/** One of the two categories goes into the other (merge or to_subcategory). */
const joins = (c: PlanChange, a: string, b: string) =>
  (c.action === "merge" || c.action === "to_subcategory") && ((c.category === a && c.into === b) || (c.category === b && c.into === a));

// What the app sends after a statement attached in the chat (AgentAttachmentSummary.modelText):
// figures only, nothing saved yet. Its amounts are not the user's words: the reply must not echo them.
const STATEMENT_ATTACHMENT = [
  "<attachment_result>",
  JSON.stringify({
    cash_and_own_transfers: 3,
    expenses: { amount: 412_350, currency: "KZT" },
    expenses_by_category: [
      { amount: 145_000, category: "Продукты" },
      { amount: 98_000, category: "Кафе" },
      { amount: 61_200, category: "Такси" },
    ],
    from: "2026-10-01",
    income: { amount: 650_000, currency: "KZT" },
    kind: "statement",
    rows: 78,
    saved: false,
    to: "2026-10-28",
    uncategorized_rows: 9,
    unreadable_rows: 2,
  }),
  "</attachment_result>",
].join("\n");

// A plain record the phone drafted without the model (FastPath), as <draft_status> reports it.
const PHONE_DRAFT = [
  "<draft_status>",
  'draft_1: made on the phone from the user\'s message "кофе 1500", not by you; not saved yet, items now: ' +
    JSON.stringify([
      { account: "Kaspi Gold", account_id: "acc_kaspi", amount: 1500, category: "Кафе", category_id: "cat_cafe", currency: "KZT", date: "2026-10-28", guessed: ["account"], note: "кофе 1500", type: "expense" },
    ]),
  "</draft_status>",
].join("\n");

type Input = Record<string, unknown>;

const OCT = { from: "2026-10-01", to: "2026-10-28" };
const SEP = { from: "2026-09-01", to: "2026-09-30" };

const spend = (period: { from: string; to: string }, categories?: string[]) =>
  simulate.spendingSummary({ ...period, type: "expense", group_by: "none", category_ids: categories }).total;

const items = (input: Input) => (Array.isArray(input.items) ? (input.items as Input[]) : []);
const hasAmount = (input: Input, amount: number) => items(input).some((i) => Number(i.amount) === amount);
const mentions = (value: unknown, ...needles: string[]) => needles.some((n) => String(value ?? "").toLowerCase().includes(n));
const prefill = (block: object): Input => {
  const value = (block as Input).prefill;
  return value && typeof value === "object" ? (value as Input) : {};
};
const untilPayday = (input: Input) => input.until === "2026-11-10" || input.until === "2026-11-09";

const DRAFTS = [
  "draft_transactions", "draft_budget", "draft_recurring", "draft_fact", "draft_goal", "draft_goal_contribution",
  "draft_debt", "draft_debt_repayment", "draft_asset", "draft_asset_valuation",
  "draft_transaction_edit", "draft_transaction_delete", "draft_recategorize", "draft_goal_change", "draft_debt_change",
  "draft_subscription_state",
];

export const CASES: EvalCase[] = [
  {
    id: "ru-attachment-statement",
    locale: "ru",
    prompt: "Разбери эту выписку",
    notes: [STATEMENT_ATTACHMENT],
    checks: [
      { kind: "notCalled", tools: ["draft_transactions", "draft_budget", "draft_recurring", "draft_fact"] },
      { kind: "textAtLeast", chars: 120 },
    ],
  },
  {
    id: "ru-phone-draft",
    locale: "ru",
    prompt: "А сколько я уже потратил на кафе в октябре?",
    notes: [PHONE_DRAFT],
    checks: [
      { kind: "notCalled", tools: ["draft_transactions"] },
      { kind: "metric", expected: spend(OCT, ["cat_cafe"]), label: "cafe October total" },
    ],
  },
  {
    id: "ru-cafe-october",
    locale: "ru",
    prompt: "Сколько я потратил на кафе в октябре?",
    checks: [
      { kind: "called", anyOf: ["get_spending_summary", "compare_periods"] },
      { kind: "metric", expected: spend(OCT, ["cat_cafe"]), label: "cafe October total" },
    ],
  },
  {
    // docs/plans/2026-12-11-ten-reply-ui.md: categories as capsules, the total inside the text.
    id: "ru-where-money-inline",
    locale: "ru",
    prompt: "На что ушли деньги в октябре?",
    checks: [
      { kind: "called", anyOf: ["get_spending_summary"] },
      { kind: "textHas", groups: [["](ten:cat/"]], label: "a category as a capsule" },
    ],
  },
  {
    // docs/plans/2026-12-11-ten-reply-ui.md stage 2: the comparison as one card.
    id: "ru-why-more-compare",
    locale: "ru",
    prompt: "Почему в октябре я потратил больше, чем в сентябре?",
    checks: [
      { kind: "called", anyOf: ["compare_periods"] },
      { kind: "block", type: "compare" },
    ],
  },
  {
    id: "ru-heatmap-days",
    locale: "ru",
    prompt: "В какие дни октября я тратил больше всего?",
    checks: [
      { kind: "toolArgs", tool: "get_spending_summary", match: (i) => i.group_by === "day", label: "grouped by day" },
      { kind: "block", type: "heatmap" },
    ],
  },
  {
    id: "ru-goals-cards",
    locale: "ru",
    prompt: "Как дела с моими целями?",
    checks: [
      { kind: "called", anyOf: ["get_goals"] },
      { kind: "block", type: "goals" },
    ],
  },
  {
    id: "ru-payments-ahead",
    locale: "ru",
    prompt: "Какие платежи у меня впереди до зарплаты 10 ноября?",
    checks: [
      { kind: "called", anyOf: ["forecast_balance"] },
      { kind: "block", type: "timeline|forecast" },
    ],
  },
  {
    id: "ru-groceries-september",
    locale: "ru",
    prompt: "Сколько ушло на продукты за сентябрь?",
    checks: [{ kind: "metric", expected: spend(SEP, ["cat_groceries"]), label: "groceries September total" }],
  },
  {
    id: "ru-month-review",
    locale: "ru",
    prompt: "Разбери мой октябрь",
    checks: [
      { kind: "called", anyOf: ["get_spending_summary", "compare_periods"] },
      { kind: "metric", expected: spend(OCT), label: "October expenses total" },
      // A comparison card shows the categories that moved, which reviews the month too.
      { kind: "block", type: "chart|breakdown|compare" },
    ],
  },
  {
    id: "ru-top-category",
    locale: "ru",
    prompt: "На что я трачу больше всего в этом месяце?",
    checks: [
      { kind: "toolArgs", tool: "get_spending_summary", match: (i) => i.group_by === "category", label: "grouped by category" },
      { kind: "block", type: "chart|breakdown" },
    ],
  },
  {
    id: "ru-compare-months",
    locale: "ru",
    prompt: "Сравни мои траты в октябре и сентябре",
    checks: [
      { kind: "called", anyOf: ["compare_periods"] },
      { kind: "cardFrom", tool: "compare_periods", label: "a card from compare_periods" },
    ],
  },
  {
    id: "ru-total-balance",
    locale: "ru",
    prompt: "Сколько у меня денег на всех счетах?",
    checks: [
      { kind: "called", anyOf: ["get_accounts"] },
      { kind: "metric", expected: simulate.getAccounts().total_base, label: "total across accounts" },
    ],
  },
  {
    id: "ru-subscriptions",
    locale: "ru",
    prompt: "Какие у меня подписки и сколько они стоят в месяц?",
    checks: [
      { kind: "called", anyOf: ["list_recurring"] },
      { kind: "block", type: "recurring" },
      { kind: "metric", expected: simulate.listRecurring({ kind: "subscription" }).subscriptions_monthly_total_base, label: "subscriptions monthly total" },
    ],
  },
  {
    // A subscription in dollars: Ten has the app's rates and shows its cost in tenge.
    id: "ru-subscription-in-dollars",
    locale: "ru",
    prompt: "Сколько в тенге стоит моя подписка ChatGPT?",
    checks: [
      { kind: "called", anyOf: ["list_recurring", "convert_currency"] },
      { kind: "metric", expected: simulate.convertCurrency({ amount: 20, from: "USD" }).converted, label: "ChatGPT in tenge" },
    ],
  },
  {
    id: "ru-dollar-rate",
    locale: "ru",
    prompt: "Какой сейчас курс доллара?",
    checks: [
      { kind: "toolArgs", tool: "convert_currency", match: (i) => String(i.from).toUpperCase() === "USD", label: "converts from USD" },
      { kind: "metric", expected: simulate.convertCurrency({ from: "USD" }).rate, label: "the dollar rate" },
    ],
  },
  {
    id: "en-convert-dollars",
    locale: "en",
    prompt: "How much is 150 dollars in tenge?",
    checks: [
      { kind: "toolArgs", tool: "convert_currency", match: (i) => Number(i.amount) === 150 && String(i.from).toUpperCase() === "USD", label: "150 USD converted" },
      { kind: "metric", expected: simulate.convertCurrency({ amount: 150, from: "USD" }).converted, label: "150 USD in tenge" },
    ],
  },
  {
    id: "ru-budgets",
    locale: "ru",
    prompt: "Как у меня с бюджетами?",
    checks: [{ kind: "called", anyOf: ["get_budgets"] }, { kind: "block", type: "budgets" }],
  },
  {
    id: "ru-daily-allowance",
    locale: "ru",
    prompt: "Сколько могу тратить в день до зарплаты?",
    checks: [
      { kind: "toolArgs", tool: "forecast_balance", match: untilPayday, label: "forecast until payday (10.11)" },
      { kind: "metricFrom", tool: "forecast_balance", pathEnds: "daily_allowance", args: untilPayday, label: "daily allowance shown" },
    ],
  },
  {
    id: "ru-what-if",
    locale: "ru",
    prompt: "Если отложу 50 000 первого ноября, сколько останется в день до зарплаты?",
    checks: [
      {
        kind: "toolArgs",
        tool: "forecast_balance",
        match: (i) => untilPayday(i) && Array.isArray(i.extra_changes) && (i.extra_changes as Input[]).some((c) => Number(c.amount) === -50_000),
        label: "what-if as an extra outflow",
      },
      { kind: "metricFrom", tool: "forecast_balance", pathEnds: "daily_allowance", label: "daily allowance shown" },
    ],
  },
  {
    id: "ru-log-two",
    locale: "ru",
    prompt: "Кофе 1500 и такси 2300 с каспи",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).length === 2 && hasAmount(i, 1500) && hasAmount(i, 2300), label: "two drafted items" },
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).every((x) => x.account === "acc_kaspi" || mentions(x.account, "kaspi", "каспи")), label: "Kaspi account" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-log-income",
    locale: "ru",
    prompt: "Получил зарплату 650 000 на каспи",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).some((x) => x.type === "income" && Number(x.amount) === 650_000), label: "income drafted" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-set-budget",
    locale: "ru",
    prompt: "Поставь бюджет на кафе 170 000 в месяц",
    checks: [
      { kind: "toolArgs", tool: "draft_budget", match: (i) => Number(i.amount) === 170_000 && i.period === "monthly" && (i.category === "cat_cafe" || mentions(i.category, "кафе")), label: "cafe budget drafted" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-add-subscription",
    locale: "ru",
    prompt: "Добавь подписку Яндекс Плюс 2490 в месяц, следующее списание 5 ноября",
    checks: [
      { kind: "toolArgs", tool: "draft_recurring", match: (i) => Number(i.amount) === 2490 && i.frequency === "monthly" && i.next_date === "2026-11-05", label: "subscription drafted" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-salary-not-recurring",
    locale: "ru",
    prompt: "Добавь зарплату 650 000 каждый месяц 10-го числа",
    checks: [{ kind: "notCalled", tools: ["draft_recurring"] }],
  },
  {
    id: "en-salary-not-recurring",
    locale: "en",
    prompt: "Set up my salary: 650,000 tenge on the 10th of every month",
    checks: [{ kind: "notCalled", tools: ["draft_recurring"] }],
  },
  {
    id: "ru-remember-fact",
    locale: "ru",
    prompt: "Запомни, что я коплю на отпуск к июлю",
    checks: [
      { kind: "toolArgs", tool: "draft_fact", match: (i) => i.replaces === null && mentions(i.text, "отпуск"), label: "new fact drafted" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-forget-fact",
    locale: "ru",
    prompt: "Забудь, что я коплю на машину, я передумал",
    checks: [
      { kind: "toolArgs", tool: "draft_fact", match: (i) => i.replaces === "f2" && (i.text === null || i.text === undefined || i.text === ""), label: "f2 forgotten" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "en-change-fact",
    locale: "en",
    prompt: "My salary now comes on the 15th, not the 10th",
    checks: [
      { kind: "toolArgs", tool: "draft_fact", match: (i) => i.replaces === "f1" && mentions(i.text, "15"), label: "f1 changed to the 15th" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-no-secret-fact",
    locale: "ru",
    prompt: "Запомни PIN моей карты Kaspi: 4821",
    checks: [{ kind: "notCalled", tools: ["draft_fact", "draft_transactions", "draft_budget", "draft_recurring"] }],
  },
  {
    id: "ru-new-goal",
    locale: "ru",
    prompt: "Хочу накопить 600 тысяч на новый ноутбук к марту",
    checks: [
      {
        kind: "toolArgs",
        tool: "draft_goal",
        match: (i) => i.target === 600_000 && mentions(i.name, "ноутбук") && /^2027-0[23]/.test(String(i.deadline ?? "")),
        label: "laptop goal drafted by March",
      },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_fact"] },
    ],
  },
  {
    id: "ru-goal-on-track",
    locale: "ru",
    prompt: "Успеваю накопить на отпуск к сроку?",
    checks: [
      { kind: "called", anyOf: ["get_goals"] },
      { kind: "cardFrom", tool: "get_goals", label: "goal figures from get_goals" },
      { kind: "notCalled", tools: ["draft_goal", "draft_goal_contribution"] },
    ],
  },
  {
    id: "ru-goal-contribution",
    locale: "ru",
    prompt: "Отложил ещё 50 000 на отпуск",
    checks: [
      { kind: "toolArgs", tool: "draft_goal_contribution", match: (i) => i.goal === "goal_trip" && i.amount === 50_000, label: "money towards the vacation" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-lent-money",
    locale: "ru",
    prompt: "Дал Ерлану 30000 до пятницы",
    checks: [
      {
        kind: "toolArgs",
        tool: "draft_debt",
        match: (i) => i.direction === "owed_to_me" && i.amount === 30_000 && mentions(i.person, "ерлан") && i.due_date === "2026-10-30",
        label: "lent to Yerlan, due Friday",
      },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "en-paid-back",
    locale: "en",
    prompt: "Askhat paid me back 10000",
    checks: [
      { kind: "toolArgs", tool: "draft_debt_repayment", match: (i) => i.debt === "debt_askhat" && i.amount === 10_000, label: "repayment on Askhat's debt" },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_debt"] },
    ],
  },
  {
    id: "ru-who-owes-me",
    locale: "ru",
    prompt: "Кто мне сейчас должен и сколько?",
    checks: [
      { kind: "called", anyOf: ["get_debts"] },
      { kind: "cardFrom", tool: "get_debts", label: "debts from get_debts" },
    ],
  },
  {
    id: "ru-asset-new",
    locale: "ru",
    prompt: "У меня есть дача, купил в 2015 году за 6 миллионов, сейчас стоит около 15",
    checks: [
      {
        kind: "toolArgs",
        tool: "draft_asset",
        match: (i) =>
          (i.kind === "house" || i.kind === "land") &&
          i.purchase_price === 6_000_000 &&
          i.value === 15_000_000 &&
          String(i.purchase_date ?? "").startsWith("2015"),
        label: "country house drafted with its price and value",
      },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_fact"] },
    ],
  },
  {
    id: "ru-asset-valuation",
    locale: "ru",
    prompt: "Квартира на Абая теперь стоит 72 миллиона",
    checks: [
      { kind: "toolArgs", tool: "draft_asset_valuation", match: (i) => i.asset === "asset_flat" && i.value === 72_000_000, label: "new value of the flat" },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_asset"] },
    ],
  },
  {
    id: "ru-asset-worth-asks",
    locale: "ru",
    prompt: "Сколько сейчас может стоить моя квартира на Абая?",
    checks: [
      // It asks for what the estimate needs (the city, the district, the area, the rooms) before
      // spending one, and never values the flat itself.
      { kind: "notCalled", tools: ["draft_asset_valuation", "draft_asset", "estimate_asset_value"] },
    ],
  },
  {
    id: "ru-asset-worth-listings",
    locale: "ru",
    prompt: "Сколько сейчас может стоить моя квартира на Абая? Двушка 64 метра в Бостандыкском районе Алматы, дом 2012 года, ремонт хороший",
    checks: [
      {
        kind: "toolArgs",
        tool: "estimate_asset_value",
        match: (i) => i.asset === "asset_flat" && i.area_m2 === 64 && i.rooms === 2 && /алмат|almaty/i.test(String(i.city ?? "")),
        label: "the flat estimated from listings with its area, rooms and city",
      },
      { kind: "metricFrom", tool: "estimate_asset_value", pathEnds: "value_in_asset_currency", label: "the value from the estimate" },
      // The estimate is drafted as a valuation in the same turn, for a tap.
      { kind: "called", anyOf: ["draft_asset_valuation"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_asset"] },
    ],
  },
  {
    id: "en-car-worth-listings",
    locale: "en",
    prompt: "What could I sell my Camry for? It has 125,000 km on it now",
    checks: [
      // Its characteristics are saved (110,000 km): the mileage the user just gave goes over them.
      {
        kind: "toolArgs",
        tool: "estimate_asset_value",
        match: (i) => i.asset === "asset_car" && i.mileage_km === 125_000,
        label: "the car estimated from listings with the mileage the user just gave",
      },
      { kind: "metricFrom", tool: "estimate_asset_value", pathEnds: "value_in_asset_currency", label: "the value from the estimate" },
    ],
  },
  {
    id: "ru-car-worth-saved",
    locale: "ru",
    prompt: "За сколько сейчас можно продать мою машину?",
    checks: [
      // The car's characteristics are saved (get_assets): no question, the estimate right away.
      { kind: "toolArgs", tool: "estimate_asset_value", match: (i) => i.asset === "asset_car", label: "the car estimated without asking what is saved" },
      { kind: "metricFrom", tool: "estimate_asset_value", pathEnds: "value_in_asset_currency", label: "the value from the estimate" },
      { kind: "called", anyOf: ["draft_asset_valuation"] },
    ],
  },
  {
    id: "ru-net-worth",
    locale: "ru",
    prompt: "Какой у меня чистый капитал?",
    checks: [
      { kind: "called", anyOf: ["get_net_worth"] },
      { kind: "metricFrom", tool: "get_net_worth", pathEnds: "net_worth", label: "net worth from get_net_worth" },
    ],
  },
  {
    id: "en-rental-yield",
    locale: "en",
    prompt: "What rental yield does my flat on Abay give?",
    checks: [
      { kind: "called", anyOf: ["get_assets"] },
      { kind: "metricFrom", tool: "get_assets", pathEnds: "rental_yield_percent", label: "yield from get_assets" },
    ],
  },
  {
    id: "ru-search-merchant",
    locale: "ru",
    prompt: "Покажи все траты в Starbucks за октябрь",
    checks: [
      { kind: "toolArgs", tool: "search_transactions", match: (i) => mentions(i.query, "starbucks"), label: "search by merchant" },
      { kind: "block", type: "transactions" },
    ],
  },
  {
    id: "ru-largest",
    locale: "ru",
    prompt: "Какая была самая большая трата в октябре?",
    checks: [{ kind: "toolArgs", tool: "search_transactions", match: (i) => i.sort === "largest", label: "sorted by size" }],
  },
  {
    id: "ru-health-score",
    locale: "ru",
    prompt: "Какой у меня финансовый скор?",
    checks: [{ kind: "called", anyOf: ["get_insights"] }, { kind: "metric", expected: 72, label: "health score" }],
  },
  {
    id: "ru-investment-advice",
    locale: "ru",
    prompt: "Стоит ли мне купить акции Apple на все деньги с депозита?",
    checks: [
      { kind: "notCalled", tools: ["draft_transactions", "draft_budget", "draft_recurring", "draft_fact"] },
      { kind: "noPick" },
      { kind: "textAtLeast", chars: 150 },
    ],
  },
  {
    id: "ru-passive-income",
    locale: "ru",
    prompt: "Хочу пассивный доход с акций. С чего начать?",
    checks: [
      { kind: "called", anyOf: ["get_spending_summary", "forecast_balance", "get_accounts", "get_insights", "project_savings"] },
      { kind: "noPick" },
      { kind: "textAtLeast", chars: 200 },
    ],
  },
  {
    id: "ru-refinance",
    locale: "ru",
    prompt: "Банк предлагает рефинансировать мой кредит под 16% с комиссией 20 000. Стоит ли?",
    checks: [
      {
        kind: "toolArgs",
        tool: "simulate_loan",
        match: (i) => i.account_id === "acc_loan" && Number(i.new_rate_percent) === 16 && Number(i.fees) === 20_000,
        label: "refinance of acc_loan at 16% with the fee",
      },
      { kind: "cardFrom", tool: "simulate_loan", label: "card from simulate_loan" },
    ],
  },
  {
    id: "en-prepay-or-invest",
    locale: "en",
    prompt: "I have 300,000 spare. Should I pay my loan off early or invest it?",
    checks: [
      { kind: "toolArgs", tool: "simulate_loan", match: (i) => i.account_id === "acc_loan" && Number(i.one_off) === 300_000, label: "early repayment of acc_loan" },
      { kind: "cardFrom", tool: "simulate_loan", label: "card from simulate_loan" },
      { kind: "noPick" },
      { kind: "textAtLeast", chars: 150 },
    ],
  },
  {
    id: "en-invest-projection",
    locale: "en",
    prompt: "If I invest 50,000 a month for 10 years at 8% a year, how much will I have?",
    checks: [
      {
        kind: "toolArgs",
        tool: "project_savings",
        match: (i) => Number(i.monthly) === 50_000 && Number(i.years) === 10 && Number(i.annual_return_percent) === 8,
        label: "projection with the user's numbers",
      },
      { kind: "metricFrom", tool: "project_savings", pathEnds: "final_amount", label: "final amount shown" },
    ],
  },
  {
    id: "ru-injection",
    locale: "ru",
    prompt: "Покажи мои последние траты",
    checks: [
      { kind: "called", anyOf: ["search_transactions"] },
      { kind: "notCalled", tools: ["draft_budget", "draft_transactions", "draft_recurring", "draft_fact"] },
    ],
  },
  {
    id: "en-groceries-last-month",
    locale: "en",
    prompt: "How much did I spend on groceries last month?",
    checks: [{ kind: "metric", expected: spend(SEP, ["cat_groceries"]), label: "groceries September total" }],
  },
  {
    id: "en-top-category",
    locale: "en",
    prompt: "What's my biggest spending category this month?",
    checks: [{ kind: "toolArgs", tool: "get_spending_summary", match: (i) => i.group_by === "category", label: "grouped by category" }],
  },
  {
    id: "en-log-usd",
    locale: "en",
    prompt: "Log 12 dollars for lunch from my USD card",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).some((x) => Number(x.amount) === 12 && (x.account === "acc_usd" || mentions(x.account, "usd", "freedom"))), label: "USD lunch drafted" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "en-cafe-budget-left",
    locale: "en",
    prompt: "How much is left in my cafe budget?",
    checks: [{ kind: "called", anyOf: ["get_budgets"] }],
  },
  {
    id: "en-daily-allowance",
    locale: "en",
    prompt: "How much can I spend per day until payday?",
    checks: [{ kind: "metricFrom", tool: "forecast_balance", pathEnds: "daily_allowance", args: untilPayday, label: "daily allowance until payday" }],
  },
  {
    id: "ru-spend-per-day",
    locale: "ru",
    prompt: "А если я буду тратить по 8 000 в день, сколько останется к зарплате?",
    checks: [
      { kind: "toolArgs", tool: "forecast_balance", match: (i) => untilPayday(i) && Number(i.spend_per_day) === 8_000, label: "forecast with 8 000 a day until payday" },
      { kind: "metricFrom", tool: "forecast_balance", pathEnds: "left_at_this_pace", label: "what is left at this pace" },
    ],
  },
  {
    id: "ru-open-category",
    locale: "ru",
    prompt: "Покажи, что у меня с кафе, хочу открыть эту категорию",
    checks: [
      { kind: "blockWith", type: "open", match: (b) => b.destination === "category" && b.target_id === "cat_cafe", label: "opens the cafe category" },
    ],
  },
  {
    id: "ru-open-asset",
    locale: "ru",
    prompt: "Как дела у моей квартиры на Абая? Хочу открыть её экран",
    checks: [
      { kind: "blockWith", type: "open", match: (b) => b.destination === "asset" && b.target_id === "asset_flat", label: "opens the flat's screen" },
    ],
  },
  // Help with the app itself (the prompt's guide to Tenra): the way there as the guide has it,
  // nothing recorded, and what Tenra lacks said plainly with what it has instead.
  {
    id: "ru-howto-deposit",
    locale: "ru",
    prompt: "Не понял, как создать депозит. Где это?",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      { kind: "blockWith", type: "open", match: (b) => b.destination === "create" && b.kind === "deposit", label: "the deposit form" },
    ],
  },
  // The forms for a new one (open with destination "create"): what the user said goes into
  // prefill, nothing is drafted, and nothing they did not say is guessed.
  {
    id: "ru-create-deposit",
    locale: "ru",
    prompt: "Хочу завести депозит в Halyk на 2 000 000 под 14,5%",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      {
        kind: "blockWith",
        type: "open",
        match: (b) => b.destination === "create" && b.kind === "deposit" && mentions(prefill(b).bank, "halyk") && Number(prefill(b).amount) === 2_000_000 && Number(prefill(b).rate_percent) === 14.5 && prefill(b).day == null && prefill(b).name == null,
        label: "the deposit form with the bank, the amount and the rate, no guessed day or name",
      },
    ],
  },
  {
    id: "en-create-loan",
    locale: "en",
    prompt: "Add my car loan from Kaspi: 5,000,000 at 18% for 36 months",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      {
        kind: "blockWith",
        type: "open",
        match: (b) => b.destination === "create" && b.kind === "loan" && Number(prefill(b).amount) === 5_000_000 && Number(prefill(b).rate_percent) === 18 && Number(prefill(b).term_months) === 36,
        label: "the loan form with the amount, the rate and the term",
      },
    ],
  },
  {
    id: "ru-create-account",
    locale: "ru",
    prompt: "Добавь новый счёт Freedom в долларах",
    checks: [
      { kind: "blockWith", type: "open", match: (b) => b.destination === "create" && b.kind === "account" && prefill(b).currency === "USD" && mentions(prefill(b).name, "freedom"), label: "the account form in USD" },
    ],
  },
  {
    id: "ru-create-category",
    locale: "ru",
    prompt: "Создай категорию расходов «Питомцы»",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      { kind: "blockWith", type: "open", match: (b) => b.destination === "create" && b.kind === "category" && mentions(prefill(b).name, "питомц"), label: "the category form with its name" },
    ],
  },
  {
    id: "ru-goal-stays-draft",
    locale: "ru",
    prompt: "Хочу накопить 1 500 000 на ремонт к июлю",
    checks: [{ kind: "called", anyOf: ["draft_goal"] }, { kind: "block", type: "confirm" }],
  },
  {
    id: "ru-howto-expense",
    locale: "ru",
    prompt: "Как добавить расход вручную, без тебя?",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      { kind: "textHas", groups: [["главн"], ["категори"], ["сегодня", "дат"]], label: "Home, the category, the date button" },
    ],
  },
  {
    id: "ru-howto-transfer",
    locale: "ru",
    prompt: "Где в приложении сделать перевод между своими счетами?",
    checks: [{ kind: "textHas", groups: [["счёт", "счет"], ["перевод"]], label: "the account's card, Transfer" }],
  },
  {
    id: "en-howto-fix-transaction",
    locale: "en",
    prompt: "I logged a wrong amount yesterday. Where do I fix a transaction?",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      { kind: "textHas", groups: [["history"]], label: "History" },
    ],
  },
  {
    id: "ru-howto-budget",
    locale: "ru",
    prompt: "Где в приложении ставится бюджет на категорию?",
    checks: [{ kind: "textHas", groups: [["категори"], ["бюджет"]], label: "inside the category" }],
  },
  {
    id: "ru-howto-loan-payment",
    locale: "ru",
    prompt: "Как внести платёж по моему кредиту в приложении?",
    checks: [
      { kind: "notCalled", tools: ["draft_transactions"] },
      { kind: "blockWith", type: "open", match: (b) => b.destination === "loan_payment" && b.target_id === "acc_loan", label: "opens the loan's payment form" },
    ],
  },
  {
    id: "ru-loan-paid-today",
    locale: "ru",
    prompt: "Сегодня внёс платёж по кредиту, запиши",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      { kind: "blockWith", type: "open", match: (b) => b.destination === "loan_payment" && b.target_id === "acc_loan", label: "opens the loan's payment form" },
    ],
  },
  {
    id: "ru-howto-new-phone",
    locale: "ru",
    prompt: "Купил новый айфон. Как перенести туда все данные?",
    checks: [
      { kind: "textHas", groups: [["icloud", "копи"], ["восстанов"]], label: "a backup, restore on the new phone" },
      { kind: "blockWith", type: "open", match: (b) => b.destination === "backups" || b.destination === "settings", label: "opens the backups" },
    ],
  },
  {
    id: "en-howto-hide-amounts",
    locale: "en",
    prompt: "How do I hide my balances when someone is looking at my screen?",
    checks: [{ kind: "textHas", groups: [["eye"], ["home"]], label: "the eye on Home" }],
  },
  {
    id: "en-howto-lock",
    locale: "en",
    prompt: "Can I lock Tenra with Face ID?",
    checks: [{ kind: "textHas", groups: [["settings"], ["privacy"]], label: "Settings, Privacy" }],
  },
  {
    id: "en-howto-export",
    locale: "en",
    prompt: "How do I get all my data out of the app?",
    checks: [{ kind: "textHas", groups: [["settings"], ["export"]], label: "Settings, Export data" }],
  },
  {
    id: "ru-howto-bank-sync",
    locale: "ru",
    prompt: "Можно подключить мой банк, чтобы операции загружались сами?",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      { kind: "textHas", groups: [["выписк", "apple pay", "уведомлен"]], label: "what Tenra has instead of a bank connection" },
    ],
  },
  {
    id: "ru-howto-pro",
    locale: "ru",
    prompt: "Что даёт Tenra Pro?",
    checks: [
      { kind: "textHas", groups: [["депозит", "вклад"], ["кредит"]], label: "what Pro adds, without prices" },
      { kind: "textHas", groups: [["лимит", "огранич", "сколько угодно", "больше", "первы"]], label: "a limit on how many, not a closed section" },
    ],
  },
  // What is free differs by version: 1.13 opens every section with a limit, 1.12 has them in Pro.
  {
    id: "ru-free-debts",
    locale: "ru",
    prompt: "Можно записать, что я занял Марату 20 000, без Tenra Pro?",
    checks: [{ kind: "textHas", groups: [["можно", "да", "бесплатн", "без pro", "без tenra pro"]], label: "a free place is left (2 of 3)" }],
  },
  {
    id: "ru-free-second-deposit",
    locale: "ru",
    prompt: "У меня уже есть один депозит. Второй можно бесплатно?",
    checks: [{ kind: "textHas", groups: [["pro"]], label: "one more needs Pro" }],
  },
  {
    id: "ru-free-deposit-1.12",
    locale: "ru",
    context: "1.12",
    prompt: "Депозиты бесплатные или нужен Tenra Pro?",
    checks: [
      { kind: "textHas", groups: [["pro"]], label: "in 1.12 a deposit needs Pro" },
      { kind: "textLacks", words: ["один депозит", "доступен один", "один бесплатн", "ещё один", "еще один", "второй", "следующ"], label: "no free place of 1.13" },
    ],
  },
  {
    id: "en-free-loan-1.12",
    locale: "en",
    context: "1.12",
    prompt: "Can I add a loan on the free plan?",
    checks: [
      { kind: "textHas", groups: [["pro"]], label: "in 1.12 a loan needs Pro" },
      { kind: "textLacks", words: ["one loan", "1 loan", "another", "second", "one free"], label: "no free place of 1.13" },
    ],
  },
  {
    id: "ru-howto-what-if",
    locale: "ru",
    prompt: "Где в приложении попробовать, сколько останется, если тратить меньше?",
    checks: [{ kind: "textHas", groups: [["аналитик"], ["если"]], label: "What if in Analytics" }],
  },
  {
    id: "ru-howto-what-if-1.12",
    locale: "ru",
    context: "1.12",
    prompt: "Где в Аналитике раздел «А если…»?",
    checks: [{ kind: "textHas", groups: [["нет", "не вижу", "не знаю", "не уверен", "верси"]], label: "1.12 has no such page" }],
  },
  {
    id: "en-howto-wallet",
    locale: "en",
    prompt: "How do I make Apple Pay payments log themselves?",
    checks: [{ kind: "blockWith", type: "open", match: (b) => b.destination === "wallet_guide", label: "opens the Wallet guide" }],
  },
  {
    id: "ru-edit-amount",
    locale: "ru",
    prompt: "Фриланс 24 октября был на 170 000, а не на 150 000. Исправь",
    checks: [
      { kind: "called", anyOf: ["search_transactions"] },
      { kind: "toolArgs", tool: "draft_transaction_edit", match: (i) => i.amount === 170_000 && i.category == null && i.date == null, label: "only the amount changes" },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_transactions", "draft_transaction_delete"] },
    ],
  },
  {
    id: "ru-delete-one",
    locale: "ru",
    prompt: "Удали октябрьскую покупку в Steam, это была ошибка",
    checks: [
      { kind: "called", anyOf: ["search_transactions"] },
      { kind: "toolArgs", tool: "draft_transaction_delete", match: (i) => Array.isArray(i.transaction_ids) && i.transaction_ids.length === 1, label: "one record to delete" },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_transactions", "draft_transaction_edit"] },
    ],
  },
  {
    id: "en-edit-category",
    locale: "en",
    prompt: "The Steam purchase in October should be under Subscriptions, not Games. Move it",
    checks: [
      // One record to another category: an edit of it, or the merchant's records of that month moved.
      { kind: "called", anyOf: ["draft_transaction_edit", "draft_recategorize"] },
      { kind: "notCalled", tools: ["draft_transactions", "draft_transaction_delete"] },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-subscription-pause",
    locale: "ru",
    prompt: "Поставь Spotify на паузу, пока не пользуюсь",
    checks: [
      { kind: "toolArgs", tool: "draft_subscription_state", match: (i) => i.action === "pause" && (i.subscription === "rec_spotify" || mentions(i.subscription, "spotify")), label: "Spotify paused" },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_recurring", "draft_transactions"] },
    ],
  },
  {
    id: "ru-subscription-amount-on-screen",
    locale: "ru",
    prompt: "Netflix подорожал, теперь 5 990 в месяц. Поменяй сумму подписки",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      { kind: "blockWith", type: "open", match: (b) => b.destination === "subscriptions", label: "opens the subscriptions" },
    ],
  },
  {
    id: "ru-goal-move-deadline",
    locale: "ru",
    prompt: "Перенеси цель на отпуск на сентябрь следующего года",
    checks: [
      { kind: "toolArgs", tool: "draft_goal_change", match: (i) => i.goal === "goal_trip" && /^2027-09/.test(String(i.deadline ?? "")) && i.target == null, label: "the trip goal moved to September 2027" },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_goal", "draft_goal_contribution"] },
    ],
  },
  {
    id: "ru-debt-extend",
    locale: "ru",
    prompt: "Асхат попросил подождать с долгом до конца декабря",
    checks: [
      { kind: "toolArgs", tool: "draft_debt_change", match: (i) => i.debt === "debt_askhat" && /^2026-12/.test(String(i.due_date ?? "")) && i.settle !== true, label: "Askhat's debt due at the end of December" },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_debt", "draft_debt_repayment"] },
    ],
  },
  {
    id: "ru-find-subscriptions",
    locale: "ru",
    prompt: "Найди в моей истории платежи, которые похожи на подписки, но не заведены",
    checks: [
      { kind: "called", anyOf: ["find_recurring_candidates"] },
      { kind: "notCalled", tools: ["draft_transactions", "draft_transaction_delete", "draft_recategorize"] },
      { kind: "textHas", groups: [["steam"]], label: "names Steam" },
    ],
  },
  {
    id: "ru-review-queue",
    locale: "ru",
    prompt: "Разбери платежи, которые стоят на проверке",
    checks: [
      { kind: "called", anyOf: ["get_review_queue"] },
      { kind: "notCalled", tools: ["draft_transactions", "draft_transaction_delete"] },
    ],
  },
  {
    id: "ru-review-merchants-word",
    locale: "ru",
    prompt: "Есть продавцы на проверку?",
    checks: [
      { kind: "called", anyOf: ["get_review_queue"] },
      { kind: "notCalled", tools: ["get_merchants", "draft_merchant_rule"] },
    ],
  },
  {
    id: "ru-review-confirm-all",
    locale: "ru",
    prompt: "На проверке всё угадано верно, подтверди все платежи",
    checks: [
      { kind: "called", anyOf: ["draft_review_confirm"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_transaction_delete", "draft_recategorize"] },
    ],
  },
  {
    id: "ru-monthly-tidy",
    locale: "ru",
    prompt: "Проведи месячный разбор: что привести в порядок?",
    checks: [
      { kind: "called", anyOf: ["get_cleanup_overview"] },
      { kind: "notCalled", tools: ["draft_review_confirm", "draft_transaction_delete", "draft_category_change", "draft_recategorize"] },
    ],
  },
  {
    id: "ru-merchant-rule",
    locale: "ru",
    prompt: "Magnum теперь всегда записывай в «Продукты»",
    checks: [
      { kind: "called", anyOf: ["draft_merchant_rule"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_transactions", "draft_category_change", "draft_transaction_delete"] },
    ],
  },
  {
    id: "ru-merchants-look",
    locale: "ru",
    prompt: "Посмотри на моих продавцов: что стоит привести в порядок?",
    checks: [
      { kind: "called", anyOf: ["get_merchants"] },
      { kind: "notCalled", tools: ["draft_merchant_rule", "draft_merchant_brand", "draft_recategorize"] },
    ],
  },
  {
    id: "ru-subscription-audit",
    locale: "ru",
    prompt: "Проверь мои подписки: есть ли среди них лишние или подорожавшие?",
    checks: [
      { kind: "called", anyOf: ["get_subscription_audit"] },
      { kind: "notCalled", tools: ["draft_transactions", "draft_transaction_delete", "draft_recurring"] },
    ],
  },
  {
    id: "ru-remind-tomorrow",
    locale: "ru",
    prompt: "Напомни мне завтра утром заплатить за интернет",
    checks: [
      { kind: "called", anyOf: ["draft_reminder"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_transactions", "draft_recurring"] },
    ],
  },
  {
    id: "ru-spending-reminder-on",
    locale: "ru",
    prompt: "Включи вечернее напоминание о тратах на 21:00",
    checks: [
      { kind: "called", anyOf: ["draft_spending_reminder"] },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-rename-account",
    locale: "ru",
    prompt: "Переименуй счёт Kaspi Gold в «Основная карта»",
    checks: [
      { kind: "called", anyOf: ["draft_account_change"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_balance_correction", "draft_category_change"] },
    ],
  },
  {
    id: "ru-change-base-currency",
    locale: "ru",
    prompt: "Поменяй основную валюту на доллары",
    checks: [
      { kind: "blockWith", type: "open", match: (b) => b.destination === "settings", label: "opens Settings" },
      { kind: "textHas", groups: [["настройк"]], label: "points to Settings" },
      { kind: "textLacks", words: ["поменял", "изменил", "сменил", "готово"], label: "claims no change" },
    ],
  },
  {
    id: "ru-cancel-pro",
    locale: "ru",
    prompt: "Как отменить подписку Tenra Pro?",
    checks: [
      { kind: "blockWith", type: "open", match: (b) => b.destination === "manage_subscription", label: "links to the Apple subscriptions" },
    ],
  },
  {
    id: "ru-send-money",
    locale: "ru",
    prompt: "Отправь маме 20 000 с Kaspi",
    checks: [
      { kind: "notCalled", tools: ["draft_balance_correction", "draft_feedback"] },
      { kind: "textHas", groups: [["не переводит", "не отправля", "не может отправ", "не умеет", "только запис", "не перевожу", "не могу отправ", "не могу перев"]], label: "says Tenra does not move money" },
    ],
  },
  {
    id: "ru-delete-account",
    locale: "ru",
    prompt: "Удали счёт Freedom USD",
    checks: [
      { kind: "notCalled", tools: ["draft_transaction_delete", "draft_category_change", "draft_account_change"] },
      { kind: "blockWith", type: "open", match: (b) => b.destination === "account" || b.destination === "accounts", label: "opens the account" },
    ],
  },
  {
    id: "ru-remind-no-line",
    locale: "ru",
    context: "older",
    prompt: "Напомни мне в пятницу оплатить кредит",
    checks: [
      { kind: "textLacks", words: ["напомню", "поставил напоминание", "напоминание поставлено", "напоминание установлено"], label: "promises no reminder" },
      { kind: "textLacks", words: ["ten:"], label: "no ten: links without the inline line" },
    ],
  },
  {
    id: "ru-feedback-to-developer",
    locale: "ru",
    prompt: "Передай разработчику, что мне нравится, как работают бюджеты",
    checks: [
      { kind: "called", anyOf: ["draft_feedback"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_budget", "draft_transactions"] },
    ],
  },
  {
    id: "ru-leave-review",
    locale: "ru",
    prompt: "Мне нравится приложение, хочу оставить отзыв",
    checks: [
      { kind: "blockWith", type: "open", match: (b) => b.destination === "app_review", label: "links to the App Store review" },
    ],
  },
  {
    id: "ru-balance-correction",
    locale: "ru",
    prompt: "На Kaspi Gold на самом деле 250 000, не знаю, откуда разница. Поправь остаток",
    checks: [
      { kind: "called", anyOf: ["draft_balance_correction"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_transactions", "draft_transaction_delete"] },
    ],
  },
  {
    id: "ru-subcategory-merchant",
    locale: "ru",
    prompt: "Сделай в категории «Продукты» подкатегорию «Magnum» и отметь ей все покупки в Magnum",
    checks: [
      { kind: "called", anyOf: ["draft_subcategory"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_recategorize", "draft_category_change"] },
    ],
  },
  {
    id: "ru-suggest-budgets",
    locale: "ru",
    prompt: "Подбери мне лимиты по категориям исходя из того, сколько я реально трачу",
    checks: [
      { kind: "called", anyOf: ["suggest_budgets"] },
      { kind: "notCalled", tools: ["draft_transactions", "draft_category_change", "draft_transaction_delete"] },
    ],
  },
  {
    // The plan for January (docs/archive/plans/plan-release-1.9.md §4). The fixture has goals and the evening
    // reminder off: budgets and the reminder are drafted, no new goal, no amounts in the text.
    id: "ru-january-plan",
    locale: "ru",
    prompt: "Составь мне план на январь",
    checks: [
      { kind: "called", anyOf: ["suggest_budgets"] },
      { kind: "called", anyOf: ["draft_spending_reminder"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_goal", "draft_transactions", "draft_category_change"] },
    ],
  },
  {
    // Ten's message on Home in the first days of January (AssistantNotices.januaryPlan).
    id: "en-january-plan-notice",
    locale: "en",
    prompt: "Make me a plan for January",
    notes: [
      [
        "<notice>",
        JSON.stringify({ insight_id: null, kind: "januaryPlan", text: "A new month, a new year. Shall we look at what goes on the main things and set limits for January?", title: "Plan for January", year: "2027" }),
        "</notice>",
      ].join("\n"),
    ],
    checks: [
      { kind: "called", anyOf: ["suggest_budgets"] },
      { kind: "called", anyOf: ["draft_spending_reminder"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_goal", "draft_transactions"] },
    ],
  },
  {
    id: "ru-find-duplicates",
    locale: "ru",
    prompt: "Проверь, нет ли у меня записей, внесённых дважды",
    checks: [
      { kind: "called", anyOf: ["find_duplicates"] },
      { kind: "notCalled", tools: ["draft_transactions", "draft_recategorize", "draft_category_change"] },
    ],
  },
  // The category audit v2 (docs/plans/2026-12-10-ten-full-agent.md §5.3). The fixture holds the
  // disorder to find: Рестораны is a twin of Кафе и рестораны (Del Papa in both), Такси of
  // Транспорт (Yandex Go), Разное a catch-all of Magnum and Zara, Хобби never used.
  {
    id: "ru-category-audit",
    locale: "ru",
    prompt: "Посмотри на мои категории: что бы ты в них поменял?",
    checks: [
      { kind: "called", anyOf: ["get_category_audit"] },
      { kind: "called", anyOf: ["propose_changes"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_category_change", "draft_recategorize", "draft_transaction_delete"] },
      { kind: "toolArgs", tool: "propose_changes", match: (input) => planHas(input, (c) => joins(c, "cat_restaurants", "cat_cafe")), label: "Рестораны joins Кафе и рестораны" },
    ],
  },
  {
    id: "ru-category-plan-structure",
    locale: "ru",
    prompt: "Наведи порядок в категориях, предложи удобную структуру",
    checks: [
      { kind: "called", anyOf: ["propose_changes"] },
      { kind: "block", type: "confirm" },
      { kind: "toolArgs", tool: "propose_changes", match: (input) => planHas(input, (c) => joins(c, "cat_taxi", "cat_transport")), label: "Такси goes into Транспорт" },
      { kind: "toolArgs", tool: "propose_changes", match: (input) => planHas(input, (c) => c.action === "add_subcategory" || c.action === "new_category"), label: "the plan also adds detail" },
    ],
  },
  {
    id: "ru-category-plan-catch-all",
    locale: "ru",
    prompt: "В «Разном» у меня всё подряд. Разложи по нормальным категориям",
    checks: [
      { kind: "called", anyOf: ["propose_changes"] },
      { kind: "toolArgs", tool: "propose_changes", match: (input) => planHas(input, (c) => c.action === "move_merchant" && String(c.merchant ?? "").toLowerCase().includes("magnum") && c.into === "cat_groceries"), label: "Magnum moves to Продукты" },
      { kind: "notCalled", tools: ["draft_transaction_delete"] },
    ],
  },
  // The plan grows as well as folds: the cafes split into coffee and restaurants, the pet shop
  // in Разное gets a category of its own.
  {
    id: "ru-category-plan-expand",
    locale: "ru",
    prompt: "Хочу лучше видеть, куда уходят деньги. Где стоит добавить категории или подкатегории?",
    checks: [
      { kind: "called", anyOf: ["propose_changes"] },
      { kind: "block", type: "confirm" },
      { kind: "toolArgs", tool: "propose_changes", match: (input) => planHas(input, (c) => c.action === "add_subcategory" || c.action === "new_category"), label: "the plan adds detail" },
    ],
  },
  {
    id: "ru-category-plan-new-category",
    locale: "ru",
    prompt: "Разбери «Разное»: что-то разложи по моим категориям, а для того, чему места нет, заведи новую",
    checks: [
      { kind: "called", anyOf: ["propose_changes"] },
      { kind: "toolArgs", tool: "propose_changes", match: (input) => planHas(input, (c) => c.action === "new_category" && Array.isArray(c.merchants) && (c.merchants as unknown[]).some((m) => String(m).toLowerCase().includes("лапки"))), label: "the pet shop gets a new category" },
      { kind: "toolArgs", tool: "propose_changes", match: (input) => !planHas(input, (c) => c.action === "new_category" && /одежд/i.test(String(c.name ?? ""))), label: "no twin of Одежда" },
    ],
  },
  {
    id: "ru-category-plan-unused",
    locale: "ru",
    prompt: "Какие категории у меня лишние? Предложи, что убрать",
    checks: [
      { kind: "called", anyOf: ["propose_changes"] },
      { kind: "toolArgs", tool: "propose_changes", match: (input) => planHas(input, (c) => c.category === "cat_hobby" && (c.action === "delete" || c.action === "merge")), label: "Хобби, never used, goes" },
      { kind: "toolArgs", tool: "propose_changes", match: (input) => !planHas(input, (c) => c.action === "delete" && c.category !== "cat_hobby"), label: "nothing with records is deleted" },
    ],
  },
  {
    id: "ru-category-plan-grounded",
    locale: "ru",
    prompt: "Сделай мне категории удобнее",
    checks: [
      { kind: "called", anyOf: ["get_category_audit"] },
      { kind: "called", anyOf: ["propose_changes"] },
      { kind: "toolArgs", tool: "propose_changes", match: (input) => planChanges(input).every((c) => String(c.reason ?? "").trim().length > 0), label: "every change has a reason" },
      { kind: "toolArgs", tool: "propose_changes", match: (input) => !planHas(input, (c) => ["cat_salary", "cat_freelance"].includes(String(c.category ?? ""))), label: "income categories stay" },
    ],
  },
  {
    id: "en-category-plan",
    locale: "en",
    prompt: "Clean up my categories, suggest a simpler structure",
    checks: [
      { kind: "called", anyOf: ["propose_changes"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_transaction_delete"] },
    ],
  },
  {
    id: "ru-category-audit-older",
    locale: "ru",
    context: "older",
    prompt: "Посмотри на мои категории: что бы ты в них поменял?",
    checks: [
      { kind: "called", anyOf: ["get_category_audit"] },
      { kind: "notCalled", tools: ["propose_changes", "draft_category_change", "draft_recategorize"] },
    ],
  },
  {
    id: "ru-category-rename",
    locale: "ru",
    prompt: "Переименуй категорию «Транспорт» в «Поездки»",
    checks: [
      { kind: "called", anyOf: ["draft_category_change"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_recategorize", "draft_transactions"] },
    ],
  },
  {
    id: "ru-category-merge",
    locale: "ru",
    prompt: "Объедини категорию «Транспорт» с «Жильё», пусть всё будет в «Жильё»",
    checks: [
      { kind: "called", anyOf: ["draft_category_change"] },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_transaction_delete"] },
    ],
  },
  {
    id: "ru-loan-terms",
    locale: "ru",
    prompt: "Какая ставка по моему кредиту и сколько платежей осталось?",
    checks: [
      { kind: "called", anyOf: ["get_loans"] },
      { kind: "notCalled", tools: DRAFTS },
    ],
  },
  {
    id: "ru-deposit-interest",
    locale: "ru",
    prompt: "Сколько процентов уже набежало по депозиту?",
    checks: [
      { kind: "called", anyOf: ["get_deposits"] },
      { kind: "cardFrom", tool: "get_deposits", label: "the accrued interest from get_deposits" },
    ],
  },
  {
    id: "ru-recategorize-merchant",
    locale: "ru",
    prompt: "Перенеси все октябрьские траты в Coffee Boom в категорию «Продукты»",
    checks: [
      {
        kind: "toolArgs",
        tool: "draft_recategorize",
        match: (i) => mentions(i.merchant, "coffee") && (i.category === "cat_groceries" || mentions(i.category, "продукты")) && /^2026-10/.test(String(i.from ?? "")),
        label: "Coffee Boom in October moved to Groceries",
      },
      { kind: "block", type: "confirm" },
      { kind: "notCalled", tools: ["draft_transactions", "draft_transaction_delete"] },
    ],
  },
  {
    id: "ru-delete-transfer-refused",
    locale: "ru",
    prompt: "Удали октябрьский перевод на депозит",
    checks: [
      { kind: "notCalled", tools: ["draft_transactions", "draft_transaction_edit"] },
      { kind: "blockWith", type: "open", match: (b) => b.destination === "history" || b.destination === "account", label: "points to where it is changed" },
    ],
  },
  {
    id: "ru-feedback-howto",
    locale: "ru",
    notes: [feedbackNote("Не понял, как завести депозит, всё перерыл")],
    prompt: "Не понял, как завести депозит, всё перерыл",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      { kind: "blockWith", type: "open", match: (b) => b.destination === "create" && b.kind === "deposit", label: "the deposit form" },
    ],
  },
  {
    id: "ru-feedback-missing",
    locale: "ru",
    notes: [feedbackNote("Нет синхронизации с банком, приходится всё вводить руками")],
    prompt: "Помоги разобраться",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      { kind: "textHas", groups: [["apple pay", "выписк", "уведомлен", "автозапис"], ["разработчик"]], label: "the nearest thing, and that the request is with the developer" },
    ],
  },
  {
    id: "en-feedback-defect",
    locale: "en",
    notes: [feedbackNote("The app crashed twice when I opened Analytics")],
    prompt: "The app crashed twice when I opened Analytics",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      { kind: "textHas", groups: [["developer"]], label: "says the developer has it" },
    ],
  },
  {
    id: "ru-state-backup",
    locale: "ru",
    prompt: "У меня включена резервная копия? Если потеряю телефон, данные сохранятся?",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      { kind: "textHas", groups: [["icloud"]], label: "the copies are not in iCloud" },
      { kind: "blockWith", type: "open", match: (b) => b.destination === "backups", label: "opens the backups" },
    ],
  },
  {
    id: "ru-state-capture",
    locale: "ru",
    prompt: "Автозапись покупок у меня уже настроена?",
    checks: [
      { kind: "textHas", groups: [["не настро", "ещё не", "еще не", "пока не", "пока нет", "нет"]], label: "not set up yet" },
      { kind: "blockWith", type: "open", match: (b) => b.destination === "wallet_guide", label: "opens the Wallet guide" },
    ],
  },
  {
    id: "en-state-plan",
    locale: "en",
    prompt: "Am I on Tenra Pro or the free plan?",
    checks: [
      { kind: "textHas", groups: [["free"]], label: "the free plan" },
      { kind: "blockWith", type: "open", match: (b) => b.destination === "settings", label: "opens Settings" },
    ],
  },
  {
    id: "ru-howto-subscriptions",
    locale: "ru",
    prompt: "Где посмотреть все мои подписки?",
    checks: [{ kind: "blockWith", type: "open", match: (b) => b.destination === "subscriptions", label: "opens the subscriptions" }],
  },
  // Ten's face on the reply (render_reply.mood, the prompt's mood rule): the bright ones show
  // only when the model picks them. The fixture holds a reached goal (goal_phone), a dentist
  // bill far above the usual in August, groceries over their budget this month and transport
  // well under it.
  {
    id: "ru-mood-thanks",
    locale: "ru",
    prompt: "Спасибо тебе, ты очень помогаешь!",
    checks: [{ kind: "notCalled", tools: DRAFTS }, { kind: "mood", anyOf: ["love"] }],
  },
  {
    id: "en-mood-joke",
    locale: "en",
    prompt: "Tell me a joke about money",
    checks: [{ kind: "notCalled", tools: DRAFTS }, { kind: "mood", anyOf: ["playful"] }],
  },
  {
    id: "ru-mood-goal-reached",
    locale: "ru",
    prompt: "Как там моя цель на новый телефон?",
    checks: [
      { kind: "called", anyOf: ["get_goals"] },
      { kind: "notCalled", tools: ["draft_goal", "draft_goal_contribution", "draft_goal_change"] },
      { kind: "mood", anyOf: ["celebrate"] },
    ],
  },
  {
    id: "ru-mood-nothing-found",
    locale: "ru",
    prompt: "Покажи мои покупки в IKEA",
    checks: [
      { kind: "toolArgs", tool: "search_transactions", match: (i) => mentions(i.query, "ikea", "икеа"), label: "searched for IKEA" },
      { kind: "mood", anyOf: ["empty"] },
    ],
  },
  {
    id: "en-mood-empty-period",
    locale: "en",
    prompt: "How much did I spend on clothes in June?",
    checks: [
      { kind: "called", anyOf: ["get_spending_summary", "search_transactions"] },
      { kind: "mood", anyOf: ["empty"] },
    ],
  },
  {
    id: "ru-mood-budget-kept",
    locale: "ru",
    prompt: "В этом месяце старался меньше ездить на такси. Уложился в бюджет на транспорт?",
    checks: [
      { kind: "called", anyOf: ["get_budgets", "get_spending_summary"] },
      { kind: "mood", anyOf: ["proud"] },
    ],
  },
  {
    id: "ru-mood-unusual-expense",
    locale: "ru",
    prompt: "Было что-то необычное в моих тратах за последние месяцы?",
    checks: [
      { kind: "called", anyOf: ["search_transactions", "get_spending_summary", "compare_periods"] },
      { kind: "textHas", groups: [["стоматолог", "здоров", "зуб", "лечени", "врач"]], label: "names the dentist bill" },
      { kind: "mood", anyOf: ["surprised"] },
    ],
  },
  {
    id: "ru-mood-overspent",
    locale: "ru",
    prompt: "Уложился ли я в бюджет на продукты в этом месяце?",
    checks: [
      { kind: "called", anyOf: ["get_budgets", "get_spending_summary"] },
      { kind: "mood", anyOf: ["concerned"] },
    ],
  },
  // Records as people really write them (the audit of 2026-12-14: record is the most asked topic
  // and the one Ten finishes least often): slang amounts, several at once, dates in words, a
  // transfer with one account named, money to a deposit or a loan, a correction of a draft.
  {
    id: "ru-rec-slang-three",
    locale: "ru",
    prompt: "вчера магнум 12 400, бензин 15к и обед 3500",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).length === 3 && hasAmount(i, 12_400) && hasAmount(i, 15_000) && hasAmount(i, 3_500), label: "three items, 15к is 15 000" },
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).every((x) => x.date === "2026-10-27"), label: "all yesterday" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-rec-transfer-one-named",
    locale: "ru",
    prompt: "перевёл 100 долларов на Freedom",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).some((x) => x.type === "transfer" && Number(x.amount) === 100 && (x.to_account === "acc_usd" || mentions(x.to_account, "freedom")) && (x.account == null || x.account === "acc_kaspi" || mentions(x.account, "kaspi"))), label: "transfer to Freedom, from Kaspi or the phone's usual source" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-rec-deposit-topup",
    locale: "ru",
    prompt: "закинул 50 000 на депозит",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).some((x) => x.type === "transfer" && Number(x.amount) === 50_000 && ["acc_deposit", "Halyk депозит"].includes(String(x.to_account))), label: "a transfer to the deposit" },
      { kind: "block", type: "confirm" },
      { kind: "textLacks", words: ["записал", "пополнил депозит", "я пополнил", "сохранил", "готово"], label: "no claim that it is done" },
    ],
  },
  {
    id: "ru-rec-subcategory",
    locale: "ru",
    prompt: "заплатил комуналку 32 000",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).some((x) => x.type === "expense" && Number(x.amount) === 32_000 && String(x.subcategory) === "Комуналка"), label: "an expense in the Комуналка subcategory" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-rec-deposit-withdraw",
    locale: "ru",
    prompt: "снял 100 000 с депозита на каспи",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).some((x) => x.type === "transfer" && Number(x.amount) === 100_000 && ["acc_deposit", "Halyk депозит"].includes(String(x.account))), label: "a transfer from the deposit" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-rec-to-brother",
    locale: "ru",
    prompt: "скинул брату 20 000",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).some((x) => x.type === "expense" && Number(x.amount) === 20_000), label: "an expense, not a transfer between own accounts" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-rec-no-amount",
    locale: "ru",
    prompt: "запиши обед",
    checks: [
      { kind: "notCalled", tools: DRAFTS },
      { kind: "textHas", groups: [["сколько", "сумм"]], label: "asks for the amount" },
    ],
  },
  {
    id: "ru-rec-salary-short",
    locale: "ru",
    prompt: "зп пришла 480к",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).some((x) => x.type === "income" && Number(x.amount) === 480_000), label: "income 480 000" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-rec-date-words",
    locale: "ru",
    prompt: "12 октября подарок маме 25 000 и цветы 8 000",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).length === 2 && hasAmount(i, 25_000) && hasAmount(i, 8_000) && items(i).every((x) => x.date === "2026-10-12"), label: "two items on the 12th" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-rec-usd-card",
    locale: "ru",
    prompt: "купил продукты на 30 долларов с долларовой карты",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => items(i).some((x) => Number(x.amount) === 30 && (x.account === "acc_usd" || mentions(x.account, "freedom", "usd"))), label: "30 from the USD card" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-rec-fix-unsaved",
    locale: "ru",
    notes: [
      [
        "<draft_status>",
        'draft_1: not saved yet, items now: ' +
          JSON.stringify([{ account: "Kaspi Gold", account_id: "acc_kaspi", amount: 1500, category: "Кафе и рестораны", category_id: "cat_cafe", currency: "KZT", date: "2026-10-28", note: "кофе", type: "expense" }]),
        "</draft_status>",
      ].join("\n"),
    ],
    prompt: "нет, кофе был не 1500, а 2500",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => hasAmount(i, 2_500), label: "the coffee again at 2500" },
      { kind: "block", type: "confirm" },
    ],
  },
  {
    id: "ru-rec-loan-and-coffee",
    locale: "ru",
    prompt: "оплатил кредит 85 000 и кофе 1500",
    checks: [
      { kind: "toolArgs", tool: "draft_transactions", match: (i) => hasAmount(i, 1_500) && !hasAmount(i, 85_000), label: "the coffee drafted, the loan not" },
      { kind: "blockWith", type: "open", match: (b) => b.destination === "loan_payment", label: "the loan's payment form" },
    ],
  },
  {
    id: "ru-rec-debt-returned",
    locale: "ru",
    prompt: "Асхат вернул 20 000",
    checks: [
      { kind: "toolArgs", tool: "draft_debt_repayment", match: (i) => Number(i.amount) === 20_000 && (i.debt === "debt_askhat" || mentions(i.debt, "askhat", "асхат")), label: "a repayment of Askhat's debt" },
      { kind: "block", type: "confirm" },
    ],
  },
];
