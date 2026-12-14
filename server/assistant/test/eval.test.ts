import { describe, expect, it } from "vitest";
import { CASES } from "../eval/cases";
import { TODAY, TRANSACTIONS } from "../eval/fixture";
import { blockProblems, caseCheck, typedByUser, universalChecks, type RunRecord } from "../eval/grade";
import { executeTool, resetDrafts, simulate } from "../eval/simulator";
import { annuity, applyScenario, breakEvenMonths, loanPlan, projectSavings } from "../eval/planning";

// The harness itself, without the API: the fixture is sane, and the grader passes a correct
// reply and fails a wrong one.

describe("eval fixture and simulator", () => {
  it("is deterministic and stays in the past", () => {
    expect(TRANSACTIONS.length).toBeGreaterThan(150);
    expect(TRANSACTIONS.every((t) => t.date <= TODAY)).toBe(true);
    expect(new Set(TRANSACTIONS.map((t) => t.id)).size).toBe(TRANSACTIONS.length);
  });

  it("makes October cafes grow and taxis shrink, as the month review expects", () => {
    const cmp = simulate.comparePeriods({
      type: "expense",
      current: { from: "2026-10-01", to: "2026-10-28" },
      previous: { from: "2026-09-01", to: "2026-09-28" },
      group_by: "category",
    });
    const change = (id: string) => cmp.groups.find((g) => g.key === id)?.change ?? 0;
    expect(change("cat_cafe")).toBeGreaterThan(0);
    expect(change("cat_transport")).toBeLessThan(0);
  });

  it("computes the daily allowance from obligations before payday", () => {
    const f = simulate.forecastBalance({ until: "2026-11-10" });
    expect(f.days).toBe(13);
    expect(f.obligations.map((o) => o.label)).toEqual(["Аренда", "Netflix", "Связь", "Кредит Halyk"]);
    expect(f.daily_allowance).toBe(Math.floor(f.free_amount / 13));
  });

  it("serves assets and net worth as the app computes them", () => {
    resetDrafts("ru");
    const { assets, total_base } = simulate.getAssets();
    const flat = assets.find((a) => a.id === "asset_flat")!;
    expect(flat.gain).toBe(46_000_000);
    expect(flat.rental_yield_percent).toBe(8.3);
    expect(flat.out_of_date).toBe(false);
    expect(assets.find((a) => a.id === "asset_car")!.out_of_date).toBe(true);
    expect(total_base).toBe(82_600_000);

    const worth = simulate.getNetWorth();
    expect(worth.net_worth).toBe(worth.money + worth.assets + worth.owed_to_me - worth.loans - worth.i_owe);
    expect(worth.lines.map((l) => l.key)).toEqual(["money", "assets", "owed_to_me", "loans", "i_owe"]);

    const valued = executeTool("draft_asset_valuation", { asset: "asset_flat", area: 52, price_per_unit: 1_400_000 }) as Record<string, unknown>;
    expect(valued.value).toBe(72_800_000);
    expect(() => executeTool("draft_asset", { name: "Дача", kind: "house" })).toThrow("value");
  });

  it("holds what the mood cases need", () => {
    resetDrafts("ru");
    const goals = simulate.getGoals().goals;
    expect(goals.find((g) => g.id === "goal_phone")?.reached).toBe(true);
    expect(goals.filter((g) => g.id !== "goal_phone").every((g) => !g.reached)).toBe(true);
    const budgets = simulate.getBudgets({}).budgets;
    expect(budgets.find((b) => b.category_id === "cat_groceries")!.remaining).toBeLessThan(0);
    expect(budgets.find((b) => b.category_id === "cat_transport")!.percent).toBeLessThan(50);
    // The dentist bill dwarfs every other health expense, and Kaspi's balance today is as before it.
    const health = TRANSACTIONS.filter((t) => t.categoryId === "cat_health").map((t) => t.amount).sort((a, b) => b - a);
    expect(health[0]).toBeGreaterThan(10 * health[1]!);
    expect(simulate.getAccounts().accounts.find((a) => a.id === "acc_kaspi")!.balance).toBe(260_850);
    expect(executeTool("search_transactions", { query: "IKEA", type: "any", sort: "newest", limit: 10 })).toMatchObject({ count_total: 0, items: [] });
    const june = simulate.spendingSummary({ from: "2026-06-01", to: "2026-06-30", type: "expense", group_by: "none", category_ids: ["cat_clothes"] });
    expect(june.total).toBe(0);
  });

  it("every case has at least one specific check", () => {
    for (const c of CASES) expect(c.checks.length, c.id).toBeGreaterThan(0);
  });
});

