/**
 * /api/story — The Story So Far and Who's This? where Apple's on-device model won't
 * answer (it refuses the sex and violence of many novels) or isn't there.
 *
 * Pages Function over Workers AI (the `AI` binding in wrangler.toml). The app posts
 * one request's text — only what the reader has already read — and gets the model's
 * answer back; nothing is stored. The reader's BookMaster username (`x-pt-user`) and
 * device key (`x-pt-key`) are checked with BookMaster before the model is asked, so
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
const known = new Map();

// BookMaster answers any of its reader routes with 404 "Unknown reader" unless the key
// is the one it minted for that username. A good pair is remembered for an hour.
async function readerOk(env, user, key) {
  const id = `${user}\n${key}`;
  if ((known.get(id) ?? 0) > Date.now()) return true;
  const url = new URL(`${BM(env)}/api/pageturner/quotes`);
  url.searchParams.set("username", user);
  url.searchParams.set("ub", "-");
  const res = await fetch(url, {
    headers: { authorization: `Bearer ${env.PAGETURNER_SECRET}`, "x-pt-key": key },
    signal: AbortSignal.timeout(10_000),
  });
  if (res.status === 404 || res.status === 401) return false;
  if (!res.ok) throw new Error(`BookMaster answered ${res.status}`);
  if (known.size > 1000) known.clear();
  known.set(id, Date.now() + KEY_TTL);
  return true;
}

const looksTooLong = (message) => /context|too long|too many tokens|max.*tokens|length/i.test(message);

export const onRequestPost = async ({ request, env }) => {
  if (!env.AI) return json(503, { error: "Summaries aren't set up on this deployment" });
  if (!env.PAGETURNER_SECRET) return json(503, { error: "Summaries aren't set up on this deployment" });
  const key = request.headers.get("x-pt-key") || "";
  const user = request.headers.get("x-pt-user") || "";
  if (key.length < 16 || key.length > 256 || !user || user.length > 64)
    return json(401, { error: "Link BookMaster to use this" });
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
  }
  const text = (result?.response ?? result?.choices?.[0]?.message?.content ?? "").trim();
  if (!text) return json(502, { error: "The model gave no answer." });
  return json(200, { text });
};

export const onRequest = () => json(405, { error: "Method not allowed" });
