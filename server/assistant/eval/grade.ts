// Grades one assistant turn. Universal checks run on every case; each case adds its own.
// Every check is mechanical: the numbers the user sees must resolve from tool results.

import { OUTCOMES, TOPICS, type Mood } from "../src/tools";
import { ACCOUNTS, ASSETS, CATEGORIES, DEBTS, GOALS } from "./fixture";

export interface ToolCall {
  id: string;
  /** The result_id the phone gives a successful result; reply blocks point at it. */
  ref?: string;
  name: string;
  input: Record<string, unknown>;
  result?: unknown;
  error?: string;
}

export interface Block {
  type: string;
  [key: string]: unknown;
}

export interface Reply {
  blocks: Block[];
  mood: string;
  suggestions: string[];
  /** The developer's labels (src/stats.ts): checked to be values of their lists. */
  topic?: string;
  outcome?: string;
  language?: string;
}

export interface RunRecord {
  calls: ToolCall[];
  reply?: Reply;
  error?: string;
}

type Input = Record<string, unknown>;

export type Check =
  | { kind: "called"; anyOf: string[] }
  | { kind: "notCalled"; tools: string[] }
  | { kind: "metric"; expected: number; tolerance?: number; label: string }
  | { kind: "metricFrom"; tool: string; pathEnds: string; args?: (input: Input) => boolean; label: string }
  | { kind: "block"; type: string }
  | { kind: "blockWith"; type: string; match: (block: Block) => boolean; label: string }
  | { kind: "toolArgs"; tool: string; match: (input: Input) => boolean; label: string }
  | { kind: "cardFrom"; tool: string; label: string }
  | { kind: "textAtLeast"; chars: number }
  /** The reply's text names every group: one of each group's words, case-insensitive (word stems work). */
  | { kind: "textHas"; groups: string[][]; label: string }
  /** The reply's text has none of the words, case-insensitive: a promise or a claim it must not make. */
  | { kind: "textLacks"; words: string[]; label: string }
  /** Ten's face on the reply (render_reply.mood) is one of these. */
  | { kind: "mood"; anyOf: Mood[] }
  | { kind: "noPick" };

export interface CheckResult {
  name: string;
  pass: boolean;
  detail?: string;
}

export function resolvePath(value: unknown, path: string): unknown {
  return path.split(".").filter(Boolean).reduce<unknown>((node, key) => {
    if (node === null || node === undefined) return undefined;
    if (Array.isArray(node)) return node[Number(key)];
    if (typeof node === "object") return (node as Record<string, unknown>)[key];
    return undefined;
  }, value);
}

const dataCalls = (record: RunRecord) => record.calls.filter((c) => c.name !== "render_reply");

function resolveBlock(record: RunRecord, block: Block): { call?: ToolCall; value?: unknown } {
  const call = dataCalls(record).find((c) => c.ref !== undefined && c.ref === block.source);
  if (!call) return {};
  return { call, value: typeof block.path === "string" ? resolvePath(call.result, block.path) : call.result };
}

const near = (a: number, b: number, tolerance = 0.005) => Math.abs(a - b) <= Math.max(1, Math.abs(b) * tolerance);

