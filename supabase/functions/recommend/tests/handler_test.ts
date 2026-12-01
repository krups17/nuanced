import { assert, assertEquals, assertMatch } from "@std/assert";
import Anthropic from "@anthropic-ai/sdk";
import { createHandler } from "../handler.ts";
import type { RecResponse } from "../types.ts";
import {
  CountingLimiter,
  FakeModel,
  fallback,
  message,
  OTHER_USER_TOKEN,
  post,
  readSampleRequest,
  readSampleResponse,
  type Scripted,
  scriptFor,
  searchCall,
  searchError,
  testDeps,
  text,
  urlsIn,
  USER_TOKEN,
} from "./fakes.ts";

const sample = readSampleResponse();
const goodOutput = { products: sample.products, notes: sample.notes };
const goodScript = () => scriptFor(goodOutput, urlsIn(sample));

async function call(handler: (r: Request) => Promise<Response>, req: Request) {
  const res = await handler(req);
  return { status: res.status, headers: res.headers, body: await res.json() };
}

Deno.test("only POST", async () => {
  const { deps } = testDeps(new FakeModel([]));
  const res = await createHandler(deps)(new Request("http://localhost/recommend"));
  assertEquals(res.status, 405);
  assertEquals(res.headers.get("allow"), "POST");
});

Deno.test("auth: missing, invalid, unavailable and anonymous are all refused before any work", async () => {
  const fake = new FakeModel(goodScript());
  const { deps, cache } = testDeps(fake);
  const h = createHandler(deps);
  assertEquals((await call(h, post(readSampleRequest(), null))).status, 401);
  assertEquals((await call(h, post(readSampleRequest(), "not-a-token"))).status, 401);
  assertEquals((await call(h, post(readSampleRequest(), "token-auth-down"))).status, 503);
  const anon = await call(h, post(readSampleRequest(), "token-anon"));
  assertEquals([anon.status, anon.body.error], [403, "account_required"]);
  const basic = await h(
    new Request("http://localhost/recommend", { method: "POST", headers: { authorization: "Basic abc" } }),
  );
  assertEquals(basic.status, 401);
  assertEquals(fake.calls.length, 0);
  assertEquals(cache.reads, 0);
});

Deno.test("bad bodies are 400/413 with reasons", async () => {
  const { deps } = testDeps(new FakeModel([]));
  const h = createHandler(deps);
  assertEquals((await call(h, post("{nope"))).body.error, "invalid_json");
  const invalid = await call(h, post({ ...readSampleRequest(), depth: "dark" }));
  assertEquals(invalid.status, 400);
  assert(invalid.body.problems.some((p: string) => p.startsWith("depth")));
  assertEquals((await call(h, post("x".repeat(9000)))).status, 413);
});

function streamingPost(headers: Record<string, string>) {
  const state = { pulled: 0, cancelled: false };
  // highWaterMark 0: no chunk is pulled ahead, so every pull is the handler reading.
  const body = new ReadableStream<Uint8Array>({
    pull(controller) {
      state.pulled++;
      controller.enqueue(new Uint8Array(1024).fill(0x20));
    },
    cancel() {
      state.cancelled = true;
    },
  }, { highWaterMark: 0 });
  const req = new Request("http://localhost/recommend", {
    method: "POST",
    headers: { authorization: `Bearer ${USER_TOKEN}`, ...headers },
    body,
  });
  return { req, state };
}

Deno.test("an oversized body is refused without being read in full", async () => {
  const { deps } = testDeps(new FakeModel([]));
  const h = createHandler(deps);

  // Declared too big: refused from the header, nothing read.
  const declared = streamingPost({ "content-length": "10000000" });
  assertEquals((await h(declared.req)).status, 413);
  assertEquals(declared.state.pulled, 0);
  assert(declared.state.cancelled, "stream released");

  // Not declared (an endless stream): reading stops just past the cap and the stream is cancelled.
  const endless = streamingPost({});
  assertEquals((await h(endless.req)).status, 413);
  assert(endless.state.cancelled, "stream cancelled");
  assert(endless.state.pulled <= 10, `read ${endless.state.pulled} KB`);
});

