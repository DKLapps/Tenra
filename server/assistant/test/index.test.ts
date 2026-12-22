import { describe, expect, it } from "vitest";
import worker from "../src/index";
import { assertion, storedKey } from "./attest-helpers";
import fixture from "./fixtures/appattest.json";
import { body, MemoryKV, userTurn } from "./helpers";

const env = (overrides: Record<string, string> = {}, kv = new MemoryKV()) =>
  ({ QUOTA: kv, COUNTERS: kv.durable.namespace, ANTHROPIC_API_KEY: "test", REVENUECAT_SECRET_KEY: "test", ...overrides }) as never;

const ctx = { waitUntil() {}, passThroughOnException() {} } as never;

const post = (headers: Record<string, string>, payload = body([userTurn("hi")])) =>
  new Request("https://assistant.example/v1/turn", { method: "POST", headers, body: payload });

describe("worker routing", () => {
  it("answers health checks", async () => {
    const response = await worker.fetch(new Request("https://assistant.example/v1/health"), env(), ctx);
    expect(response.status).toBe(200);
    expect(await response.json()).toMatchObject({ ok: true, protocol: 1 });
  });

  it("is switched off by ASSISTANT_ENABLED", async () => {
    const response = await worker.fetch(post({ "x-tenra-user": "u" }), env({ ASSISTANT_ENABLED: "false" }), ctx);
    expect(response.status).toBe(503);
  });

  it("refuses countries the Anthropic API does not serve", async () => {
    const response = await worker.fetch(post({ "x-tenra-user": "u", "cf-ipcountry": "RU" }), env(), ctx);
    expect(response.status).toBe(451);
    const kz = await worker.fetch(post({ "cf-ipcountry": "KZ" }), env(), ctx);
    expect(kz.status).toBe(401); // passes the country gate, stops at the missing user id
  });

  it("rejects malformed turns before any upstream call", async () => {
    const response = await worker.fetch(post({ "x-tenra-user": "u" }, body([userTurn("hi")], 9)), env(), ctx);
    expect(response.status).toBe(400);
    expect(await response.json()).toEqual({ error: "invalid", reason: "protocol" });
  });
});

describe("limits before any work", () => {
  const limiter = (allowed: number) => {
    const keys: string[] = [];
    return { keys, limit: async ({ key }: { key: string }) => ({ success: keys.push(key) <= allowed }) };
  };
  const from = (path: string, init: RequestInit = {}) =>
    new Request(`https://assistant.example${path}`, { ...init, headers: { "cf-connecting-ip": "203.0.113.7", ...init.headers } });

  it("holds registrations to the rate of an address", async () => {
    const kv = new MemoryKV();
    const REGISTER_LIMIT = limiter(1);
    const limited = { ...(env({}, kv) as object), REGISTER_LIMIT } as never;
    expect((await worker.fetch(from("/v1/attest/challenge"), limited, ctx)).status).toBe(200);
    const over = await worker.fetch(from("/v1/attest/challenge"), limited, ctx);
    expect(over.status).toBe(429);
    expect(await over.json()).toEqual({ error: "rate_limited" });
    expect((await worker.fetch(from("/v1/attest", { method: "POST", body: "{}" }), limited, ctx)).status).toBe(429);
    expect(kv.store.size).toBe(1);
    expect(REGISTER_LIMIT.keys).toEqual(Array(3).fill("203.0.113.7"));
  });

  it("holds the signed routes to their own rate, and health to none", async () => {
    const limited = { ...(env() as object), CALLS_LIMIT: limiter(0) } as never;
    for (const path of ["/v1/turn", "/v1/feedback"]) {
      expect((await worker.fetch(from(path, { method: "POST", body: "{}" }), limited, ctx)).status).toBe(429);
    }
    expect((await worker.fetch(from("/v1/health"), limited, ctx)).status).toBe(200);
    expect((await worker.fetch(from("/v1/attest/challenge"), limited, ctx)).status).toBe(200);
  });

  it("refuses an oversized body by its declared length, and measures a turn in bytes", async () => {
    const declared = await worker.fetch(from("/v1/attest", { method: "POST", body: "{}", headers: { "content-length": String(2 * 1024 * 1024) } }), env(), ctx);
    expect(declared.status).toBe(400);
    expect(await declared.json()).toEqual({ error: "invalid", reason: "too_large" });
    // 200 000 Cyrillic letters are 400 000 bytes.
    const long = await worker.fetch(post({ "x-tenra-user": "u" }, body([userTurn("ж".repeat(200_000))])), env(), ctx);
    expect(await long.json()).toEqual({ error: "invalid", reason: "too_large" });
  });
});