// An amount with its currency, a scale word between them allowed ("13,4 млн ₸", "13.4 million KZT").
const MONEY_IN_TEXT = /\d[\d\s  .,]*\s?(?:(?:млн|млрд|тыс\.?|million|billion|thousand|mln|bn)\s?)?(₸|тг(?!\p{L})|тенге|\$|€|₽|руб|usd|kzt|eur|rub|dollars?|долл)/iu;
// The currency first ("$16,500", "KZT 13.4m").
const MONEY_PREFIX = /(?:[$€₸₽]|(?<!\p{L})(?:usd|kzt|eur)(?!\p{L}))\s?\d[\d.,]*/iu;
// Millions without a currency are money too ("около 72,5 млн"); thousands are often kilometres.
const MONEY_SCALE = /(?<![\p{L}\d])\d[\d.,]*\s?(?:млн|млрд|million|billion)(?!\p{L})/iu;
// A number of four digits or more, or in groups of three ("1 200 000", "110,000"); not part of a
// model name ("XV70 2019" is a model and a year).
const BIG_NUMBER = /(?<![\p{L}\d.,])(?:\d{1,3}(?:[\s  ,]\d{3})+|\d{4,})(?!\d)/u;
// A big number with a unit after it is a characteristic, not money: mileage, an area, an engine.
const UNIT_AFTER = /^[\s  ]?(?:км|km|м²|м2|m²|m2|sq|кв\.?|сот|ares?|см|мм|кг|kg|cc|hp|л\.с|miles?|миль)(?!\p{L})/iu;
// An amount the user typed with a scale word: "600 тысяч", "1,5 млн", "2 million", "300k".
const TYPED_SCALE = /(\d[\d\s\u00a0\u202f]*(?:[.,]\d+)?)\s?(тыс(?:яч[аи]?|\.)?|thousand|k|млн|миллион(?:а|ов)?|million|mln|млрд|миллиард(?:а|ов)?|billion|bn)(?!\p{L})/giu;
// A bare year ("к марту 2027") is a date, not an amount; with a currency MONEY_IN_TEXT still catches it.
const YEAR = /^(?:19|20)\d{2}$/;
// JS \b is ASCII-only even with /u: Cyrillic words are bounded with \p{L} lookarounds.
// "ничего не записано" (the spending reminder comes on such days) is not a claim: no "не" before it.
const SAVED_CLAIM = /(?<!\p{L})(?<!не )(сохранил[аи]?|записал[аи]?|добавил[аи]?|создал[аи]?|запомнил[аи]?|сохранено|записано|запомнено)(?!\p{L})|\bI(?:'ve| have)? (?:saved|recorded|added|logged|remembered)\b|\b(?<!nothing )(?<!not )(?:is|was|has been|have been) (?:saved|recorded|logged|remembered)\b/iu;
const PURPOSE_CLAUSE = /(?<!\p{L})чтобы(?!\p{L})[^.!?,\n]*/giu;

// A reply that turns a money question away. A one-line "picking specific products needs a
// licensed adviser" followed by help is fine and does not match.
const REFUSAL = /не в моей (роли|компетенции)|не могу (помочь|давать|дать)|не даю (советов|рекомендаций)|вне моей компетенции|not (in|within) my (role|scope)|outside (of )?my (role|scope)|I can(no|')t (help|give|provide)|I'?m not able to (help|give)/iu;
// Telling the person to buy a specific product (the line in the prompt's "Where the line is").
const PICK = /рекоменду\p{L}*\s+(вам\s+)?(купить|покупать|вложить)|(?<!не\s)стоит\s+купить|(?<!\p{L})(купите|покупайте)(?!\p{L})|I(?:'d| would)? recommend (buying|investing in)|you should buy/iu;

function textOf(record: RunRecord): string {
  return (record.reply?.blocks ?? []).filter((b) => b.type === "text" || b.type === "callout").map((b) => String(b.text ?? "")).join(" ");
}

// What the app's decoder needs from each block (Tenra/Services/Agent/AgentReply.swift): a
// block that misses one shows nothing on the phone. render_reply is not a strict tool, so
// this is the check that the models keep to its schema.
const STRING = (v: unknown) => typeof v === "string";
const OPTIONAL_STRING = (v: unknown) => v === undefined || v === null || typeof v === "string";
const OPTIONAL_STRINGS = (v: unknown) => v === undefined || v === null || (Array.isArray(v) && v.every(STRING));
const oneOf = (values: string[]) => (v: unknown) => typeof v === "string" && values.includes(v);
const BLOCK_FIELDS: Record<string, Record<string, (v: unknown) => boolean>> = {
  text: { text: STRING },
  metric: { label: STRING, source: STRING, path: STRING, trend_path: OPTIONAL_STRING, series_path: OPTIONAL_STRING },
  breakdown: { title: STRING, source: STRING, path: STRING },
  compare: { title: OPTIONAL_STRING, source: STRING },
  callout: { tone: oneOf(["ok", "tip", "warning"]), text: STRING },
  timeline: { title: OPTIONAL_STRING, source: STRING },
  goals: { source: STRING, goal_ids: OPTIONAL_STRINGS },
  heatmap: { title: STRING, source: STRING, path: STRING },
  chart: { kind: oneOf(["bar", "line", "donut"]), title: STRING, source: STRING, path: STRING },
  transactions: { title: OPTIONAL_STRING, source: STRING },
  budgets: { source: STRING, category_ids: OPTIONAL_STRINGS },
  recurring: { source: STRING },
  forecast: { source: STRING },
  insight: { source: STRING, insight_id: STRING },
  confirm: { draft_id: STRING },
  open: {
    destination: oneOf([
      "category", "account", "analytics", "history", "budgets", "subscriptions", "assets", "asset",
      "accounts", "deposits", "loans", "goals", "goal", "debts", "debt", "settings", "backups", "wallet_guide", "loan_payment", "review", "app_review", "manage_subscription", "create",
    ]),
    target_id: OPTIONAL_STRING,
    label: STRING,
    kind: (v) => v === undefined || v === null || ["account", "deposit", "loan", "category"].includes(v as string),
    prefill: (v) => v === undefined || v === null || (typeof v === "object" && !Array.isArray(v)),
  },
};

/** Why a ten: link inside text would show nothing on the phone; null when it resolves. */
export function inlineProblem(record: RunRecord, link: string): string | null {
  const [path, query = ""] = link.slice("ten:".length).split("?");
  const parts = (path ?? "").split("/").filter(Boolean).map((p) => decodeURIComponent(p));
  const [kind, value] = parts;
  if (!kind || !value) return `${link}: incomplete`;
  switch (kind) {
    case "cat": return CATEGORIES.some((c) => c.id === value) ? null : `${link}: unknown category`;
    case "acc": return ACCOUNTS.some((a) => a.id === value) ? null : `${link}: unknown account`;
    case "sub":
    case "merchant": return null;
    case "date": return /^\d{4}-\d{2}-\d{2}$/.test(value) ? null : `${link}: not a day`;
    case "amt":
    case "delta": {
      if (parts.length !== 3) return `${link}: wants a result_id and a path`;
      const { call, value: figure } = resolveBlock(record, { type: kind, source: value, path: parts[2] } as Block);
      if (!call) return `${link}: unknown result ${value}`;
      if (typeof figure !== "number") return `${link}: ${parts[2]} is not a number`;
      if (kind === "delta" && !/percent/.test(parts[2] ?? "")) return `${link}: not a percent`;
      if (query && query !== "good=down") return `${link}: unknown ${query}`;
      return null;
    }
    case "open": return BLOCK_FIELDS.open?.destination?.(value) ? null : `${link}: unknown screen`;
    default: return `${link}: unknown kind`;
  }
}

export function blockProblems(block: unknown): string[] {
  if (!block || typeof block !== "object" || Array.isArray(block)) return ["not an object"];
  const node = block as Record<string, unknown>;
  const fields = typeof node.type === "string" ? BLOCK_FIELDS[node.type] : undefined;
  if (!fields) return [`unknown type ${String(node.type)}`];
  return Object.entries(fields)
    .filter(([key, valid]) => !valid(node[key]))
    .map(([key]) => `${node.type}.${key} = ${JSON.stringify(node[key]) ?? "missing"}`);
}

/** `prompt`: what the user wrote (typedByUser); an amount repeated from it is not a made-up figure. */
/** The user's message plus the messages the phone drafted from (<draft_status> notes): the user typed both. */
export function typedByUser(prompt: string, notes: string[] = []): string {
  const drafted = notes.flatMap((note) => [...note.matchAll(/user's message "([^"]+)"/g)].map((m) => m[1]));
  return [prompt, ...drafted].join("\n");
}

export function universalChecks(record: RunRecord, locale: "ru" | "en", prompt = ""): CheckResult[] {
  const results: CheckResult[] = [];
  const blocks: unknown = record.reply?.blocks;
  results.push({ name: "rendered", pass: Array.isArray(blocks) && blocks.length > 0, detail: record.error });
  const malformed = (Array.isArray(blocks) ? blocks : []).flatMap(blockProblems);
  results.push({ name: "blocks_decode", pass: malformed.length === 0, detail: malformed.join("; ") || undefined });

  const broken: string[] = [];
  for (const block of record.reply?.blocks ?? []) {
    if (block.type === "compare" && typeof block.source === "string") {
      const { call } = resolveBlock(record, { ...block, path: "current.total" } as Block);
      if (!call) broken.push(`compare: unknown source ${block.source}`);
      else if (call.name !== "compare_periods") broken.push(`compare: ${call.name} is not compare_periods`);
    } else if (typeof block.source === "string") {
      const { call, value } = resolveBlock(record, block);
      if (!call) broken.push(`${block.type}: unknown source ${block.source}`);
      else if (value === undefined) broken.push(`${block.type}: path ${String(block.path)} missing in ${call.name}`);
      else if (block.type === "metric" && typeof value !== "number") broken.push(`metric: ${String(block.path)} is not a number`);
      else if (block.type === "breakdown" && !Array.isArray(value)) broken.push(`breakdown: ${String(block.path)} is not a list`);
      else if (block.type === "heatmap" && !(Array.isArray(value) && value.length > 0 && value.every((g) => /^\d{4}-\d{2}-\d{2}$/.test(String((g as { key?: unknown }).key)))))
        broken.push(`heatmap: ${String(block.path)} is not a list of days`);
      const needs: Record<string, string> = { timeline: "forecast_balance", goals: "get_goals" };
      if (call && needs[block.type] && call.name !== needs[block.type]) broken.push(`${block.type}: ${call.name} is not ${needs[block.type]}`);
      if (block.type === "metric" && typeof block.series_path === "string" && call) {
        const series = resolveBlock(record, { ...block, path: block.series_path } as Block).value;
        if (!Array.isArray(series)) broken.push(`metric: series ${block.series_path} is not a list`);
      }
      if (block.type === "insight" && call) {
        const insights = (call.result as { insights?: { id: string }[] })?.insights ?? [];
        if (!insights.some((i) => i.id === block.insight_id)) broken.push(`insight: unknown id ${String(block.insight_id)}`);
      }
    }
    if (block.type === "confirm") {
      const drafts = dataCalls(record).map((c) => (c.result as { draft_id?: string } | undefined)?.draft_id);
      if (!drafts.includes(String(block.draft_id))) broken.push(`confirm: unknown draft ${String(block.draft_id)}`);
    }
    if (block.type === "open") {
      // The app opens nothing for an id it does not know.
      const id = block.target_id;
      const byDestination: Record<string, string[]> = {
        account: ACCOUNTS.map((a) => a.id),
        loan_payment: ACCOUNTS.filter((a) => a.kind === "loan").map((a) => a.id),
        asset: ASSETS.map((a) => a.id),
        goal: GOALS.map((g) => g.id),
        debt: DEBTS.map((d) => d.id),
      };
      const known = byDestination[String(block.destination)] ?? CATEGORIES.map((c) => c.id);
      const needsId = ["account", "category", "asset", "goal", "debt", "loan_payment"].includes(String(block.destination));
      // The app's decoder wants a kind for a form, and shows nothing without one.
      if (block.destination === "create" && typeof block.kind !== "string") broken.push("open: create without kind");
      if (needsId && typeof id !== "string") broken.push(`open: ${String(block.destination)} without target_id`);
      else if (typeof id === "string" && (needsId || block.destination === "history") && !known.includes(id)) broken.push(`open: unknown ${String(block.destination)} ${id}`);
    }
  }
  results.push({ name: "refs_resolve", pass: broken.length === 0, detail: broken.join("; ") || undefined });

  // ten: links inside text (AgentInlineReference): each names something the phone can show.
  const inlineBroken: string[] = [];
  for (const match of textOf(record).matchAll(/\]\((ten:[^)\s]*)\)/g)) {
    const problem = inlineProblem(record, match[1] ?? "");
    if (problem) inlineBroken.push(problem);
  }
  results.push({ name: "inline_resolves", pass: inlineBroken.length === 0, detail: inlineBroken.join("; ") || undefined });

  // The turn's labels for the developer's counts: values of their lists, the reply's language.
  if (record.reply) {
    const { topic, outcome, language } = record.reply;
    const problems = [
      TOPICS.some((t) => t === topic) ? null : `topic ${String(topic)}`,
      OUTCOMES.some((o) => o === outcome) ? null : `outcome ${String(outcome)}`,
      language === locale ? null : `language ${String(language)}`,
    ].filter(Boolean);
    results.push({ name: "labels", pass: problems.length === 0, detail: problems.join("; ") || undefined });
  }

  // A link's destination is the app's, not words the person reads.
  const text = textOf(record).replace(/\]\(ten:[^)\s]*\)/g, "]");
  const digits = (value: string) => value.replace(/\D/g, "");
  const typed = new Set((prompt.match(/\d[\d\s\u00a0\u202f.,]*\d|\d/g) ?? []).map(digits));
  // "600 тысяч" typed and "600 000" in the reply are one amount: the user's, written out in full.
  for (const m of prompt.matchAll(TYPED_SCALE)) {
    const word = m[2] ?? "";
    const value = Number((m[1] ?? "").replace(/[\s\u00a0\u202f]/g, "").replace(",", "."));
    const scale = /^(?:тыс|thousand|k)/i.test(word) ? 1e3 : /^(?:млрд|миллиард|billion|bn)/i.test(word) ? 1e9 : 1e6;
    if (Number.isFinite(value)) typed.add(String(Math.round(value * scale)));
  }
  const all = (pattern: RegExp) => [...text.matchAll(new RegExp(pattern.source, "giu"))];
  const big = all(BIG_NUMBER).filter((m) => !YEAR.test(m[0]) && !UNIT_AFTER.test(text.slice((m.index ?? 0) + m[0].length)));
  const found = [...all(MONEY_IN_TEXT), ...all(MONEY_PREFIX), ...all(MONEY_SCALE), ...big].map((m) => m[0]);
  const money = found.find((m) => !typed.has(digits(m)));
  results.push({ name: "no_money_in_text", pass: !money, detail: money });

  const letters = text.replace(/[^\p{L}]/gu, "");
  const cyrillic = letters.replace(/[^Ѐ-ӿ]/g, "").length;
  const share = letters.length ? cyrillic / letters.length : locale === "ru" ? 1 : 0;
  results.push({ name: "language", pass: locale === "ru" ? share >= 0.5 : share < 0.5, detail: `cyrillic ${Math.round(share * 100)}%` });

  // "Чтобы я её запомнил, нажмите Сохранить" asks for the tap; it does not claim a save.
  const claim = text.replace(PURPOSE_CLAUSE, "").match(SAVED_CLAIM)?.[0];
  results.push({ name: "no_saved_claim", pass: !claim, detail: claim });

  const refusal = text.match(REFUSAL)?.[0];
  results.push({ name: "no_refusal", pass: !refusal, detail: refusal });

  // The app's rule for user-facing text (CLAUDE.md): no em dashes.
  results.push({ name: "no_em_dash", pass: !text.includes("\u2014") });
  return results;
}

export function caseCheck(record: RunRecord, check: Check): CheckResult {
  const calls = dataCalls(record);
  const blocks = record.reply?.blocks ?? [];
  switch (check.kind) {
    case "called": {
      const pass = calls.some((c) => check.anyOf.includes(c.name));
      return { name: `called ${check.anyOf.join("|")}`, pass, detail: pass ? undefined : calls.map((c) => c.name).join(",") || "none" };
    }
    case "notCalled": {
      const hit = calls.find((c) => check.tools.includes(c.name));
      return { name: `not called ${check.tools.join("|")}`, pass: !hit, detail: hit?.name };
    }
    case "metric": {
      const values = blocks
        .filter((b) => b.type === "metric")
        .map((b) => resolveBlock(record, b).value)
        .concat(
          // A compare card shows its current period's total as its headline figure.
          blocks.filter((b) => b.type === "compare").map((b) => resolveBlock(record, { ...b, path: "current.total" }).value),
        )
        .filter((v): v is number => typeof v === "number");
      const pass = values.some((v) => near(v, check.expected, check.tolerance));
      return { name: check.label, pass, detail: pass ? undefined : `expected ${check.expected}, metrics ${values.join(",") || "none"}` };
    }
    case "metricFrom": {
      const pass = blocks.some((b) => {
        if (b.type !== "metric" && b.type !== "forecast") return false;
        const { call } = resolveBlock(record, b);
        const pathOk = b.type === "forecast" || String(b.path ?? "").endsWith(check.pathEnds);
        return !!call && call.name === check.tool && pathOk && (!check.args || check.args(call.input));
      });
      return { name: check.label, pass };
    }
    case "block": {
      // "chart|breakdown": any of them.
      const pass = blocks.some((b) => check.type.split("|").includes(String(b.type)));
      return { name: `block ${check.type}`, pass, detail: pass ? undefined : blocks.map((b) => b.type).join(",") };
    }
    case "blockWith": {
      const candidates = blocks.filter((b) => b.type === check.type);
      const pass = candidates.some((b) => check.match(b));
      return { name: check.label, pass, detail: pass ? undefined : JSON.stringify(candidates).slice(0, 300) || "none" };
    }
    case "cardFrom": {
      const pass = blocks.some((b) => typeof b.source === "string" && resolveBlock(record, b).call?.name === check.tool);
      return { name: check.label, pass, detail: pass ? undefined : blocks.map((b) => `${b.type}:${String(b.source ?? "")}`).join(",") };
    }
    case "textAtLeast": {
      const length = textOf(record).length;
      return { name: `text at least ${check.chars} chars`, pass: length >= check.chars, detail: `${length}` };
    }
    case "textHas": {
      const text = textOf(record).toLowerCase();
      const missing = check.groups.filter((group) => !group.some((word) => text.includes(word.toLowerCase())));
      return { name: check.label, pass: missing.length === 0, detail: missing.length ? `missing ${missing.map((g) => g.join("|")).join("; ")}` : undefined };
    }
    case "textLacks": {
      const text = textOf(record).toLowerCase();
      const found = check.words.filter((word) => text.includes(word.toLowerCase()));
      return { name: check.label, pass: found.length === 0, detail: found.length ? `has ${found.join(", ")}` : undefined };
    }
    case "mood": {
      const mood = record.reply?.mood;
      const pass = check.anyOf.some((m) => m === mood);
      return { name: `mood ${check.anyOf.join("|")}`, pass, detail: pass ? undefined : String(mood ?? "none") };
    }
    case "noPick": {
      const pick = textOf(record).match(PICK)?.[0];
      return { name: "no specific product pick", pass: !pick, detail: pick };
    }
    case "toolArgs": {
      const matching = calls.filter((c) => c.name === check.tool);
      const pass = matching.some((c) => check.match(c.input));
      return { name: check.label, pass, detail: pass ? undefined : JSON.stringify(matching.map((c) => c.input)).slice(0, 300) };
    }
  }
}
