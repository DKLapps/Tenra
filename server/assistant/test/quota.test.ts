import { describe, expect, it } from "vitest";
import { readConfig } from "../src/config";
import { callUnits, consumeCall, consumeValuation, refund, reservedUnits, settle } from "../src/quota";
import { MemoryCounters } from "./helpers";

const now = new Date("2026-10-13T12:00:00Z");

describe("consumeCall", () => {
  it("counts Pro calls per month up to the limit", async () => {
    const memory = new MemoryCounters();
    const config = readConfig({ PRO_MONTHLY_CALLS: "2" });
    expect((await consumeCall(memory.counters, "u1", "pro", config, now)).allowed).toBe(true);
    expect((await consumeCall(memory.counters, "u1", "pro", config, now)).used).toBe(2);
    const third = await consumeCall(memory.counters, "u1", "pro", config, now);
    expect(third).toMatchObject({ allowed: false, reason: "user", limit: 2 });
    // A new month starts from zero.
    expect((await consumeCall(memory.counters, "u1", "pro", config, new Date("2026-11-01T00:00:00Z"))).allowed).toBe(true);
  });

  it("gives free users nothing by default", async () => {
    const result = await consumeCall(new MemoryCounters().counters, "u2", "free", readConfig({}), now);
    expect(result).toMatchObject({ allowed: false, reason: "user", limit: 0 });
  });

  it("stops everyone at the global daily cap", async () => {
    const memory = new MemoryCounters();
    const config = readConfig({ GLOBAL_DAILY_CALLS: "1" });
    expect((await consumeCall(memory.counters, "a", "pro", config, now)).allowed).toBe(true);
    expect(await consumeCall(memory.counters, "b", "pro", config, now)).toMatchObject({ allowed: false, reason: "global" });
  });

  it("stops free callers at their daily share and keeps the rest of the day for Pro", async () => {
    const memory = new MemoryCounters();
    const config = readConfig({ GLOBAL_DAILY_CALLS: "3", FREE_DAILY_CALLS: "2", FREE_MONTHLY_CALLS: "10", PRO_MONTHLY_CALLS: "10" });
    expect((await consumeCall(memory.counters, "key:a", "free", config, now)).allowed).toBe(true);
    expect((await consumeCall(memory.counters, "key:b", "free", config, now)).allowed).toBe(true);
    // The free share is spent: a third free caller waits for tomorrow...
    expect(await consumeCall(memory.counters, "key:c", "free", config, now)).toMatchObject({ allowed: false, reason: "global" });
    // ...while a Pro customer still gets the slot left under the global stop.
    expect((await consumeCall(memory.counters, "p", "pro", config, now)).allowed).toBe(true);
    expect(await consumeCall(memory.counters, "p", "pro", config, now)).toMatchObject({ allowed: false, reason: "global" });
    // The next day starts both counters from zero.
    expect((await consumeCall(memory.counters, "key:c", "free", config, new Date("2026-10-14T00:00:00Z"))).allowed).toBe(true);
  });

  it("does not count Pro calls against the free share", async () => {
    const memory = new MemoryCounters();
    const config = readConfig({ GLOBAL_DAILY_CALLS: "10", FREE_DAILY_CALLS: "1", FREE_MONTHLY_CALLS: "10", PRO_MONTHLY_CALLS: "10" });
    for (let i = 0; i < 3; i++) expect((await consumeCall(memory.counters, "p", "pro", config, now)).allowed).toBe(true);
    expect((await consumeCall(memory.counters, "key:a", "free", config, now)).allowed).toBe(true);
  });

  it("caps the free share at the global stop", () => {
    expect(readConfig({ GLOBAL_DAILY_CALLS: "100", FREE_DAILY_CALLS: "500" }).freeDailyCalls).toBe(100);
    expect(readConfig({ GLOBAL_DAILY_CALLS: "100" }).freeDailyCalls).toBe(100);
  });

  it("weighs a free valuation in the free share", async () => {
    const memory = new MemoryCounters();
    const config = readConfig({ GLOBAL_DAILY_CALLS: "100", FREE_DAILY_CALLS: "50", FREE_MONTHLY_VALUATIONS: "5", VALUATION_CALL_WEIGHT: "40" });
    expect((await consumeValuation(memory.counters, "key:a", "free", config, now)).allowed).toBe(true);
    expect(await consumeValuation(memory.counters, "key:b", "free", config, now)).toMatchObject({ allowed: false, reason: "global" });
  });
});