describe("App Attest", () => {
  it("issues a one-time challenge", async () => {
    const kv = new MemoryKV();
    const response = await worker.fetch(new Request("https://assistant.example/v1/attest/challenge"), env({}, kv), ctx);
    const { challenge } = (await response.json()) as { challenge: string };
    expect(kv.store.get(`attest-challenge:${challenge}`)).toBe("1");
  });

  it("refuses an attestation that does not chain to Apple's root", async () => {
    const kv = new MemoryKV();
    await kv.put(`attest-challenge:${fixture.challenge}`, "1");
    const request = new Request("https://assistant.example/v1/attest", {
      method: "POST",
      body: JSON.stringify({ keyId: fixture.keyId, attestation: "oA==", challenge: fixture.challenge }),
    });
    const response = await worker.fetch(request, env({}, kv), ctx);
    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ error: "attestation" });
  });

  it("asks a free user for an assertion, checks it, then counts the key", async () => {
    const kv = new MemoryKV();
    await kv.put("tier:u", "free");
    await kv.put(`attest-key:${fixture.keyId}`, await storedKey());
    const config = { APP_ID: fixture.appId, FREE_MONTHLY_CALLS: "0" };
    const payload = body([userTurn("hi")]);

    const missing = await worker.fetch(post({ "x-tenra-user": "u" }, payload), env(config, kv), ctx);
    expect(missing.status).toBe(401);
    expect(await missing.json()).toEqual({ error: "attest", reason: "missing" });

    const forged = await worker.fetch(
      post({ "x-tenra-user": "u", "x-tenra-key": fixture.keyId, "x-tenra-assertion": await assertion(new TextEncoder().encode("other"), 1) }, payload),
      env(config, kv),
      ctx,
    );
    expect(await forged.json()).toEqual({ error: "attest", reason: "signature" });

    // A valid assertion passes; the quota (0 here) is then counted on the key.
    const signed = await worker.fetch(
      post({ "x-tenra-user": "u", "x-tenra-key": fixture.keyId, "x-tenra-assertion": await assertion(new TextEncoder().encode(payload), 1) }, payload),
      env(config, kv),
      ctx,
    );
    expect(signed.status).toBe(429);
    expect(await signed.json()).toMatchObject({ error: "quota", tier: "free", limit: 0 });
  });

  it("asks a Pro customer for an assertion too, then counts the customer", async () => {
    const kv = new MemoryKV();
    await kv.put("tier:p", "pro");
    await kv.put(`attest-key:${fixture.keyId}`, await storedKey());
    const config = { APP_ID: fixture.appId, PRO_MONTHLY_CALLS: "0" };
    const payload = JSON.stringify({ protocol: 1, messages: [userTurn("hi")], user: "p" });

    // A Pro id alone is only a claim.
    const missing = await worker.fetch(post({ "x-tenra-user": "p" }, payload), env(config, kv), ctx);
    expect(missing.status).toBe(401);
    expect(await missing.json()).toEqual({ error: "attest", reason: "missing" });

    const signed = await worker.fetch(
      post({ "x-tenra-user": "p", "x-tenra-key": fixture.keyId, "x-tenra-assertion": await assertion(new TextEncoder().encode(payload), 1) }, payload),
      env(config, kv),
      ctx,
    );
    expect(signed.status).toBe(429);
    expect(await signed.json()).toMatchObject({ error: "quota", tier: "pro", limit: 0 });
  });

  it("counts a Pro id only inside the signed body", async () => {
    const kv = new MemoryKV();
    await kv.put("tier:p", "pro");
    await kv.put(`attest-key:${fixture.keyId}`, await storedKey());
    const config = { APP_ID: fixture.appId, PRO_MONTHLY_CALLS: "0", FREE_MONTHLY_CALLS: "0" };
    const signedHeaders = async (payload: string, counter: number) => ({
      "x-tenra-key": fixture.keyId,
      "x-tenra-assertion": await assertion(new TextEncoder().encode(payload), counter),
    });

    // A copied Pro id in the header of a body that names nobody is a free request.
    const unsigned = body([userTurn("hi")]);
    const copied = await worker.fetch(post({ "x-tenra-user": "p", ...(await signedHeaders(unsigned, 1)) }, unsigned), env(config, kv), ctx);
    expect(await copied.json()).toMatchObject({ error: "quota", tier: "free" });

    // A header that disagrees with the signed body is refused.
    const other = JSON.stringify({ protocol: 1, messages: [userTurn("hi")], user: "q" });
    const mismatch = await worker.fetch(post({ "x-tenra-user": "p", ...(await signedHeaders(other, 2)) }, other), env(config, kv), ctx);
    expect(mismatch.status).toBe(401);
    expect(await mismatch.json()).toEqual({ error: "user" });
  });
});
