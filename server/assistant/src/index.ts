import Anthropic from "@anthropic-ai/sdk";
import { AttestError, checkAssertion, isValidKeyId, issueChallenge, registerKey } from "./appattest";
import { buildParams, donePayload, errorPayload, replyMood } from "./claude";
import { readConfig, type Config, type Env, type RateLimit } from "./config";
import { durableCounters } from "./counters";
import { resolveTier, UpstreamError } from "./entitlement";
import { allowFeedback, notifyOwner, parseFeedbackRequest, storeFeedback, type FeedbackRecord } from "./feedback";
import { PROMPT_VERSION } from "./prompt";
import { parseEventsBatch, writeEvents, EVENT_LIMITS } from "./events";
import { draftStats, turnCounted, turnStat, writeDrafts, writeTurn } from "./stats";
import { RENDER_REPLY } from "./tools";
import { callUnits, consumeCall, consumeValuation, refund, reservedUnits, settle, type CallUsage, type Tier } from "./quota";
import { isValidUserId, parseTurnRequest, PROTOCOL_VERSION, ValidationError } from "./validate";
import { parseValuationRequest, valuate, VALUATION_PROMPT_VERSION, valuationConfig } from "./valuation";

// POST /v1/turn — one model call of the assistant loop. The app runs the loop: it sends the
// conversation, executes the tools Claude asks for on the phone, and calls again with the
// results. Response: server-sent events
//   tool  {name}            a tool call started (for the "thinking" steps in the UI)
//   text  {text}            plain text delta (not shown: replies go through render_reply)
//   reply {json}            a piece of render_reply's input as the model writes it, so the app
//                           shows the reply's text while it streams (older apps ignore it)
//   done  {content, ...}    the assistant turn to append verbatim, plus usage and quota
//   error {code, retryable}
//
// POST /v1/valuation — what an asset is worth by comparable listings found with web search
// (src/valuation.ts): one JSON answer, off until VALUATION_ENABLED. Same App Attest, user and
// Pro rules as a turn, its own monthly count.
//
// POST /v1/feedback — what a person wrote to Ten about the app, kept for the owner
// (src/feedback.ts). No model call, so neither the off switch nor the country gate applies; the
// App Attest routes are open the same way, since an install must register its key to send it.
//
// POST /v1/events — the app's milestones and counters (src/events.ts, plan-sales §4): no App
// Attest (it would give every install a lasting key), no identifier, no model call; every value
// on a fixed list, a rate limit by address that keeps no address. Off until APP_EVENTS is on.
//
// Every turn must come from the real app: it carries an App Attest assertion over its body
// (x-tenra-key, x-tenra-assertion). The user id counts only inside that signed body, so a
// copied Pro customer's id alone spends nothing. Free answers are counted per attested key,
// Pro calls per customer. GET /v1/attest/challenge and POST /v1/attest register that key once
// per install.
//
// Nothing about the conversation is logged: only status codes, error codes and the mood the
// reply was shown with ("turn mood celebrate", replyMood in claude.ts). With
// ASSISTANT_TURN_STATS on, a finished turn is counted by the labels the model gives it (topic,
// outcome, language) and the tools it called, never its words (stats.ts). Feedback is the
// exception by design: its words are stored, because the person wrote them to be read.

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });

const fail = (status: number, code: string, extra: Record<string, unknown> = {}) => json({ error: code, ...extra }, status);

/** Read into memory at most: above every route's own limit, below what would strain the Worker. */
const MAX_BODY_BYTES = 1024 * 1024;

/** True while the address is within `limit`. The address is the limit's key only, never stored. */
async function withinRate(limit: RateLimit | undefined, request: Request): Promise<boolean> {
  const address = request.headers.get("cf-connecting-ip");
  if (!limit || !address) return true;
  return (await limit.limit({ key: address })).success;
}

