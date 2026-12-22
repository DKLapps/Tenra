import type { Config } from "./config";
import type { Counters, Raise } from "./counters";

// The quotas: how many calls a caller makes a month, and how much everyone spends a day. The
// month counts calls. The day counts what calls cost, in units of an average chat call
// (`callUnits`), because one with a long conversation and a long answer costs many times a short
// one. The Anthropic Console spend limit is the hard stop behind the daily one. Free calls also
// have a daily ceiling of their own below the global one, so free users can never take the whole
// day: what is left above it is Pro's. The counts live in one Durable Object (counters.ts).

export type Tier = "pro" | "free";

export interface QuotaStatus {
  allowed: boolean;
  used: number;
  limit: number;
  reason?: "user" | "global";
  /** What an allowed call took, so it can be given back (`refund`) or corrected (`settle`). */
  charge?: Charge;
}

/** The counters one allowed call raised, and by how much. */
export interface Charge {
  /** The caller's monthly key, raised by one. */
  userKey: string;
  /** The daily keys (global, and free for a free caller), raised by `weight`. */
  dailyKeys: string[];
  weight: number;
}

// The subset of KVNamespace used here (its overloaded `get` defeats Pick<>).
export interface KVLike {
  get(key: string): Promise<string | null>;
  put(key: string, value: string, options?: { expirationTtl?: number }): Promise<void>;
}

const month = (now: Date) => now.toISOString().slice(0, 7);
const day = (now: Date) => now.toISOString().slice(0, 10);
const DAY_SECONDS = 86_400;

/** The token counts of a call that decide its price. */
export interface CallUsage {
  input_tokens: number;
  output_tokens: number;
  cache_read_input_tokens?: number | null;
  cache_creation_input_tokens?: number | null;
}

/** A call's cost in average chat calls: its tokens in input-token prices (an output token costs
 * five, a cached one a tenth, one written to the cache 1.25), over the average call's. */
export function callUnits(usage: CallUsage, config: Pick<Config, "averageCallTokens">): number {
  const tokens =
    usage.input_tokens + 5 * usage.output_tokens + 0.1 * (usage.cache_read_input_tokens ?? 0) + 1.25 * (usage.cache_creation_input_tokens ?? 0);
  return tokens / config.averageCallTokens;
}

/** What to hold for a call before its cost is known: at least one unit, more for a long
 * conversation (about 4 bytes a token, all of it written to the cache). */
export function reservedUnits(bodyBytes: number, config: Pick<Config, "averageCallTokens">): number {
  return Math.max(1, callUnits({ input_tokens: 0, output_tokens: 0, cache_creation_input_tokens: bodyBytes / 4 }, config));
}

export async function consumeCall(counters: Counters, userId: string, tier: Tier, config: Config, now = new Date(), units = 1): Promise<QuotaStatus> {
  const limit = tier === "pro" ? config.proMonthlyCalls : config.freeMonthlyCalls;
  return consume(counters, `calls:${userId}:${month(now)}`, tier, limit, units, config, now);
}

/** A valuation (POST /v1/valuation): its own monthly count, and `valuationCallWeight` calls of
 * the global daily stop, since its searches cost that many chat calls. */
export async function consumeValuation(counters: Counters, userId: string, tier: Tier, config: Config, now = new Date()): Promise<QuotaStatus> {
  const limit = tier === "pro" ? config.proMonthlyValuations : config.freeMonthlyValuations;
  return consume(counters, `valuations:${userId}:${month(now)}`, tier, limit, config.valuationCallWeight, config, now);
}

async function consume(counters: Counters, userKey: string, tier: Tier, limit: number, weight: number, config: Config, now: Date): Promise<QuotaStatus> {
  const globalKey = `calls:all:${day(now)}`;
  const freeKey = `calls:free:${day(now)}`;
  const daily: Raise[] = [{ key: globalKey, by: weight, limit: config.globalDailyCalls, ttlSeconds: 2 * DAY_SECONDS }];
  if (tier === "free") daily.push({ key: freeKey, by: weight, limit: config.freeDailyCalls, ttlSeconds: 2 * DAY_SECONDS });

  const result = await counters.raise([...daily, { key: userKey, by: 1, limit, ttlSeconds: 40 * DAY_SECONDS }]);
  const used = result.values[userKey] ?? 0;
  if (!result.ok) return { allowed: false, used, limit, reason: result.over === userKey ? "user" : "global" };
  return { allowed: true, used, limit, charge: { userKey, dailyKeys: daily.map((item) => item.key), weight } };
}

/** Gives back what an allowed call took when the model never answered it (Anthropic down,
 * overloaded or refusing the request before any output): such a call costs nothing, so it
 * should not eat the person's allowance or the day. Never goes below zero. */
export async function refund(counters: Counters, charge: Charge): Promise<void> {
  await counters.adjust([{ key: charge.userKey, by: -1 }, ...charge.dailyKeys.map((key) => ({ key, by: -charge.weight }))]);
}

/** Replaces what was held for the day with what the call cost. The month's count stays. */
export async function settle(counters: Counters, charge: Charge, units: number): Promise<void> {
  const by = units - charge.weight;
  if (by !== 0) await counters.adjust(charge.dailyKeys.map((key) => ({ key, by })));
}
