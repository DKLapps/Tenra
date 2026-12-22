import { beforeEach, describe, expect, it, vi } from "vitest";
import { assertion, storedKey } from "./attest-helpers";
import fixture from "./fixtures/appattest.json";
import { MemoryKV, userTurn } from "./helpers";

// A turn whose model call fails: the stream the fake client hands out is set per test.
const scripted = vi.hoisted(() => ({ stream: undefined as undefined | (() => unknown) }));

vi.mock("@anthropic-ai/sdk", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@anthropic-ai/sdk")>();
  const Real = actual.default;
  // Inherits the error classes (static members), so errorPayload still recognises them.
  class FakeAnthropic extends Real {
    constructor(options: ConstructorParameters<typeof Real>[0]) {
      super(options);
      Object.defineProperty(this, "beta", { value: { messages: { stream: () => scripted.stream!() } } });
    }
  }
  return { ...actual, default: FakeAnthropic };
});

const { default: Anthropic } = await import("@anthropic-ai/sdk");
const { default: worker } = await import("../src/index");

/** A stream that yields `events`, then fails. */
const failingStream = (events: unknown[], error: Error) => ({
  async *[Symbol.asyncIterator]() {
    yield* events;
    throw error;
  },
  finalMessage: async () => {
    throw error;
  },
});

const down = () => new Anthropic.APIConnectionError({ message: "down" });

/** A stream that starts, then waits until it is aborted, as a long answer would. */
function abortableStream() {
  let aborted = false;
  let wake: (() => void) | undefined;
  const waiting = new Promise<void>((resolve) => {
    wake = resolve;
  });
  return {
    get aborted() {
      return aborted;
    },
    abort() {
      aborted = true;
      wake?.();
    },
    async *[Symbol.asyncIterator]() {
      yield { type: "message_start", message: {} };
      await waiting;
      throw new Anthropic.APIUserAbortError();
    },
    finalMessage: async () => {
      throw new Anthropic.APIUserAbortError();
    },
  };
}

/** Sends a free user's turn; the caller reads (or drops) the response, then awaits `pending`. */
async function startFreeTurn(kv: MemoryKV) {
  await kv.put("tier:u", "free");
  await kv.put(`attest-key:${fixture.keyId}`, await storedKey());
  const payload = JSON.stringify({ protocol: 1, messages: [userTurn("hi")], user: "u" });
  const request = new Request("https://assistant.example/v1/turn", {
    method: "POST",
    headers: {
      "x-tenra-user": "u",
      "x-tenra-key": fixture.keyId,
      "x-tenra-assertion": await assertion(new TextEncoder().encode(payload), 1),
    },
    body: payload,
  });
  const pending: Promise<unknown>[] = [];
  const ctx = { waitUntil: (p: Promise<unknown>) => pending.push(p), passThroughOnException() {} } as never;
  const env = { QUOTA: kv, COUNTERS: kv.durable.namespace, ANTHROPIC_API_KEY: "test", REVENUECAT_SECRET_KEY: "test", APP_ID: fixture.appId, FREE_MONTHLY_CALLS: "5" } as never;
  const response = await worker.fetch(request, env, ctx);
  return { response, pending };
}

async function freeTurn(kv: MemoryKV) {
  const { response, pending } = await startFreeTurn(kv);
  const text = await response.text();
  await Promise.all(pending);
  return text;
}

/** A stream that answers with `content`, as the model's final message. */
const answeringStream = (content: unknown[], stop_reason = "tool_use") => ({
  async *[Symbol.asyncIterator]() {
    yield { type: "message_start", message: {} };
  },
  finalMessage: async () => ({
    id: "msg_1",
    type: "message",
    role: "assistant",
    model: "claude-opus-5-5",
    content,
    stop_reason,
    usage: { input_tokens: 10, output_tokens: 5, cache_read_input_tokens: 0, cache_creation_input_tokens: 0 },
  }),
});

const day = new Date().toISOString().slice(0, 10);
const month = day.slice(0, 7);

