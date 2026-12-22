import { CounterObject, durableCounters, type Counters, type CounterStorage } from "../src/counters";

/** A Durable Object's storage: values are copied, as the real one does. */
export class MemoryStorage implements CounterStorage {
  readonly store = new Map<string, unknown>();
  alarm: number | null = null;
  async get<T>(key: string): Promise<T | undefined> {
    return structuredClone(this.store.get(key)) as T | undefined;
  }
  async put<T>(key: string, value: T): Promise<void> {
    this.store.set(key, structuredClone(value));
  }
  async delete(key: string): Promise<boolean> {
    return this.store.delete(key);
  }
  async deleteAll(): Promise<void> {
    this.store.clear();
  }
  async list<T>({ prefix = "" }: { prefix?: string } = {}): Promise<Map<string, T>> {
    return new Map([...this.store].filter(([key]) => key.startsWith(prefix))) as Map<string, T>;
  }
  async getAlarm(): Promise<number | null> {
    return this.alarm;
  }
  async setAlarm(at: number): Promise<void> {
    this.alarm = at;
  }
}

/** The COUNTERS binding: the real CounterObject over memory, one request at a time per object. */
export class MemoryCounters {
  private readonly storages = new Map<string, MemoryStorage>();
  private readonly objects = new Map<string, CounterObject>();

  readonly namespace = {
    idFromName: (name: string) => name,
    get: (name: string) => ({ fetch: (url: string, init: RequestInit) => this.object(name).fetch(new Request(url, init)) }),
  } as unknown as DurableObjectNamespace;

  readonly counters: Counters = durableCounters(this.namespace);

  /** What the budget object holds under `key`. */
  count(key: string): number | undefined {
    return (this.storages.get("budget")?.store.get(`count:${key}`) as { value: number } | undefined)?.value;
  }

  private object(name: string): CounterObject {
    const existing = this.objects.get(name);
    if (existing) return existing;
    const storage = new MemoryStorage();
    let last: Promise<unknown> = Promise.resolve();
    const state = {
      storage,
      blockConcurrencyWhile: <T>(run: () => Promise<T>): Promise<T> => {
        const next = last.then(run);
        last = next.catch(() => undefined);
        return next;
      },
    } as unknown as DurableObjectState;
    const object = new CounterObject(state);
    this.storages.set(name, storage);
    this.objects.set(name, object);
    return object;
  }
}

// In-memory stand-in for the KV namespace: enough for get/put with TTLs ignored.
export class MemoryKV {
  readonly store = new Map<string, string>();
  /** The counters of the same Worker. */
  readonly durable = new MemoryCounters();
  async get(key: string): Promise<string | null> {
    return this.store.get(key) ?? null;
  }
  async put(key: string, value: string): Promise<void> {
    this.store.set(key, value);
  }
}

export const userTurn = (text: string) => ({ role: "user" as const, content: [{ type: "text" as const, text }] });

export const body = (messages: unknown[], protocol = 1) => JSON.stringify({ protocol, messages });