Deno.test("cache miss: two model calls, validated products, cached without personal data, timestamps Swift can parse", async () => {
  const fake = new FakeModel(goodScript());
  const { deps, cache, logs } = testDeps(fake);
  const { status, body } = await call(createHandler(deps), post(readSampleRequest()));
  assertEquals(status, 200, JSON.stringify(body));
  const r = body as RecResponse;
  assertEquals(r.products.length, 3);
  assertEquals(fake.calls.length, 2);
  assertEquals(r.meta.cached, false);
  assertEquals(r.meta.model, "claude-opus-5-5");
  assertEquals(r.meta.generatedAt, "2026-12-01T18:00:00Z");
  assertEquals(r.meta.expiresAt, "2026-12-08T18:00:00Z");
  assertMatch(r.meta.generatedAt, /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/);
  assertEquals(r.meta.nuances.map((n) => n.ref), ["n1", "n2"]);
  assertEquals(r.meta.searches, 1);

  assertEquals(cache.entries.size, 1);
  const stored = JSON.stringify([...cache.entries.values()][0]);
  for (
    const personal of ["00000000-0000-4000-8000-000000000001", USER_TOKEN, "38.2", "43.5", "skinLab", '"source":"user"']
  ) {
    assert(!stored.includes(personal), `cache entry contains ${personal}`);
  }
  assert(logs.some((l) => l.event === "model_usage"));
  assert(!JSON.stringify(logs).includes(USER_TOKEN));
});

Deno.test("cache hit: no model call and no rate-limit charge", async () => {
  const fake = new FakeModel(goodScript());
  const { deps, limiter } = testDeps(fake);
  const h = createHandler(deps);
  await call(h, post(readSampleRequest()));
  const second = await call(
    h,
    post({ ...readSampleRequest(), undertoneScore: 0.35, skinLab: { l: 36, a: 12, b: 18 } }),
  );
  assertEquals(second.status, 200);
  assertEquals(second.body.meta.cached, true);
  assertEquals(fake.calls.length, 2);
  assertEquals([...limiter.counts.values()], [1]);
});

Deno.test("a cache hit reports the current request's nuances, never the ones of whoever filled the cache", async () => {
  const fake = new FakeModel(goodScript());
  const { deps, cache } = testDeps(fake);
  const h = createHandler(deps);
  const a = readSampleRequest();
  a.nuances = [...a.nuances!, { kind: "textureOrScarring", area: "cheeks", source: "user" }];
  const first = await call(h, post(a));
  assertEquals(first.body.meta.nuancesNotApplicable.length, 1);
  assertEquals(
    JSON.stringify([...cache.entries.values()][0].response.meta.nuancesNotApplicable),
    "[]",
    "not stored with the cache entry",
  );

  // Another user, same bucket, without that nuance: a hit, with nothing skipped.
  const second = await call(h, post(readSampleRequest(), OTHER_USER_TOKEN));
  assertEquals(second.body.meta.cached, true);
  assertEquals(second.body.meta.nuancesNotApplicable, []);
  assertEquals(fake.calls.length, 2);

  // And one with a different skipped nuance sees their own.
  const c = readSampleRequest();
  c.nuances = [...c.nuances!, { kind: "visiblePores", area: "cheeks", source: "scan" }];
  const third = await call(h, post(c, OTHER_USER_TOKEN));
  assertEquals(third.body.meta.cached, true);
  assertEquals(third.body.meta.nuancesNotApplicable.map((s: { kind: string }) => s.kind), ["visiblePores"]);
  assertEquals(third.body.meta.nuances.map((n: { ref: string }) => n.ref), ["n1", "n2"]);
});

Deno.test("expired cache entries are not served", async () => {
  const fake = new FakeModel([...goodScript(), ...goodScript()]);
  let now = new Date("2026-12-01T18:00:00Z");
  const { deps } = testDeps(fake, { now: () => now });
  const h = createHandler(deps);
  await call(h, post(readSampleRequest()));
  now = new Date("2026-12-09T00:00:00Z");
  const again = await call(h, post(readSampleRequest()));
  assertEquals(again.body.meta.cached, false);
  assertEquals(fake.calls.length, 4);
});

