import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import { onRequestPost, DEFAULT_MODEL } from "../functions/api/story.js";

const KEY = "k".repeat(32);
const ENV = { PAGETURNER_SECRET: "bridge" };
let bookmaster;
beforeEach(() => {
  bookmaster = vi.fn(async (_url, init) =>
    new Response("{}", { status: init.headers["x-pt-key"] === KEY ? 200 : 404 }));
  vi.stubGlobal("fetch", bookmaster);
});
afterEach(() => vi.unstubAllGlobals());

const call = (body, { key = KEY, user = "reader", ai, env = ENV, ip } = {}) => {
  const run = ai ?? vi.fn(async () => ({ response: " A summary. " }));
  const request = new Request("https://pageturner.pages.dev/api/story", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      ...(key ? { "x-pt-key": key } : {}),
      ...(user ? { "x-pt-user": user } : {}),
      ...(ip ? { "cf-connecting-ip": ip } : {}),
    },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
  return { run, response: onRequestPost({ request, env: { ...env, AI: { run } } }) };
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

  it("needs the BookMaster username and device key", async () => {
    for (const opts of [{ key: null }, { user: null }]) {
      const { run, response } = call({ system: "", prompt: "x" }, opts);
      expect((await read(response)).status).toBe(401);
      expect(run).not.toHaveBeenCalled();
    }
    expect(bookmaster).not.toHaveBeenCalled();
  });

  it("asks BookMaster whether the key is that reader's, and remembers a good one", async () => {
    const wrong = call({ system: "", prompt: "x" }, { key: "w".repeat(32), user: "someone" });
    expect((await read(wrong.response)).status).toBe(401);
    expect(wrong.run).not.toHaveBeenCalled();
    const [url, init] = bookmaster.mock.calls[0];
    expect(new URL(url).pathname).toBe("/api/pageturner/quotes");
    expect(new URL(url).searchParams.get("username")).toBe("someone");
    expect(init.headers.authorization).toBe("Bearer bridge");

    bookmaster.mockClear();
    expect((await read(call({ system: "", prompt: "x" }, { user: "kept" }).response)).status).toBe(200);
    expect((await read(call({ system: "", prompt: "x" }, { user: "kept" }).response)).status).toBe(200);
    expect(bookmaster).toHaveBeenCalledTimes(1);
  });

  it("answers 503 when BookMaster can't say", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => { throw new Error("offline"); }));
    const { run, response } = call({ system: "", prompt: "x" }, { user: "offline" });
    expect((await read(response)).status).toBe(503);
    expect(run).not.toHaveBeenCalled();
    expect((await read(call({ system: "", prompt: "x" }, { env: {} }).response)).status).toBe(503);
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

  it("remembers a refused key too, so a bad one is not asked over and over", async () => {
    bookmaster.mockClear();
    const bad = { key: "b".repeat(32), user: "badkey" };
    expect((await read(call({ system: "", prompt: "x" }, bad).response)).status).toBe(401);
    expect((await read(call({ system: "", prompt: "x" }, bad).response)).status).toBe(401);
    expect(bookmaster).toHaveBeenCalledTimes(1);
  });

  // last: it uses up a reader's minute
  it("stops a flood from one reader before the model is asked", async () => {
    const flood = { user: "flood", ip: "203.0.113.7" };
    let allowed = 0;
    let refused = null;
    for (let i = 0; i < 130; i++) {
      const { run, response } = call({ system: "", prompt: "x" }, flood);
      const { status } = await read(response);
      if (status !== 200) {
        refused = status;
        expect(run).not.toHaveBeenCalled();
        break;
      }
      allowed += 1;
    }
    expect(allowed).toBe(120);
    expect(refused).toBe(429);
  });

  it("is off without the binding", async () => {
    const request = new Request("https://x/api/story", { method: "POST", headers: { "x-pt-key": KEY }, body: "{}" });
    expect((await onRequestPost({ request, env: {} })).status).toBe(503);
  });

  // The windows above are the isolate's own, so a Worker's real allowance is the limit times its isolates. Where the
  // deployment binds `STORY_QUOTA` the same windows are counted in KV too. `vi.resetModules()` and a fresh import is a
  // second isolate: no memory windows, the same KV.
  const fakeKV = () => {
    const values = new Map();
    return {
      values,
      get: vi.fn(async (key) => values.get(key) ?? null),
      put: vi.fn(async (key, value) => { values.set(key, value); }),
    };
  };
  const post = (module, env, { user = "shared", ip } = {}) => {
    const run = vi.fn(async () => ({ response: "A summary." }));
    const request = new Request("https://pageturner.pages.dev/api/story", {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "x-pt-key": KEY,
        "x-pt-user": user,
        ...(ip ? { "cf-connecting-ip": ip } : {}),
      },
      body: JSON.stringify({ system: "", prompt: "x" }),
    });
    return { run, response: module.onRequestPost({ request, env: { ...env, AI: { run } } }) };
  };

  it("holds a reader's limit across isolates when STORY_QUOTA is bound", async () => {
    vi.resetModules();
    const shared = fakeKV();
    const env = { ...ENV, STORY_QUOTA: shared };
    const reader = { user: "shared-across", ip: "198.51.100.11" };
    const first = await import("../functions/api/story.js");
    let allowed = 0;
    for (let i = 0; i < 130; i++) {
      const { status } = await read(post(first, env, reader).response);
      if (status !== 200) {
        expect(status).toBe(429);
        break;
      }
      allowed += 1;
    }
    expect(allowed).toBe(120);

    // a second isolate: its own empty memory, the count the first one left in KV
    vi.resetModules();
    const second = await import("../functions/api/story.js");
    const { run, response } = post(second, env, reader);
    expect((await read(response)).status).toBe(429);
    expect(run).not.toHaveBeenCalled();
  });

  it("without the binding each isolate has its own allowance, as before", async () => {
    vi.resetModules();
    const env = { ...ENV };
    const reader = { user: "per-isolate", ip: "198.51.100.12" };
    const first = await import("../functions/api/story.js");
    let allowed = 0;
    for (let i = 0; i < 130; i++) {
      const { status } = await read(post(first, env, reader).response);
      if (status !== 200) break;
      allowed += 1;
    }
    expect(allowed).toBe(120);
    // nothing shared to carry it: the next isolate starts again
    vi.resetModules();
    const second = await import("../functions/api/story.js");
    expect((await read(post(second, env, reader).response)).status).toBe(200);
  });

  it("a KV that throws leaves the request working", async () => {
    vi.resetModules();
    const broken = {
      get: vi.fn(async () => { throw new Error("kv down"); }),
      put: vi.fn(async () => { throw new Error("kv down"); }),
    };
    const module = await import("../functions/api/story.js");
    const { run, response } = post(module, { ...ENV, STORY_QUOTA: broken }, { user: "kv-fails", ip: "198.51.100.13" });
    expect(await read(response)).toEqual({ status: 200, body: { text: "A summary." } });
    expect(run).toHaveBeenCalledTimes(1);
    expect(broken.get).toHaveBeenCalled();
  });
});
