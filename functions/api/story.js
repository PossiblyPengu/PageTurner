/**
 * /api/story — The Story So Far and Who's This? where Apple's on-device model won't
 * answer (it refuses the sex and violence of many novels) or isn't there.
 *
 * Pages Function over Workers AI (the `AI` binding in wrangler.toml). The app posts
 * one request's text — only what the reader has already read — and gets the model's
 * answer back; nothing is stored. The reader's BookMaster username (`x-tl-user`) and
 * device key (`x-tl-key`) are checked with BookMaster before the model is asked, so
 * only linked readers can use it.
 */

export const DEFAULT_MODEL = "@cf/mistralai/mistral-small-3.1-24b-instruct";
const MAX_SYSTEM = 2_000;
const MAX_PROMPT = 24_000;
const MAX_TOKENS = 600;

const json = (status, body) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });

const BM = (env) => env.BOOKMASTER_URL || "https://bookmaster.pages.dev";
const KEY_TTL = 60 * 60 * 1000;
const REFUSAL_TTL = 60 * 1000;
const known = new Map();
// A rejected pair is remembered for a minute too, so one bad key being hammered is one BookMaster call, not thousands.
const refused = new Map();

// Best-effort local quotas per isolate, backed by shared KV windows when STORY_QUOTA is bound. Memory alone cannot
// guarantee a total across a Worker’s isolates; the shared counts prevent runaway usage across them, while a missing or
// failed KV leaves the local safeguards in place.
// A recap makes a call per chapter, so the minute is generous on purpose; the day cap is what really matters.
const MINUTE = 60_000;
const DAY = 24 * 60 * 60_000;
const LIMITS = { readerMinute: 120, readerDay: 2_000, addressMinute: 240, addressDay: 4_000 };
const MAX_IN_FLIGHT = 6;
const TOO_MANY = { error: "Too many summaries just now. Try again in a minute." };
const used = new Map();
let inFlight = 0;

/// Count this call against `key`; answer whether that took it over `limit` in the last `window`.
function overLimit(key, limit, window) {
  const now = Date.now();
  const times = (used.get(key) || []).filter((t) => now - t < window);
  if (times.length >= limit) {
    if (used.size > 2_000) used.clear();
    else used.set(key, times);
    return true;
  }
  times.push(now);
  used.set(key, times);
  return false;
}

/// Count the same fixed time bucket in the shared KV when available. KV is eventually consistent, so this is a cap,
/// not an exact tally; if unbound or unavailable, the local memory limit remains the fallback.
async function overSharedLimit(env, key, limit, window) {
  const store = env.STORY_QUOTA;
  if (!store || typeof store.get !== "function" || typeof store.put !== "function") return false;
  const kvKey = `${key}:${Math.floor(Date.now() / window)}`;
  try {
    const count = Number(await store.get(kvKey)) || 0;
    if (count >= limit) return true;
    await store.put(kvKey, String(count + 1), { expirationTtl: Math.ceil(window / 1000) + 60 });
  } catch {
    return false;
  }
  return false;
}
// BookMaster answers any of its reader routes with 404 "Unknown reader" unless the key
// is the one it minted for that username. A good pair is remembered for an hour.
async function readerOk(env, user, key) {
  const id = `${user}\n${key}`;
  if ((known.get(id) ?? 0) > Date.now()) return true;
  if ((refused.get(id) ?? 0) > Date.now()) return false;
  const url = new URL(`${BM(env)}/api/readileaf/quotes`);
  url.searchParams.set("username", user);
  url.searchParams.set("ub", "-");
  const res = await fetch(url, {
    // READILEAF_SECRET now; the old name stays taken while the projects move over.
    headers: { authorization: `Bearer ${env.READILEAF_SECRET || env.TURNLEAF_SECRET}`, "x-tl-key": key },
    signal: AbortSignal.timeout(10_000),
  });
  if (res.status === 404 || res.status === 401) {
    if (refused.size > 1_000) refused.clear();
    refused.set(id, Date.now() + REFUSAL_TTL);
    return false;
  }
  if (!res.ok) throw new Error(`BookMaster answered ${res.status}`);
  if (known.size > 1000) known.clear();
  known.set(id, Date.now() + KEY_TTL);
  return true;
}

const looksTooLong = (message) => /context|too long|too many tokens|max.*tokens|length/i.test(message);

export const onRequestPost = async ({ request, env }) => {
  if (!env.AI) return json(503, { error: "Summaries aren't set up on this deployment" });
  // READILEAF_SECRET now; the old name stays taken while the projects move over.
  const secret = env.READILEAF_SECRET || env.TURNLEAF_SECRET;
  if (!secret) return json(503, { error: "Summaries aren't set up on this deployment" });
  const key = request.headers.get("x-tl-key") || "";
  const user = request.headers.get("x-tl-user") || "";
  if (key.length < 16 || key.length > 256 || !user || user.length > 64)
    return json(401, { error: "Link BookMaster to use this" });
  // counted before BookMaster is asked, so a flood is stopped here rather than at the bridge
  const address = request.headers.get("cf-connecting-ip") || "unknown";
  const windows = [
    [`r:${user}:m`, LIMITS.readerMinute, MINUTE],
    [`r:${user}:d`, LIMITS.readerDay, DAY],
    [`a:${address}:m`, LIMITS.addressMinute, MINUTE],
    [`a:${address}:d`, LIMITS.addressDay, DAY],
  ];
  // Preserve the per-isolate guard and enforce the same buckets across isolates when KV is configured.
  if (windows.some(([windowKey, limit, span]) => overLimit(windowKey, limit, span))) return json(429, TOO_MANY);
  if ((await Promise.all(windows.map(([windowKey, limit, span]) => overSharedLimit(env, windowKey, limit, span)))).includes(true))
    return json(429, TOO_MANY);
  if (inFlight >= MAX_IN_FLIGHT) return json(429, { error: "Busy — try again in a moment." });
  try {
    if (!(await readerOk(env, user, key))) return json(401, { error: "Link BookMaster to use this" });
  } catch {
    return json(503, { error: "BookMaster can't be reached. Try again later." });
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return json(400, { error: "Bad request" });
  }
  const { system, prompt } = body || {};
  if (typeof system !== "string" || typeof prompt !== "string" || !prompt.trim())
    return json(400, { error: "Bad request" });
  if (system.length > MAX_SYSTEM || prompt.length > MAX_PROMPT) return json(413, { error: "Too long" });
  const maxTokens = Math.min(MAX_TOKENS, Math.max(16, Number(body.max_tokens) || 220));
  const temperature = Math.min(1, Math.max(0, Number(body.temperature) || 0));

  let result;
  inFlight += 1;
  try {
    result = await env.AI.run(env.STORY_MODEL || DEFAULT_MODEL, {
      messages: [
        { role: "system", content: system },
        { role: "user", content: prompt },
      ],
      max_tokens: maxTokens,
      temperature,
    });
  } catch (error) {
    const message = String(error?.message || error);
    if (looksTooLong(message)) return json(413, { error: "Too long" });
    return json(502, { error: "The model couldn't answer. Try again later." });
  } finally {
    inFlight -= 1;
  }
  const text = (result?.response ?? result?.choices?.[0]?.message?.content ?? "").trim();
  if (!text) return json(502, { error: "The model gave no answer." });
  return json(200, { text });
};

export const onRequest = () => json(405, { error: "Method not allowed" });