Deno.test("rate limit: the 11th uncached request in a day is refused without calling the model", async () => {
  const fake = new FakeModel([]);
  const { deps, limiter } = testDeps(fake);
  limiter.counts.set("00000000-0000-4000-8000-000000000001", 10);
  const res = await call(createHandler(deps), post(readSampleRequest()));
  assertEquals([res.status, res.body.error], [429, "rate_limited"]);
  assertEquals(res.headers.get("retry-after"), String(24 * 3600 - 18 * 3600));
  assertEquals(fake.calls.length, 0);
});

Deno.test("the global daily limit stops everyone with a clear try-again-tomorrow error", async () => {
  const fake = new FakeModel(goodScript());
  const { deps } = testDeps(fake, { rateLimiter: new CountingLimiter(10, 0) });
  const res = await call(createHandler(deps), post(readSampleRequest()));
  assertEquals([res.status, res.body.error], [429, "daily_budget_reached"]);
  assert(res.body.message.includes("Nuanced") && res.body.message.includes("try again tomorrow"));
  assertEquals(res.headers.get("retry-after"), String(6 * 3600));
  assertEquals(fake.calls.length, 0);
});

Deno.test("rate limiter failure fails closed", async () => {
  const fake = new FakeModel(goodScript());
  const { deps, limiter } = testDeps(fake);
  limiter.fail = true;
  const res = await call(createHandler(deps), post(readSampleRequest()));
  assertEquals([res.status, res.body.error], [503, "rate_limit_unavailable"]);
  assertEquals(fake.calls.length, 0);
});

Deno.test("a cache read failure is treated as a miss (still rate-limited)", async () => {
  const fake = new FakeModel(goodScript());
  const { deps, cache, limiter, logs } = testDeps(fake);
  cache.failReads = true;
  const res = await call(createHandler(deps), post(readSampleRequest()));
  assertEquals(res.status, 200);
  assertEquals([...limiter.counts.values()], [1]);
  assert(logs.some((l) => l.event === "cache_read_failed"));
});

Deno.test("invalid model output is a 502 with reason codes only, the detail goes to logs, and nothing is cached", async () => {
  const bad = structuredClone(goodOutput);
  bad.products.forEach((p) => (p.whereToBuy[0].url = "https://invented.example/x"));
  bad.products[0].reasons[0] = "Covers every flaw.";
  const fake = new FakeModel(scriptFor(bad, urlsIn(sample)));
  const { deps, cache, logs } = testDeps(fake);
  const res = await call(createHandler(deps), post(readSampleRequest()));
  assertEquals([res.status, res.body.error], [502, "model_output_invalid"]);
  assertEquals(res.body.problems, ["no_store", "url_not_from_search", "wording"]);
  for (const leak of ["invented.example", "flaw", "Sample Beauty"]) {
    assert(!JSON.stringify(res.body).includes(leak), leak);
  }
  assert(JSON.stringify(logs).includes("invented.example"), "full detail is logged");
  assertEquals(cache.entries.size, 0);
});

Deno.test("partly invalid output keeps the good products; the client sees a count and codes, not the product", async () => {
  const partly = structuredClone(goodOutput);
  partly.products[2].sources = [];
  const fake = new FakeModel(scriptFor(partly, urlsIn(sample)));
  const { deps, cache, logs } = testDeps(fake);
  const res = await call(createHandler(deps), post(readSampleRequest()));
  assertEquals(res.status, 200);
  assertEquals(res.body.products.length, 2);
  assertEquals(res.body.meta.dropped, { count: 1, reasons: ["unsourced_claim"] });
  assert(!JSON.stringify(res.body.meta).includes("Satin Lip Liner"));
  assert(!JSON.stringify([...cache.entries.values()]).includes("Satin Lip Liner"));
  assert(logs.some((l) => l.event === "products_dropped" && JSON.stringify(l).includes("Satin Lip Liner")));
});

Deno.test("an empty answer is returned but not cached", async () => {
  const fake = new FakeModel(scriptFor({ products: [], notes: "Nothing confirmed." }, urlsIn(sample)));
  const { deps, cache } = testDeps(fake);
  const res = await call(createHandler(deps), post(readSampleRequest()));
  assertEquals([res.status, res.body.products.length], [200, 0]);
  assertEquals(cache.entries.size, 0);
});