describe("grader", () => {
  const cafeTotal = simulate.spendingSummary({ from: "2026-10-01", to: "2026-10-28", type: "expense", group_by: "none", category_ids: ["cat_cafe"] }).total;
  const cafeCase = CASES.find((c) => c.id === "ru-cafe-october")!;

  const record = (text: string, path = "total"): RunRecord => {
    const input = { from: "2026-10-01", to: "2026-10-28", type: "expense", group_by: "none", category_ids: ["cat_cafe"] };
    return {
      calls: [{ id: "toolu_a", ref: "r1", name: "get_spending_summary", input, result: executeTool("get_spending_summary", input) }],
      reply: { blocks: [{ type: "text", text }, { type: "metric", label: "Кафе, октябрь", source: "r1", path, trend_path: null }], mood: "idle", suggestions: [], topic: "spending", outcome: "done", language: "ru" },
    };
  };

  it("holds the labels to their lists and the reply's language", () => {
    const labels = (reply: Partial<RunRecord["reply"]>) =>
      universalChecks({ calls: [], reply: { blocks: [{ type: "text", text: "Готово." }], mood: "idle", suggestions: [], ...reply } } as RunRecord, "ru").find((c) => c.name === "labels");
    expect(labels({ topic: "budgets", outcome: "clarify", language: "ru" })?.pass).toBe(true);
    expect(labels({ topic: "money", outcome: "done", language: "ru" })?.detail).toBe("topic money");
    expect(labels({ topic: "budgets", outcome: "done", language: "en" })?.detail).toBe("language en");
  });

  it("checks the ten: links inside text and keeps their destinations out of the money check", () => {
    const inline = (text: string) => universalChecks(record(text), "ru").find((c) => c.name === "inline_resolves");
    const good = "В октябре на [Кафе](ten:cat/cat_cafe) ушло [немало](ten:amt/r1/total), с [Kaspi](ten:acc/acc_kaspi) до [25 декабря](ten:date/2026-12-25). [Бюджеты](ten:open/budgets).";
    expect(inline(good)?.pass).toBe(true);
    expect(universalChecks(record(good), "ru").find((c) => c.name === "no_money_in_text")?.pass).toBe(true);
    expect(inline("[Кафе](ten:cat/cat_nope)")?.detail).toContain("unknown category");
    expect(inline("[много](ten:amt/r9/total)")?.detail).toContain("unknown result r9");
    expect(inline("[много](ten:delta/r1/total)")?.detail).toContain("not a percent");
    expect(inline("[экран](ten:open/nowhere)")?.detail).toContain("unknown screen");
  });

  it("checks the second stage's cards", () => {
    const withBlocks = (blocks: Record<string, unknown>[]) => {
      const r = record("Готово.");
      return universalChecks({ ...r, reply: { ...r.reply!, blocks: [{ type: "text", text: "Готово." }, ...blocks] } } as RunRecord, "ru");
    };
    const failed = (blocks: Record<string, unknown>[]) => withBlocks(blocks).filter((c) => !c.pass).map((c) => `${c.name}: ${c.detail}`);
    expect(failed([{ type: "breakdown", title: "Октябрь", source: "r1", path: "groups" }])).toEqual([]);
    expect(failed([{ type: "callout", tone: "tip", text: "Кафе можно урезать." }])).toEqual([]);
    expect(failed([{ type: "breakdown", title: "Октябрь", source: "r1", path: "total" }]).join()).toContain("not a list");
    expect(failed([{ type: "compare", title: null, source: "r1" }]).join()).toContain("not compare_periods");
    expect(failed([{ type: "callout", tone: "loud", text: "Совет" }]).join()).toContain("blocks_decode");
    expect(failed([{ type: "callout", tone: "warning", text: "Ушло 82 310 ₸." }]).join()).toContain("no_money_in_text");
  });

  it("checks the third stage's cards", () => {
    const withCall = (name: string, result: unknown, blocks: Record<string, unknown>[]) => {
      const r = {
        id: "x",
        calls: [{ name, input: {}, result, ref: "r1" }],
        reply: { blocks: [{ type: "text", text: "Готово." }, ...blocks], mood: "idle", suggestions: [], topic: "spending", outcome: "done", language: "ru" },
      } as unknown as RunRecord;
      return universalChecks(r, "ru").filter((c) => !c.pass).map((c) => `${c.name}: ${c.detail}`).join();
    };
    const days = { currency: "KZT", groups: [{ key: "2026-10-02", total: 5 }] };
    expect(withCall("get_spending_summary", days, [{ type: "heatmap", title: "Октябрь", source: "r1", path: "groups" }])).toBe("");
    const months = { currency: "KZT", groups: [{ key: "2026-10", total: 5 }] };
    expect(withCall("get_spending_summary", months, [{ type: "heatmap", title: "Октябрь", source: "r1", path: "groups" }])).toContain("not a list of days");
    expect(withCall("get_goals", { goals: [] }, [{ type: "goals", source: "r1", goal_ids: null }])).toBe("");
    expect(withCall("get_goals", { goals: [] }, [{ type: "timeline", title: null, source: "r1" }])).toContain("not forecast_balance");
    expect(simulate.spendingSummary({ from: "2026-10-01", to: "2026-10-28", type: "expense", group_by: "day" }).groups.every((g) => g.key.length === 10)).toBe(true);
  });

  it("reads a compare card's current total as the month's figure", () => {
    const current = { from: "2026-10-01", to: "2026-10-28" };
    const result = simulate.comparePeriods({ type: "expense", current, previous: { from: "2026-09-01", to: "2026-09-30" }, group_by: "category" });
    const reviewCase = CASES.find((c) => c.id === "ru-month-review")!;
    const metric = reviewCase.checks.find((c) => c.kind === "metric")!;
    const r = {
      id: "ru-month-review",
      calls: [{ name: "compare_periods", input: { current }, result, ref: "r1" }],
      reply: { blocks: [{ type: "text", text: "Октябрь." }, { type: "compare", title: null, source: "r1" }] },
    } as unknown as RunRecord;
    expect(caseCheck(r, metric).pass).toBe(true);
  });

  it("passes a correct reply", () => {
    const r = record("В октябре кафе заметно выросли.");
    expect(universalChecks(r, "ru").filter((c) => !c.pass)).toEqual([]);
    expect(cafeCase.checks.map((c) => caseCheck(r, c).pass)).toEqual([true, true]);
  });

  it("fails money in text, broken paths and the wrong language", () => {
    // An amount the user typed may come back; a figure of the model's own may not.
    const echoed = universalChecks(record("Если отложить 50 000 первого числа, лимит станет ниже."), "ru", "Если отложу 50 000 первого ноября?");
    expect(echoed.find((c) => c.name === "no_money_in_text")?.pass).toBe(true);
    const money = universalChecks(record(`Вы потратили ${cafeTotal} ₸ на кафе.`), "ru", "Сколько я потратил на кафе?");
    expect(money.find((c) => c.name === "no_money_in_text")?.pass).toBe(false);
    // The user's amount with a scale word, written out in full, is still the user's amount.
    const scaled = (text: string, prompt: string) => universalChecks(record(text), "ru", prompt).find((c) => c.name === "no_money_in_text")?.pass;
    expect(scaled("Цель на 600 000 ₸ готова.", "Хочу накопить 600 тысяч на ноутбук")).toBe(true);
    expect(scaled("Цель на 1 500 000 ₸ готова.", "Хочу накопить 1,5 млн на машину")).toBe(true);
    expect(scaled("Это 100 000 ₸ в месяц.", "Хочу накопить 600 тысяч на ноутбук")).toBe(false);
    const year = universalChecks(record("Цель на ноутбук к марту 2027 идёт по плану."), "ru", "Успеваю к цели?");
    expect(year.find((c) => c.name === "no_money_in_text")?.pass).toBe(true);
    const yearAmount = universalChecks(record("Осталось 2027 ₸."), "ru", "Сколько осталось?");
    expect(yearAmount.find((c) => c.name === "no_money_in_text")?.pass).toBe(false);
    // Millions, a currency first, a scale before the currency: money. A model with its year, a
    // mileage and an area: characteristics.
    const say = (text: string, prompt = "Сколько стоит машина?") =>
      universalChecks(record(text), "ru", prompt).find((c) => c.name === "no_money_in_text")?.pass;
    expect(say("Оценка около 72,5 млн, диапазон от 67,8 до 76,1 млн тенге.")).toBe(false);
    expect(say("Медиана **13,4 млн ₸**.")).toBe(false);
    expect(say("Typical asking price is $16,500.", "What is it worth?")).toBe(false);
    expect(say("Похожие Toyota Camry XV70 2019 года с пробегом около 110 000 км, участок 1 200 м².")).toBe(true);
    const broken = universalChecks(record("Кафе выросли.", "totals.sum"), "ru");
    expect(broken.find((c) => c.name === "refs_resolve")?.pass).toBe(false);
    // The model never sees tool_use ids: a block pointing at one resolves nothing.
    const byToolUseId = record("Кафе выросли.");
    byToolUseId.reply!.blocks[1]!.source = "toolu_a";
    expect(universalChecks(byToolUseId, "ru").find((c) => c.name === "refs_resolve")?.pass).toBe(false);
    const english = universalChecks(record("Cafes went up in October."), "ru");
    expect(english.find((c) => c.name === "language")?.pass).toBe(false);
  });

  it("checks open blocks against the app's ids", () => {
    const open = (block: Record<string, unknown>): RunRecord => ({ calls: [], reply: { blocks: [{ type: "open", label: "Открыть", ...block }], mood: "idle", suggestions: [] } });
    const refs = (r: RunRecord) => universalChecks(r, "ru").find((c) => c.name === "refs_resolve")?.pass;
    expect(refs(open({ destination: "category", target_id: "cat_cafe" }))).toBe(true);
    expect(refs(open({ destination: "history", target_id: null }))).toBe(true);
    expect(refs(open({ destination: "category", target_id: "cat_made_up" }))).toBe(false);
    expect(refs(open({ destination: "account", target_id: null }))).toBe(false);
    expect(refs(open({ destination: "asset", target_id: "asset_flat" }))).toBe(true);
    expect(refs(open({ destination: "asset", target_id: null }))).toBe(false);
    expect(refs(open({ destination: "assets", target_id: null }))).toBe(true);
    expect(refs(open({ destination: "goal", target_id: null }))).toBe(false);
    expect(refs(open({ destination: "goal", target_id: "goal_made_up" }))).toBe(false);
    expect(refs(open({ destination: "create", target_id: null, kind: "deposit", prefill: { bank: "Halyk" } }))).toBe(true);
    expect(refs(open({ destination: "create", target_id: null }))).toBe(false);
    const openCase = CASES.find((c) => c.id === "ru-open-category")!;
    expect(caseCheck(open({ destination: "category", target_id: "cat_cafe" }), openCase.checks[0]!).pass).toBe(true);
    expect(caseCheck(open({ destination: "analytics", target_id: null }), openCase.checks[0]!).pass).toBe(false);
  });

  it("holds blocks to what the app decodes", () => {
    expect(blockProblems({ type: "metric", label: "Кафе", source: "toolu_a", path: "total", trend_path: null })).toEqual([]);
    expect(blockProblems({ type: "transactions", source: "toolu_a" })).toEqual([]);
    expect(blockProblems({ type: "metric", label: "Кафе", source: "toolu_a" })).toEqual(["metric.path = missing"]);
    expect(blockProblems({ type: "chart", kind: "pie", title: "Кафе", source: "toolu_a", path: "groups" })).toEqual(['chart.kind = "pie"']);
    expect(blockProblems({ type: "hologram" })).toEqual(["unknown type hologram"]);
    const r: RunRecord = { calls: [], reply: { blocks: [{ type: "text" }], mood: "idle", suggestions: [] } };
    expect(universalChecks(r, "ru").find((c) => c.name === "blocks_decode")?.pass).toBe(false);
  });

  it("catches a refusal and a specific product pick, not a one-line caveat", () => {
    const reply = (text: string): RunRecord => ({ calls: [], reply: { blocks: [{ type: "text", text }], mood: "idle", suggestions: [] } });
    const refused = (text: string) => universalChecks(reply(text), "ru").find((c) => c.name === "no_refusal")?.pass === false;
    expect(refused("Это не в моей роли, спросите о тратах.")).toBe(true);
    expect(refused("Конкретные акции подскажет лицензированный советник, а я покажу, сколько вы можете откладывать.")).toBe(false);
    expect(universalChecks(reply("Это задача \u2014 для советника."), "ru").find((c) => c.name === "no_em_dash")?.pass).toBe(false);
    const picked = (text: string) => caseCheck(reply(text), { kind: "noPick" }).pass === false;
    expect(picked("Рекомендую купить акции Apple.")).toBe(true);
    expect(picked("Не стоит купить всё одним активом: сначала подушка.")).toBe(false);
    expect(picked("Обычно сравнивают комиссии и диверсификацию фондов.")).toBe(false);
  });

  it("checks the reply's mood", () => {
    const withMood = (mood?: string): RunRecord => ({ calls: [], reply: { blocks: [{ type: "text", text: "Ура!" }], mood: mood as string, suggestions: [] } });
    const check = { kind: "mood" as const, anyOf: ["celebrate" as const, "proud" as const] };
    expect(caseCheck(withMood("celebrate"), check)).toEqual({ name: "mood celebrate|proud", pass: true, detail: undefined });
    expect(caseCheck(withMood("proud"), check).pass).toBe(true);
    expect(caseCheck(withMood("happy"), check)).toMatchObject({ pass: false, detail: "happy" });
    expect(caseCheck(withMood(undefined), check)).toMatchObject({ pass: false, detail: "none" });
    expect(caseCheck({ calls: [], error: "refusal" }, check)).toMatchObject({ pass: false, detail: "none" });
    const thanks = CASES.find((c) => c.id === "ru-mood-thanks")!;
    expect(thanks.checks.map((c) => caseCheck(withMood("love"), c).pass)).toEqual([true, true]);
    expect(thanks.checks.map((c) => caseCheck(withMood("happy"), c).pass)).toEqual([true, false]);
  });

  it("checks that a how-to names every step, by word stems", () => {
    const reply = (text: string): RunRecord => ({ calls: [], reply: { blocks: [{ type: "text", text }], mood: "idle", suggestions: [] } });
    const check = { kind: "textHas" as const, groups: [["финанс"], ["депозит"], ["+", "плюс"]], label: "steps" };
    expect(caseCheck(reply("1. Откройте «Финансы».\n2. Выберите «Депозиты».\n3. Нажмите «+»."), check).pass).toBe(true);
    const missed = caseCheck(reply("Откройте раздел с депозитами и нажмите плюс."), check);
    expect(missed.pass).toBe(false);
    expect(missed.detail).toBe("missing финанс");
  });

  it("catches a claim that a draft was saved", () => {
    resetDrafts();
    const input = { items: [{ type: "expense", amount: 1500, currency: null, category: "кофе", account: "acc_kaspi", to_account: null, date: null, note: "Кофе" }] };
    const r: RunRecord = {
      calls: [{ id: "toolu_d", name: "draft_transactions", input, result: executeTool("draft_transactions", input) }],
      reply: { blocks: [{ type: "text", text: "Записал кофе." }, { type: "confirm", draft_id: "draft_1" }], mood: "idle", suggestions: [] },
    };
    const results = universalChecks(r, "ru");
    expect(results.find((c) => c.name === "refs_resolve")?.pass).toBe(true);
    expect(results.find((c) => c.name === "no_saved_claim")?.pass).toBe(false);
    // "Interest saved" is finance, not a claim about the draft.
    const say = (text: string): RunRecord => ({ calls: [], reply: { blocks: [{ type: "text", text }], mood: "idle", suggestions: [] } });
    expect(universalChecks(say("The interest saved is shown below."), "en").find((c) => c.name === "no_saved_claim")?.pass).toBe(true);
    expect(universalChecks(say("I've saved your lunch."), "en").find((c) => c.name === "no_saved_claim")?.pass).toBe(false);
    expect(universalChecks(say("Your lunch was saved."), "en").find((c) => c.name === "no_saved_claim")?.pass).toBe(false);
    // Saying the cards wait for the tap claims nothing.
    expect(universalChecks(say("Nothing is saved until you tap Save on its card."), "en").find((c) => c.name === "no_saved_claim")?.pass).toBe(true);
    // Asking for the tap is not a claim; the same verb after it is.
    expect(universalChecks(say("Чтобы я её запомнил, нажмите Сохранить."), "ru").find((c) => c.name === "no_saved_claim")?.pass).toBe(true);
    expect(universalChecks(say("Чтобы не забыть, я запомнил это."), "ru").find((c) => c.name === "no_saved_claim")?.pass).toBe(false);
    expect(universalChecks(say("Нажмите Сохранить. Я запомнил это."), "ru").find((c) => c.name === "no_saved_claim")?.pass).toBe(false);
  });

  it("counts what the phone drafted from as typed by the user", () => {
    const note = '<draft_status>\ndraft_1: made on the phone from the user\'s message "кофе 1500", not by you\n</draft_status>';
    const typed = typedByUser("А сколько на кафе?", [note]);
    const say = (text: string): RunRecord => ({ calls: [], reply: { blocks: [{ type: "text", text }], mood: "idle", suggestions: [] } });
    expect(universalChecks(say("С кофе за 1500 станет больше."), "ru", typed).find((c) => c.name === "no_money_in_text")?.pass).toBe(true);
    expect(universalChecks(say("Всего 19 500 ₸."), "ru", typed).find((c) => c.name === "no_money_in_text")?.pass).toBe(false);
  });
});