export { CounterObject } from "./counters";

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);
    if (url.pathname === "/v1/health") {
      const valuation = readConfig(env).valuationEnabled ? VALUATION_PROMPT_VERSION : null;
      return json({ ok: true, protocol: PROTOCOL_VERSION, prompt: PROMPT_VERSION, valuation });
    }
    const routes = ["/v1/turn", "/v1/valuation", "/v1/feedback", "/v1/events", "/v1/attest", "/v1/attest/challenge"];
    if (!routes.includes(url.pathname)) return fail(404, "not_found");
    // Before the body is read. The app always sends a length; a body without one is measured by
    // the route once read.
    if (Number(request.headers.get("content-length") ?? 0) > MAX_BODY_BYTES) return fail(400, "invalid", { reason: "too_large" });
    const registers = url.pathname.startsWith("/v1/attest");
    if (url.pathname !== "/v1/events" && !(await withinRate(registers ? env.REGISTER_LIMIT : env.CALLS_LIMIT, request))) return fail(429, "rate_limited");

    const config = readConfig(env);
    // request.cf is set on every request; the cf-ipcountry header only with IP Geolocation on
    // the zone, which a workers.dev route doesn't have.
    const country = ((request.cf?.country as string | undefined) ?? request.headers.get("cf-ipcountry") ?? undefined)?.toUpperCase();

    // Feedback and the key registration it needs call no model: they answer everywhere, always.
    if (url.pathname === "/v1/attest/challenge") {
      if (request.method !== "GET") return fail(405, "method");
      return json({ challenge: await issueChallenge(env.QUOTA) });
    }
    if (url.pathname === "/v1/attest") {
      if (request.method !== "POST") return fail(405, "method");
      return attest(request, env, config.appId);
    }
    if (url.pathname === "/v1/events") {
      if (request.method !== "POST") return fail(405, "method");
      return events(request, env, config);
    }

    if (url.pathname === "/v1/feedback") {
      if (request.method !== "POST") return fail(405, "method");
      return feedback(request, env, ctx, config, country);
    }

    if (!config.enabled) return fail(503, "disabled");
    if (country && config.blockedCountries.has(country)) return fail(451, "region_unavailable");

    if (request.method !== "POST") return fail(405, "method");
    if (url.pathname === "/v1/valuation") return valuation(request, env, config);

    const userId = request.headers.get("x-tenra-user");
    if (!isValidUserId(userId)) return fail(401, "user");

    const bytes = new Uint8Array(await request.arrayBuffer());
    let turn;
    try {
      turn = parseTurnRequest(new TextDecoder().decode(bytes));
    } catch (error) {
      if (error instanceof ValidationError) return fail(400, "invalid", { reason: error.code });
      throw error;
    }

    const caller = await identify(request, env, config, bytes, turn.user, userId);
    if (caller instanceof Response) return caller;
    const { tier, quotaId } = caller;

    const counters = durableCounters(env.COUNTERS);
    // The day is held for the conversation's size now and set to the call's cost at its end.
    const quota = await consumeCall(counters, quotaId, tier, config, new Date(), reservedUnits(bytes.length, config));
    if (!quota.allowed) return fail(429, quota.reason === "global" ? "busy" : "quota", { tier, used: quota.used, limit: quota.limit });

    const client = new Anthropic({ apiKey: env.ANTHROPIC_API_KEY, maxRetries: 1 });
    const { readable, writable } = new TransformStream<Uint8Array, Uint8Array>();
    const writer = writable.getWriter();
    const encoder = new TextEncoder();
    const send = (event: string, data: unknown) =>
      writer.write(encoder.encode(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`)).catch(() => undefined);

    // Set by the first event of the model's stream. A call that fails before it (Anthropic down,
    // overloaded, or refusing the request) produced nothing and costs nothing: its count is given
    // back. One that fails mid-answer keeps it, since part of it was generated.
    let started = false;
    // The app closed the chat or lost the connection: the response's reader is gone, which
    // errors the writer. The model's stream is stopped then instead of being paid for to its
    // end. The call keeps its count: the model may already have read the request.
    let disconnected = false;
    let current: ReturnType<typeof client.beta.messages.stream> | undefined;
    // What the call has cost so far: the prompt's tokens come with the first event, the
    // answer's with the last one; until then they are guessed from the answer's length.
    let usage: CallUsage | undefined;
    let streamedChars = 0;
    writer.closed.catch(() => {
      disconnected = true;
      current?.abort();
    });
    ctx.waitUntil(
      (async () => {
        try {
          const stream = client.beta.messages.stream(buildParams(config, turn.messages, tier));
          current = stream;
          if (disconnected) stream.abort();
          // The content block that is render_reply's call, while it streams.
          let replyIndex: number | undefined;
          for await (const event of stream) {
            started = true;
            if (event.type === "message_start") usage = event.message.usage;
            if (event.type === "content_block_delta") streamedChars += deltaLength(event.delta);
            if (event.type === "content_block_start" && event.content_block.type === "tool_use") {
              if (event.content_block.name === RENDER_REPLY) replyIndex = event.index;
              await send("tool", { name: event.content_block.name });
            } else if (event.type === "content_block_delta" && event.delta.type === "text_delta") {
              await send("text", { text: event.delta.text });
            } else if (event.type === "content_block_delta" && event.delta.type === "input_json_delta" && event.index === replyIndex) {
              await send("reply", { json: event.delta.partial_json });
            }
          }
          const message = await stream.finalMessage();
          usage = message.usage;
          streamedChars = 0;
          await send("done", { ...donePayload(message), tier, quota: { used: quota.used, limit: quota.limit } });
          // How often each of Ten's faces is picked: the mood's enum value only, once the turn
          // is over (a call that leaves tools for the app to run logs nothing).
          const mood = replyMood(message);
          if (mood) console.log(`turn mood ${mood}`);
          // What was asked and how it went, as labels and counts (stats.ts).
          if (turnCounted(config.turnStats, turn.stats)) {
            writeDrafts(env.TURNS, draftStats(turn.messages));
            const stat = mood ? turnStat(turn.messages, message, { mood, tier, userAgent: request.headers.get("user-agent") }) : null;
            if (stat) writeTurn(env.TURNS, stat);
          }
        } catch (error) {
          if (disconnected) {
            console.log(`turn stopped: the app left${started ? "" : " before the answer"}`);
            return;
          }
          const payload = errorPayload(error);
          const refunded = !started && quota.charge !== undefined;
          console.log(`turn error ${payload.code}${error instanceof Anthropic.APIError ? ` ${error.status}` : ""}${refunded ? " refunded" : ""}`);
          await send("error", payload);
          if (refunded && quota.charge) await refund(counters, quota.charge);
        } finally {
          await writer.close().catch(() => undefined);
          // A stream without usage keeps what was held.
          if (usage?.input_tokens !== undefined && quota.charge) {
            const answered = { ...usage, output_tokens: Math.max(usage.output_tokens, streamedChars / CHARS_PER_TOKEN) };
            await settle(counters, quota.charge, callUnits(answered, config)).catch(() => console.log("quota settle failed"));
          }
        }
      })(),
    );

    return new Response(readable, {
      headers: { "content-type": "text/event-stream", "cache-control": "no-store", "x-tenra-prompt": PROMPT_VERSION },
    });
  },
} satisfies ExportedHandler<Env>;

/** A cautious guess for an answer cut off before its token count came. */
const CHARS_PER_TOKEN = 3;

/** How many characters a piece of the answer carries, whatever kind it is. */
function deltaLength(delta: object): number {
  return Object.entries(delta).reduce((n, [key, value]) => (key !== "type" && typeof value === "string" ? n + value.length : n), 0);
}

interface Caller {
  tier: Tier;
  /** Free calls count per attested key, Pro ones per customer. */
  quotaId: string;
}

/** The App Attest key that signed the body, or the refusal: the request is not from the app. */
async function attestedKey(request: Request, env: Env, config: Config, bytes: Uint8Array): Promise<string | Response> {
  const keyId = request.headers.get("x-tenra-key");
  const assertion = request.headers.get("x-tenra-assertion");
  if (!isValidKeyId(keyId) || !assertion || assertion.length > 4096) return fail(401, "attest", { reason: "missing" });
  try {
    await checkAssertion(env.QUOTA, durableCounters(env.COUNTERS), keyId, assertion, bytes, config.appId);
  } catch (error) {
    if (error instanceof AttestError) return fail(401, "attest", { reason: error.reason });
    throw error;
  }
  return keyId;
}

/** Checks the body's App Attest assertion, then the Pro status of the user named inside it. */
async function identify(request: Request, env: Env, config: Config, bytes: Uint8Array, bodyUser: string | undefined, userId: string): Promise<Caller | Response> {
  // The body must be signed by a key attested on a real device, Pro or not. Checked before
  // anything that costs a RevenueCat call or a KV write, so a request that is not from the
  // app stops here.
  const keyId = await attestedKey(request, env, config, bytes);
  if (keyId instanceof Response) return keyId;

  // Pro is looked up only for the user id inside the signed body: the header alone is a claim
  // anyone could copy from someone's Support ID. Apps before 1.6 (build 27) don't sign it and
  // count as free.
  if (bodyUser !== undefined && bodyUser !== userId) return fail(401, "user");
  let tier: Tier = "free";
  if (bodyUser !== undefined) {
    try {
      tier = await resolveTier(env.QUOTA, env.REVENUECAT_SECRET_KEY, bodyUser);
    } catch (error) {
      if (error instanceof UpstreamError) {
        console.log(`entitlement ${error.status}`);
        return fail(502, "entitlement_unavailable");
      }
      throw error;
    }
  }
  return { tier, quotaId: tier === "free" ? `key:${keyId}` : userId };
}

async function events(request: Request, env: Env, config: Config): Promise<Response> {
  if (!config.appEvents) return new Response(null, { status: 204 });
  if (!(await withinRate(env.EVENTS_LIMIT, request))) return fail(429, "rate_limited");
  const raw = await request.text();
  if (raw.length > EVENT_LIMITS.bodyBytes) return fail(400, "events");
  let batch;
  try {
    batch = parseEventsBatch(JSON.parse(raw));
  } catch {
    return fail(400, "events");
  }
  writeEvents(env.EVENTS, batch);
  return new Response(null, { status: 204 });
}

async function feedback(request: Request, env: Env, ctx: ExecutionContext, config: Config, country: string | undefined): Promise<Response> {
  const bytes = new Uint8Array(await request.arrayBuffer());
  let body;
  try {
    body = parseFeedbackRequest(new TextDecoder().decode(bytes));
  } catch (error) {
    if (error instanceof ValidationError) return fail(400, "invalid", { reason: error.code });
    throw error;
  }
  const keyId = await attestedKey(request, env, config, bytes);
  if (keyId instanceof Response) return keyId;
  if (!(await allowFeedback(durableCounters(env.COUNTERS), keyId))) return fail(429, "quota");

  // Pro or free is worth knowing, never worth losing the message for: RevenueCat down means
  // the record goes without it.
  let tier: Tier | undefined;
  if (isValidUserId(body.user ?? null) && body.user === request.headers.get("x-tenra-user")) {
    tier = await resolveTier(env.QUOTA, env.REVENUECAT_SECRET_KEY, body.user).catch(() => undefined);
  }
  const record: FeedbackRecord = {
    at: new Date().toISOString(),
    text: body.text,
    mood: body.mood,
    source: body.source,
    resolved: body.resolved,
    reason: body.reason,
    exchange: body.exchange,
    prompt: body.exchange ? PROMPT_VERSION : undefined,
    app: body.app,
    os: body.os,
    locale: body.locale,
    country,
    tier,
  };
  await storeFeedback(env.QUOTA, record);
  if (env.TELEGRAM_BOT_TOKEN && env.TELEGRAM_CHAT_ID) {
    ctx.waitUntil(notifyOwner(env.TELEGRAM_BOT_TOKEN, env.TELEGRAM_CHAT_ID, record));
  }
  return json({ ok: true });
}

async function valuation(request: Request, env: Env, config: Config): Promise<Response> {
  if (!config.valuationEnabled) return fail(503, "disabled");
  const userId = request.headers.get("x-tenra-user");
  if (!isValidUserId(userId)) return fail(401, "user");

  const bytes = new Uint8Array(await request.arrayBuffer());
  let body;
  try {
    body = parseValuationRequest(new TextDecoder().decode(bytes));
  } catch (error) {
    if (error instanceof ValidationError) return fail(400, "invalid", { reason: error.code });
    throw error;
  }

  const caller = await identify(request, env, config, bytes, body.user, userId);
  if (caller instanceof Response) return caller;
  const { tier, quotaId } = caller;

  const quota = await consumeValuation(durableCounters(env.COUNTERS), quotaId, tier, config);
  if (!quota.allowed) return fail(429, quota.reason === "global" ? "busy" : "quota", { tier, used: quota.used, limit: quota.limit });

  const client = new Anthropic({ apiKey: env.ANTHROPIC_API_KEY, maxRetries: 1 });
  const now = new Date();
  try {
    const valuation = await valuate((params) => client.beta.messages.stream(params).finalMessage(), valuationConfig(config), body.asset, now);
    if (valuation.searches.every((s) => s.outcome.refused)) return fail(422, "refused");
    return json({
      ...valuation.result,
      searches: valuation.searches.reduce((n, s) => n + s.outcome.usage.searches, 0),
      model: valuation.model,
      fallback: valuation.usedFallback,
      prompt: VALUATION_PROMPT_VERSION,
      tier,
      quota: { used: quota.used, limit: quota.limit },
    });
  } catch (error) {
    const payload = errorPayload(error);
    console.log(`valuation error ${payload.code}${error instanceof Anthropic.APIError ? ` ${error.status}` : ""}`);
    return fail(502, "upstream", { ...payload });
  }
}

async function attest(request: Request, env: Env, appId: string): Promise<Response> {
  let input: { keyId?: unknown; attestation?: unknown; challenge?: unknown };
  try {
    const text = await request.text();
    if (text.length > 64 * 1024) return fail(400, "invalid", { reason: "size" });
    input = JSON.parse(text);
  } catch {
    return fail(400, "invalid", { reason: "json" });
  }
  const { keyId, attestation, challenge } = input;
  if (typeof keyId !== "string" || !isValidKeyId(keyId) || typeof attestation !== "string" || typeof challenge !== "string") {
    return fail(400, "invalid", { reason: "fields" });
  }
  try {
    const stored = await registerKey(env.QUOTA, { keyId, attestation, challenge }, { appId });
    return json({ ok: true, environment: stored.environment });
  } catch (error) {
    if (error instanceof AttestError) {
      console.log(`attest ${error.reason}`);
      return fail(400, "attestation", { reason: error.reason });
    }
    throw error;
  }
}
