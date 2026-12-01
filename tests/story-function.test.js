import { describe, it, expect, vi } from "vitest";
import { onRequestPost, DEFAULT_MODEL } from "../functions/api/story.js";

const KEY = "k".repeat(32);
const call = (body, { key = KEY, ai } = {}) => {
  const run = ai ?? vi.fn(async () => ({ response: " A summary. " }));
  const request = new Request("https://pageturner.pages.dev/api/story", {
    method: "POST",
    headers: { "content-type": "application/json", ...(key ? { "x-pt-key": key } : {}) },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
  return { run, response: onRequestPost({ request, env: { AI: { run } } }) };
};
const read = async (p) => {
  const r = await p;
  return { status: r.status, body: await r.json() };
};

describe("/api/story", () => {
  it("answers with the model's text, trimmed, asked with the system and prompt", async () => {
    const { run, response } = call({ system: "Summarize.", prompt: "Text", max_tokens: 9999, temperature: 0.3 });
    expect(await read(response)).toEqual({ status: 200, body: { text: "A summary." } });
    const [model, input] = run.mock.calls[0];
    expect(model).toBe(DEFAULT_MODEL);
    expect(input.messages).toEqual([
      { role: "system", content: "Summarize." },
      { role: "user", content: "Text" },
    ]);
    expect(input.max_tokens).toBe(600);
    expect(input.temperature).toBe(0.3);
  });

  it("reads an OpenAI-shaped reply too", async () => {
    const ai = vi.fn(async () => ({ choices: [{ message: { content: "Done." } }] }));
    expect((await read(call({ system: "", prompt: "x" }, { ai }).response)).body.text).toBe("Done.");
  });

  it("needs the BookMaster device key", async () => {
    const { run, response } = call({ system: "", prompt: "x" }, { key: null });
    expect((await read(response)).status).toBe(401);
    expect(run).not.toHaveBeenCalled();
  });

  it("refuses bad and oversized requests without asking the model", async () => {
    for (const [body, status] of [
      ["not json", 400],
      [{ system: "", prompt: "" }, 400],
      [{ system: 1, prompt: "x" }, 400],
      [{ system: "", prompt: "x".repeat(24_001) }, 413],
    ]) {
      const { run, response } = call(body);
      expect((await read(response)).status).toBe(status);
      expect(run).not.toHaveBeenCalled();
    }
  });

  it("says too long when the model's window is exceeded, 502 otherwise", async () => {
    const tooLong = vi.fn(async () => { throw new Error("AiError: context window exceeded"); });
    expect((await read(call({ system: "", prompt: "x" }, { ai: tooLong }).response)).status).toBe(413);
    const broken = vi.fn(async () => { throw new Error("internal"); });
    expect((await read(call({ system: "", prompt: "x" }, { ai: broken }).response)).status).toBe(502);
    const empty = vi.fn(async () => ({ response: "  " }));
    expect((await read(call({ system: "", prompt: "x" }, { ai: empty }).response)).status).toBe(502);
  });

  it("is off without the binding", async () => {
    const request = new Request("https://x/api/story", { method: "POST", headers: { "x-pt-key": KEY }, body: "{}" });
    expect((await onRequestPost({ request, env: {} })).status).toBe(503);
  });
});
