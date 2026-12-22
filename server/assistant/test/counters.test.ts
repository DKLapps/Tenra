import { describe, expect, it } from "vitest";
import { CounterLogic } from "../src/counters";
import { MemoryStorage } from "./helpers";

const DAY = 86_400_000;

describe("CounterLogic", () => {
  it("raises all counts or none", async () => {
    const logic = new CounterLogic(new MemoryStorage(), () => 0);
    const items = [
      { key: "a", by: 2, limit: 3, ttlSeconds: 60 },
      { key: "b", by: 1, limit: 1, ttlSeconds: 60 },
    ];
    expect(await logic.raise(items)).toEqual({ ok: true, values: { a: 2, b: 1 } });
    expect(await logic.raise([{ ...items[0]!, by: 1 }, items[1]!])).toEqual({ ok: false, over: "b", values: { a: 2, b: 1 } });
    await logic.adjust([{ key: "a", by: -5 }, { key: "missing", by: 1 }]);
    expect(await logic.raise([items[0]!])).toEqual({ ok: true, values: { a: 2 } });
  });

  it("starts an expired count again and clears it away", async () => {
    let now = 0;
    const storage = new MemoryStorage();
    const logic = new CounterLogic(storage, () => now);
    await logic.raise([{ key: "day", by: 1, limit: 1, ttlSeconds: 60 }]);
    await logic.raise([{ key: "month", by: 1, limit: 1, ttlSeconds: 40 * 86_400 }]);
    expect(storage.alarm).toBe(DAY);
    now = DAY;
    expect((await logic.raise([{ key: "day", by: 1, limit: 1, ttlSeconds: 60 }])).ok).toBe(true);
    now = 2 * DAY;
    await logic.cleanup();
    expect([...storage.store.keys()]).toEqual(["count:month"]);
    expect(storage.alarm).toBe(3 * DAY);
    now = 41 * DAY;
    await logic.cleanup();
    expect(storage.store.size).toBe(0);
  });
});
