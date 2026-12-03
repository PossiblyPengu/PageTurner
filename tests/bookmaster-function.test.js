import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import { onRequest } from "../functions/api/bookmaster/[path].js";

// The bridge every BookMaster call goes through (docs/js/bookmaster.js and the app's
// BookMasterClient). Its secret lives only in the deployment; the client sends a route name
// and nothing else. These pin what it will and won't carry.

const ENV = { PAGETURNER_SECRET: "bridge" };

/** A request as Pages hands it over: `path` is the [path] segment, `query` the search. */
const call = (path, { method = "POST", body = "{}", query = "", headers = {}, env = ENV } = {}) => {
  const request = new Request(`https://pageturner.pages.dev/api/bookmaster/${path}${query}`, {
    method,
    headers: { "content-type": "application/json", ...headers },
    body: method === "GET" || method === "HEAD" ? undefined : body,
  });
  return onRequest({ request, env, params: { path: path.split("/") } });
};

let upstream;
beforeEach(() => {
  upstream = vi.fn(async () =>
    new Response(JSON.stringify({ ok: true }), {
      status: 200,
      headers: { "content-type": "application/json" },
    }));
  vi.stubGlobal("fetch", upstream);
});
afterEach(() => vi.unstubAllGlobals());

describe("/api/bookmaster/<path>", () => {
  it("carries a named route into BookMaster's own namespace, with the bridge secret", async () => {
    const res = await call("progress");
    const [url, init] = upstream.mock.calls[0];
    expect(url.toString()).toBe("https://bookmaster.pages.dev/api/pageturner/progress");
    expect(init.headers.authorization).toBe("Bearer bridge");
    expect(init.method).toBe("POST");
    expect(init.body).toBe("{}");
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ ok: true });
  });

  it("sends a link code to redeem, and the push key to its own route", async () => {
    await call("link", { body: '{"code":"abc"}' });
    await call("push-key");
    expect(upstream.mock.calls[0][0].toString()).toBe("https://bookmaster.pages.dev/api/pageturner/redeem");
    expect(upstream.mock.calls[1][0].toString()).toBe("https://bookmaster.pages.dev/api/push/key");
  });

  it("refuses a route that is not on the list, without asking anyone", async () => {
    expect((await call("secrets")).status).toBe(404);
    // a second segment is not a route either, however it is shaped
    expect((await call("book/../secrets")).status).toBe(404);
    expect((await call("pageturner/redeem")).status).toBe(404);
    expect(upstream).not.toHaveBeenCalled();
  });

  it("is off without the bridge secret", async () => {
    const res = await call("progress", { env: {} });
    expect(res.status).toBe(503);
    expect(upstream).not.toHaveBeenCalled();
  });

  it("takes GET and POST, and nothing else", async () => {
    expect((await call("shelf", { method: "PUT" })).status).toBe(405);
    expect(upstream).not.toHaveBeenCalled();
    expect((await call("shelf", { method: "GET" })).status).toBe(200);
  });

  it("a GET takes its params in the query string and sends no body", async () => {
    const res = await call("book", { method: "GET", query: "?username=reader&ub=pin-1" });
    const [url, init] = upstream.mock.calls[0];
    const at = new URL(url.toString());
    expect(at.pathname).toBe("/api/pageturner/book");
    expect(at.searchParams.get("username")).toBe("reader");
    expect(at.searchParams.get("ub")).toBe("pin-1");
    expect(init.body).toBeUndefined();
    expect(init.headers["content-type"]).toBeUndefined();
    expect(res.status).toBe(200);
  });

  it("passes the reader's device key through, and only when there is one", async () => {
    await call("progress", { headers: { "x-pt-key": "k".repeat(32) } });
    await call("progress");
    expect(upstream.mock.calls[0][1].headers["x-pt-key"]).toBe("k".repeat(32));
    expect(upstream.mock.calls[1][1].headers["x-pt-key"]).toBeUndefined();
  });

  it("gives back BookMaster's status and body as they are", async () => {
    upstream.mockImplementationOnce(async () =>
      new Response('{"error":"Unknown reader"}', {
        status: 404,
        headers: { "content-type": "application/json" },
      }));
    const res = await call("shelf", { method: "GET" });
    expect(res.status).toBe(404);
    expect(await res.text()).toBe('{"error":"Unknown reader"}');
    expect(res.headers.get("content-type")).toBe("application/json");
  });

  it("lets nothing cache one reader's shelf, chat or progress", async () => {
    // a GET carries no validator of its own: no-store is what stops a browser showing yesterday's shelf
    const read = await call("shelf", { method: "GET" });
    const refused = await call("secrets", { method: "GET" });
    expect(read.headers.get("cache-control")).toBe("no-store");
    expect(refused.headers.get("cache-control")).toBe("no-store");
  });

  it("answers 502 when BookMaster can't be reached — the answer clients park and retry", async () => {
    upstream.mockImplementationOnce(async () => {
      throw new Error("offline");
    });
    const res = await call("progress");
    expect(res.status).toBe(502);
    expect((await res.json()).error).toMatch(/can't be reached/i);
  });
});
