// The counters behind the quotas (quota.ts) and the App Attest signatures (appattest.ts), kept in
// a SQLite-backed Durable Object. One object handles its requests one after another, so a
// check and the write that follows it are one step whatever arrives at the same moment; Workers
// KV reads and writes apart and can show an old value for up to a minute.
//
// One class, two kinds of object: `budget` holds every monthly and daily count, and
// `key:<App Attest key id>` holds which signatures of that key were already used.

/** Counts to raise together: all of them, or none. */
export interface Raise {
  key: string;
  by: number;
  /** The most the count may reach; omitted for one that is only added to. */
  limit?: number;
  ttlSeconds: number;
}

export type RaiseResult = { ok: true; values: Record<string, number> } | { ok: false; over: string; values: Record<string, number> };

/** The counters as the rest of the Worker sees them (a fake in the tests runs the same code). */
export interface Counters {
  /** Raises every count, unless one would pass its limit: then nothing changes. */
  raise(items: Raise[]): Promise<RaiseResult>;
  /** Adds to counts that exist, never below zero (a refund, or the difference once a cost is known). */
  adjust(changes: { key: string; by: number }[]): Promise<void>;
  /** True once for each signature counter of a key above `floor`; false for one already used. */
  useSignature(keyId: string, counter: number, floor: number): Promise<boolean>;
}

/** The part of a Durable Object's storage used here. */
export interface CounterStorage {
  get<T>(key: string): Promise<T | undefined>;
  put<T>(key: string, value: T): Promise<void>;
  delete(key: string): Promise<boolean>;
  deleteAll(): Promise<void>;
  list<T>(options?: { prefix?: string }): Promise<Map<string, T>>;
  getAlarm(): Promise<number | null>;
  setAlarm(at: number): Promise<void>;
}

interface Count {
  value: number;
  expires: number;
}

interface Signatures {
  /** The highest counter used. */
  highest: number;
  /** The counters used among the last SIGNATURE_WINDOW ones. */
  recent: number[];
  expires: number;
}

/** Two requests signed one after the other can arrive in the other order (a turn and a feedback
 * message sent together), so a counter slightly below the highest is taken if it was not used. */
export const SIGNATURE_WINDOW = 32;
const SIGNATURE_TTL_MS = 400 * 86_400_000;
const CLEANUP_MS = 86_400_000;

// Sums of fractions: keep three decimals so 0.1 + 0.2 does not grow a tail.
const round = (value: number) => Math.round(value * 1000) / 1000;

/** What the object does with its storage. The caller runs one operation at a time. */
export class CounterLogic {
  constructor(
    private readonly storage: CounterStorage,
    private readonly now: () => number = Date.now,
  ) {}

  async raise(items: Raise[]): Promise<RaiseResult> {
    const values: Record<string, number> = {};
    for (const item of items) values[item.key] = await this.value(item.key);
    const over = items.find((item) => item.limit !== undefined && round(values[item.key]! + item.by) > item.limit);
    if (over) return { ok: false, over: over.key, values };
    for (const item of items) {
      const value = round(values[item.key]! + item.by);
      values[item.key] = value;
      await this.storage.put<Count>(`count:${item.key}`, { value, expires: this.now() + item.ttlSeconds * 1000 });
    }
    await this.scheduleCleanup();
    return { ok: true, values };
  }

  async adjust(changes: { key: string; by: number }[]): Promise<void> {
    for (const { key, by } of changes) {
      const count = await this.storage.get<Count>(`count:${key}`);
      if (count) await this.storage.put<Count>(`count:${key}`, { ...count, value: Math.max(0, round(count.value + by)) });
    }
  }

  async useSignature(counter: number, floor: number): Promise<boolean> {
    const stored = await this.storage.get<Signatures>("signatures");
    const highest = stored?.highest ?? floor;
    const recent = stored?.recent ?? [];
    if (counter <= floor || counter <= highest - SIGNATURE_WINDOW || counter === highest || recent.includes(counter)) return false;
    const top = Math.max(highest, counter);
    await this.storage.put<Signatures>("signatures", {
      highest: top,
      recent: [...recent, counter].filter((used) => used > top - SIGNATURE_WINDOW),
      expires: this.now() + SIGNATURE_TTL_MS,
    });
    await this.scheduleCleanup();
    return true;
  }

  /** Drops what has expired, and comes back while anything is left. */
  async cleanup(): Promise<void> {
    const entries = await this.storage.list<{ expires: number }>();
    let left = 0;
    for (const [key, { expires }] of entries) {
      if (expires <= this.now()) await this.storage.delete(key);
      else left++;
    }
    if (left > 0) await this.storage.setAlarm(this.now() + CLEANUP_MS);
    else await this.storage.deleteAll();
  }

  private async value(key: string): Promise<number> {
    const count = await this.storage.get<Count>(`count:${key}`);
    return count && count.expires > this.now() ? count.value : 0;
  }

  private async scheduleCleanup(): Promise<void> {
    if ((await this.storage.getAlarm()) === null) await this.storage.setAlarm(this.now() + CLEANUP_MS);
  }
}

type Operation =
  | { op: "raise"; items: Raise[] }
  | { op: "adjust"; changes: { key: string; by: number }[] }
  | { op: "useSignature"; counter: number; floor: number };

/** The Durable Object (wrangler.toml, `COUNTERS`). Reached only through `durableCounters`. */
export class CounterObject {
  private readonly logic: CounterLogic;
  constructor(private readonly state: DurableObjectState) {
    this.logic = new CounterLogic(state.storage as unknown as CounterStorage);
  }

  async fetch(request: Request): Promise<Response> {
    const operation = (await request.json()) as Operation;
    // One at a time: nothing else starts between an operation's reads and its writes.
    const result = await this.state.blockConcurrencyWhile(() => this.run(operation));
    return Response.json(result ?? null);
  }

  private run(operation: Operation): Promise<unknown> {
    switch (operation.op) {
      case "raise":
        return this.logic.raise(operation.items);
      case "adjust":
        return this.logic.adjust(operation.changes);
      case "useSignature":
        return this.logic.useSignature(operation.counter, operation.floor);
    }
  }

  async alarm(): Promise<void> {
    await this.logic.cleanup();
  }
}

export function durableCounters(namespace: DurableObjectNamespace): Counters {
  const call = async <T>(name: string, operation: Operation): Promise<T> => {
    const stub = namespace.get(namespace.idFromName(name));
    const response = await stub.fetch("https://counters/", { method: "POST", body: JSON.stringify(operation) });
    if (!response.ok) throw new Error(`counters ${response.status}`);
    return (await response.json()) as T;
  };
  return {
    raise: (items) => call<RaiseResult>("budget", { op: "raise", items }),
    adjust: async (changes) => void (await call("budget", { op: "adjust", changes })),
    useSignature: (keyId, counter, floor) => call<boolean>(`key:${keyId}`, { op: "useSignature", counter, floor }),
  };
}
