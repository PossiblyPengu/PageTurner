/**
 * /api/story — The Story So Far and Who's This? where Apple's on-device model won't
 * answer (it refuses the sex and violence of many novels) or isn't there.
 *
 * Pages Function over Workers AI (the `AI` binding in wrangler.toml). The app posts
 * one request's text — only what the reader has already read — and gets the model's
 * answer back; nothing is stored. The reader's BookMaster device key (`x-pt-key`) is
 * required, so the endpoint is not an open model for anyone to use.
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

const looksTooLong = (message) => /context|too long|too many tokens|max.*tokens|length/i.test(message);

export const onRequestPost = async ({ request, env }) => {
  if (!env.AI) return json(503, { error: "Summaries aren't set up on this deployment" });
  const key = request.headers.get("x-pt-key") || "";
  if (key.length < 16 || key.length > 256) return json(401, { error: "Link BookMaster to use this" });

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