describe("the log of a finished turn", () => {
  beforeEach(() => {
    scripted.stream = undefined;
  });

  const logged = async (content: unknown[], stop_reason?: string) => {
    const log = vi.spyOn(console, "log").mockImplementation(() => undefined);
    try {
      scripted.stream = () => answeringStream(content, stop_reason);
      const events = await freeTurn(new MemoryKV());
      expect(events).toContain("event: done");
      return log.mock.calls.map((args) => args.join(" "));
    } finally {
      log.mockRestore();
    }
  };

  it("holds the reply's mood and nothing of the conversation", async () => {
    const input = { blocks: [{ type: "text", text: "Спасибо, Асхат! Рад помочь с бюджетом 150 000" }], mood: "love", suggestions: ["Покажи бюджеты"] };
    expect(await logged([{ type: "tool_use", id: "toolu_1", name: "render_reply", input }])).toEqual(["turn mood love"]);
  });

  it("says none for a turn that ended without render_reply, and waits while tools run", async () => {
    expect(await logged([{ type: "text", text: "Привет", citations: null }], "end_turn")).toEqual(["turn mood none"]);
    expect(await logged([{ type: "tool_use", id: "toolu_1", name: "get_goals", input: {} }])).toEqual([]);
  });
});

describe("what a turn takes from the day", () => {
  const usage = { input_tokens: 4000, output_tokens: 1, cache_read_input_tokens: 0, cache_creation_input_tokens: 0 };

  it("is its tokens, once the answer is there", async () => {
    const kv = new MemoryKV();
    scripted.stream = () => ({ ...answeringStream([]), finalMessage: async () => ({ content: [], stop_reason: "end_turn", model: "m", usage: { ...usage, output_tokens: 2000 } }) });
    await freeTurn(kv);
    expect(kv.durable.count(`calls:key:${fixture.keyId}:${month}`)).toBe(1);
    expect(kv.durable.count(`calls:all:${day}`)).toBe(1); // (4 000 + 5 × 2 000) / 14 000
    expect(kv.durable.count(`calls:free:${day}`)).toBe(1);
  });

  it("is guessed from the length of an answer that was cut off", async () => {
    const kv = new MemoryKV();
    const long = { type: "content_block_delta", index: 0, delta: { type: "text_delta", text: "x".repeat(30_000) } };
    scripted.stream = () => failingStream([{ type: "message_start", message: { usage } }, long], down());
    await freeTurn(kv);
    expect(kv.durable.count(`calls:all:${day}`)).toBeCloseTo(3.857, 2); // (4 000 + 5 × 10 000) / 14 000
  });
});

describe("a turn whose model call fails", () => {
  beforeEach(() => {
    scripted.stream = undefined;
  });

  it("gives the call back when the model never started answering", async () => {
    const kv = new MemoryKV();
    scripted.stream = () => failingStream([], down());
    const events = await freeTurn(kv);
    expect(events).toContain("event: error");
    expect(events).toContain('"code":"upstream_unavailable"');
    expect(kv.durable.count(`calls:key:${fixture.keyId}:${month}`)).toBe(0);
    expect(kv.durable.count(`calls:all:${day}`)).toBe(0);
    expect(kv.durable.count(`calls:free:${day}`)).toBe(0);
  });

  it("keeps the count when the model failed in the middle of its answer", async () => {
    const kv = new MemoryKV();
    const started = { type: "message_start", message: {} };
    scripted.stream = () => failingStream([started], down());
    const events = await freeTurn(kv);
    expect(events).toContain("event: error");
    expect(kv.durable.count(`calls:key:${fixture.keyId}:${month}`)).toBe(1);
    expect(kv.durable.count(`calls:all:${day}`)).toBe(1);
  });

  it("stops the model when the app leaves, and keeps the count", async () => {
    const kv = new MemoryKV();
    const stream = abortableStream();
    scripted.stream = () => stream;
    const { response, pending } = await startFreeTurn(kv);
    // The app closes the chat: the response's reader goes away.
    await response.body!.cancel();
    await Promise.all(pending);
    expect(stream.aborted).toBe(true);
    expect(kv.durable.count(`calls:key:${fixture.keyId}:${month}`)).toBe(1);
    expect(kv.durable.count(`calls:all:${day}`)).toBe(1);
  });
});