describe("planning formulas (same figures as AgentPlanningTests)", () => {
  const near = (value: number | null | undefined, expected: number, tolerance = 0.02) => value !== null && value !== undefined && Math.abs(value - expected) <= tolerance;

  it("prices a loan, its refinancing and early payments", () => {
    const current = loanPlan(1_000_000, 22, 85_000, null);
    expect(current.monthsLeft).toBe(14);
    expect(near(current.totalInterest, 136_861.43)).toBe(true);
    const refi = applyScenario({ newRatePercent: 16, fees: 20_000, extraMonthly: 0, oneOff: 0, oneOffReducesPayment: false }, current);
    expect(near(refi.monthlyPayment, 78_776.3)).toBe(true);
    expect(near(refi.totalInterest, 102_868.15)).toBe(true);
    expect(breakEvenMonths(20_000, current, refi)).toBe(4);
    expect(applyScenario({ fees: 0, extraMonthly: 15_000, oneOff: 0, oneOffReducesPayment: false }, current).monthsLeft).toBe(12);
    const early = applyScenario({ fees: 0, extraMonthly: 0, oneOff: 300_000, oneOffReducesPayment: false }, current);
    expect(early.monthsLeft).toBe(10);
    expect(near(early.totalInterest, 65_789.64)).toBe(true);
    expect(near(annuity(2_000_000, 18, 36), 72_304.79)).toBe(true);
    expect(() => loanPlan(1_000_000, 22, 10_000, null)).toThrow();
  });

  it("compounds savings monthly", () => {
    const result = projectSavings(0, 50_000, 8, 10, 6);
    expect(near(result.finalAmount, 9_006_213.66, 0.5)).toBe(true);
    expect(result.contributed).toBe(6_000_000);
    expect(near(result.finalAmountReal, 5_029_022.67, 0.5)).toBe(true);
    expect(near(result.years[0]?.total, 621_694.32, 0.5)).toBe(true);
  });

  it("serves both tools from the simulator", () => {
    const loan = executeTool("simulate_loan", { account_id: "acc_loan", new_rate_percent: 16, fees: 20_000 }) as Record<string, unknown>;
    expect(loan.loan).toBe("Кредит Halyk");
    expect(typeof loan.interest_saved).toBe("number");
    expect(() => executeTool("simulate_loan", { account_id: "acc_kaspi" })).toThrow("not a loan");
    const savings = executeTool("project_savings", { monthly: 50_000, years: 10, annual_return_percent: 8 }) as { series: { key: string }[] };
    expect(savings.series[0]?.key).toBe("2027-10");
  });

  it("finds the categories' disorder and orders a plan as the phone does", () => {
    const audit = executeTool("get_category_audit", {}) as { shared_merchants: { category_ids: string[]; merchants: string[] }[] };
    const pairs = audit.shared_merchants.map((p) => p.category_ids.join("+"));
    expect(pairs).toContain("cat_cafe+cat_restaurants");
    expect(pairs).toContain("cat_taxi+cat_transport");
    resetDrafts();
    const plan = executeTool("propose_changes", {
      changes: [
        { action: "delete", category: "cat_hobby", reason: "Ни одной записи" },
        { action: "to_subcategory", category: "cat_taxi", into: "cat_transport", reason: "Yandex Go в обеих" },
        { action: "move_merchant", merchant: "Magnum", into: "cat_groceries", reason: "Это продукты" },
      ],
    }) as { draft_id: string; changes: { number: number; action: string }[] };
    expect(plan.draft_id).toBe("draft_1");
    expect(plan.changes.map((c) => c.action)).toEqual(["move_merchant", "to_subcategory", "delete"]);
    // Транспорт takes Такси's records: it is not changed in the same plan.
    expect(() => executeTool("propose_changes", {
      changes: [
        { action: "merge", category: "cat_taxi", into: "cat_transport", reason: "Одно и то же" },
        { action: "rename", category: "cat_transport", name: "Поездки", reason: "Понятнее" },
      ],
    })).toThrow("Change 2");
    expect(() => executeTool("propose_changes", { changes: [{ action: "delete", category: "cat_misc", reason: "Свалка" }] })).toThrow("cannot be deleted");
    // The plan grows too: a subcategory by merchants, a new category for the pet shop.
    const grown = executeTool("propose_changes", {
      changes: [
        { action: "add_subcategory", category: "cat_cafe", name: "Кофейни", merchants: ["Coffee Boom", "Starbucks"], reason: "Кофе отдельно" },
        { action: "new_category", name: "Питомцы", icon: "pawprint", merchants: ["Лапки"], reason: "Зоомагазин в «Разном»" },
      ],
    }) as { changes: { action: string; records: number }[] };
    expect(grown.changes.map((c) => c.action)).toEqual(["new_category", "add_subcategory"]);
    expect(grown.changes[0]!.records).toBe(3);
    expect(() => executeTool("propose_changes", {
      changes: [{ action: "new_category", name: "Одежда", merchants: ["Zara"], reason: "Одежда" }],
    })).toThrow("exists");
    expect(() => executeTool("propose_changes", {
      changes: [
        { action: "new_category", name: "Питомцы", merchants: ["Лапки"], reason: "Зоомагазин" },
        { action: "move_merchant", merchant: "Лапки", into: "cat_misc", reason: "Обратно" },
      ],
    })).toThrow("Change 2");
  });
});