Deno.test("free-text nuances bypass the shared cache", async () => {
  const req = { ...readSampleRequest(), nuances: [{ kind: "other", detail: "freckles", source: "user" }] };
  const out = structuredClone(goodOutput);
  for (const p of out.products) {
    p.nuanceNotes = [{ ref: "n1", handling: "noEvidence", note: "No evidence found.", sourceUrls: [] }];
  }
  const { deps, cache } = testDeps(new FakeModel(scriptFor(out, urlsIn(sample))));
  const res = await call(createHandler(deps), post(req));
  assertEquals(res.status, 200, JSON.stringify(res.body));
  assertEquals(res.body.meta.nuances[0].detail, "freckles");
  assertEquals(cache.reads, 0);
  assertEquals(cache.entries.size, 0);
});

Deno.test("meta.model names the model that actually answered when the refusal fallback stepped in", async () => {
  const [research, structure] = goodScript();
  structure.model = "claude-opus-5";
  structure.content.unshift(fallback());
  const { deps } = testDeps(new FakeModel([research, structure]));
  const res = await call(createHandler(deps), post(readSampleRequest()));
  assertEquals(res.status, 200, JSON.stringify(res.body));
  assertEquals(res.body.meta.model, "claude-opus-5-5, claude-opus-5");
});

Deno.test("no API key: cache hits still work, misses say the server isn't configured", async () => {
  const { deps, cache } = testDeps(null);
  const h = createHandler(deps);
  const miss = await call(h, post(readSampleRequest()));
  assertEquals([miss.status, miss.body.error], [500, "server_not_configured"]);

  const withKey = testDeps(new FakeModel(goodScript()));
  await call(createHandler({ ...withKey.deps, cache }), post(readSampleRequest()));
  assertEquals((await call(h, post(readSampleRequest()))).body.meta.cached, true);
});

Deno.test("SDK errors map to stable codes, most specific first", async () => {
  const cases: [Scripted, number, string][] = [
    [new Anthropic.RateLimitError(429, {}, "rate limited", new Headers()), 503, "upstream_busy"],
    [new Anthropic.AuthenticationError(401, {}, "bad key", new Headers()), 500, "server_misconfigured"],
    [new Anthropic.PermissionDeniedError(403, {}, "no", new Headers()), 500, "server_misconfigured"],
    [new Anthropic.BadRequestError(400, {}, "bad param", new Headers()), 500, "upstream_rejected_request"],
    [new Anthropic.InternalServerError(529, {}, "overloaded", new Headers()), 503, "upstream_busy"],
    [new Anthropic.APIConnectionTimeoutError(), 504, "upstream_timeout"],
    [new Anthropic.APIUserAbortError(), 504, "upstream_timeout"],
    [new Anthropic.APIConnectionError({ message: "reset" }), 502, "upstream_unreachable"],
    [new Anthropic.NotFoundError(404, {}, "no model", new Headers()), 502, "upstream_error"],
    [new TypeError("boom"), 500, "internal_error"],
  ];
  for (const [err, status, code] of cases) {
    const { deps, logs } = testDeps(new FakeModel([err]));
    const res = await call(createHandler(deps), post(readSampleRequest()));
    assertEquals([res.status, res.body.error], [status, code], `${err.constructor.name}`);
    assert(!JSON.stringify(res.body).includes("bad key"), "upstream messages aren't echoed to the client");
    assert(logs.length > 0);
  }
});

Deno.test("model refusal, search failure and a search-less answer have their own codes", async () => {
  const cases: [Scripted[], number, string][] = [
    [[message("refusal", [])], 502, "model_refused"],
    [[message("end_turn", [searchCall("s1"), searchError("s1", "unavailable"), text("n")])], 503, "search_unavailable"],
    [[message("end_turn", [text("from memory")])], 502, "model_incomplete"],
  ];
  for (const [script, status, code] of cases) {
    const { deps } = testDeps(new FakeModel(script));
    const res = await call(createHandler(deps), post(readSampleRequest()));
    assertEquals([res.status, res.body.error], [status, code]);
  }
});