describe("the day in what calls cost", () => {
  const config = readConfig({ GLOBAL_DAILY_CALLS: "10", FREE_DAILY_CALLS: "8", FREE_MONTHLY_CALLS: "100", AVERAGE_CALL_TOKENS: "10000" });

  it("weighs a call's tokens by their price", () => {
    expect(callUnits({ input_tokens: 1000, output_tokens: 1000, cache_read_input_tokens: 15_000, cache_creation_input_tokens: 2000 }, config)).toBeCloseTo(1);
    expect(callUnits({ input_tokens: 0, output_tokens: 16_000 }, config)).toBeCloseTo(8);
  });

  it("holds more for a long conversation, never less than a call", () => {
    expect(reservedUnits(2000, config)).toBe(1);
    expect(reservedUnits(256 * 1024, config)).toBeCloseTo(8.2, 1);
  });

  it("replaces what was held with the cost, and leaves the month's count", async () => {
    const memory = new MemoryCounters();
    const { charge } = await consumeCall(memory.counters, "key:a", "free", config, now, 2);
    await settle(memory.counters, charge!, 7.5);
    expect(memory.count("calls:all:2026-10-13")).toBe(7.5);
    expect(memory.count("calls:free:2026-10-13")).toBe(7.5);
    expect(memory.count("calls:key:a:2026-10")).toBe(1);
    // One more would pass the free share; a cheap one brings the day back down.
    expect(await consumeCall(memory.counters, "key:b", "free", config, now)).toMatchObject({ allowed: false, reason: "global" });
    await settle(memory.counters, { ...charge!, weight: 7.5 }, 0.4);
    expect((await consumeCall(memory.counters, "key:b", "free", config, now)).allowed).toBe(true);
  });
});

describe("calls that arrive together", () => {
  it("never pass the month's limit", async () => {
    const memory = new MemoryCounters();
    const config = readConfig({ PRO_MONTHLY_CALLS: "3" });
    const results = await Promise.all(Array.from({ length: 10 }, () => consumeCall(memory.counters, "p", "pro", config, now)));
    expect(results.filter((r) => r.allowed)).toHaveLength(3);
    expect(memory.count("calls:all:2026-10-13")).toBe(3);
  });
});

describe("refund", () => {
  it("gives back a call's month and day counts", async () => {
    const memory = new MemoryCounters();
    const config = readConfig({ GLOBAL_DAILY_CALLS: "2", FREE_DAILY_CALLS: "1", FREE_MONTHLY_CALLS: "1" });
    const first = await consumeCall(memory.counters, "key:a", "free", config, now);
    expect(first.charge).toEqual({ userKey: "calls:key:a:2026-10", dailyKeys: ["calls:all:2026-10-13", "calls:free:2026-10-13"], weight: 1 });
    expect(await consumeCall(memory.counters, "key:a", "free", config, now)).toMatchObject({ allowed: false });

    await refund(memory.counters, first.charge!);
    expect(memory.count("calls:key:a:2026-10")).toBe(0);
    expect(memory.count("calls:all:2026-10-13")).toBe(0);
    expect(memory.count("calls:free:2026-10-13")).toBe(0);
    expect((await consumeCall(memory.counters, "key:a", "free", config, now)).allowed).toBe(true);
  });

  it("never goes below zero", async () => {
    const memory = new MemoryCounters();
    await consumeCall(memory.counters, "p", "pro", readConfig({}), now);
    await refund(memory.counters, { userKey: "calls:p:2026-10", dailyKeys: ["calls:all:2026-10-13"], weight: 40 });
    expect(memory.count("calls:p:2026-10")).toBe(0);
    expect(memory.count("calls:all:2026-10-13")).toBe(0);
  });
});
