import { assert, assertEquals, assertRejects } from "@std/assert";
import Anthropic from "@anthropic-ai/sdk";
import { planRequest } from "../bucket.ts";
import { createHandler, modelErrorResponse } from "../handler.ts";
import { runResearch, runStructure } from "../model.ts";
import { startFakeAnthropic } from "./fake_anthropic_server.ts";
import {
  message,
  post,
  readSampleRequest,
  readSampleResponse,
  scriptFor,
  searchCall,
  searchResults,
  testDeps,
  text,
  thinking,
  urlsIn,
} from "./fakes.ts";

// The real SDK client, talking to a local fake API over HTTP and SSE. A dummy key, never a real one.
const DUMMY_KEY = "test-key-not-real";
const client = (baseURL: string) => new Anthropic({ apiKey: DUMMY_KEY, baseURL, maxRetries: 0 });

Deno.test("real SDK: the research request on the wire, and a pause_turn resumed through the stream accumulator", async () => {
  const urls = urlsIn(readSampleResponse());
  const api = startFakeAnthropic([
    message("pause_turn", [thinking(), searchCall("srvtoolu_1"), searchResults("srvtoolu_1", urls.slice(0, 2))]),
    message("end_turn", [searchCall("srvtoolu_2"), searchResults("srvtoolu_2", urls.slice(2)), text("PRODUCT: …")]),
  ]);
  try {
    const research = await runResearch(client(api.url), planRequest(readSampleRequest()));
    assertEquals(research.notes, "PRODUCT: …");
    assertEquals(research.usage.searches, 2);

    const [first, second] = api.requests;
    assertEquals(first.path, "/v1/messages");
    assert(first.headers.get("anthropic-beta")?.includes("server-side-fallback-2026-07-01"));
    assertEquals(first.headers.get("authorization"), `Bearer ${DUMMY_KEY}`);
    assertEquals(first.headers.get("anthropic-version"), "2026-10-21");
    assertEquals(first.body.stream, true);
    assertEquals(first.body.model, "claude-opus-5-5");
    assertEquals(first.body.fallbacks, "default");
    assertEquals(first.body.thinking, { type: "adaptive", block_binding: { prefix_mismatch_behavior: "drop_block" } });
    assert(first.headers.get("anthropic-beta")?.includes("thinking-binding-controls-2026-08-01"));
    assertEquals(first.body.output_config, { effort: "medium" });
    assert(!("betas" in first.body), "betas travel as a header, not in the body");
    assert(!JSON.stringify(first.body).includes(DUMMY_KEY));

    // The resumed request carries the SDK-accumulated assistant turn: tool input parsed back into an object.
    const resumed = second.body.messages as { role: string; content: { type: string; input?: unknown }[] }[];
    assertEquals(resumed.map((m) => m.role), ["user", "assistant"]);
    assertEquals(resumed[1].content.map((b) => b.type), ["thinking", "server_tool_use", "web_search_tool_result"]);
    assertEquals(resumed[1].content[1].input, { query: "q" });
    // And only what's left of the search budget.
    const maxUses = (r: typeof first) => (r.body.tools as { max_uses: number }[])[0].max_uses;
    assertEquals([maxUses(first), maxUses(second)], [8, 7]);
  } finally {
    await api.close();
  }
});

Deno.test("real SDK: the time budget aborts an answer that is still streaming", async () => {
  const urls = urlsIn(readSampleResponse());
  // Headers at once, then one event every 300 ms: about 3 s for the whole answer.
  const api = startFakeAnthropic(
    [message("end_turn", [searchCall("s1"), searchResults("s1", urls), text("slow notes")])],
    0,
    300,
  );
  try {
    const started = Date.now();
    const e = await assertRejects(() =>
      runResearch(client(api.url), planRequest(readSampleRequest()), { timeoutMs: 500 })
    );
    const elapsed = Date.now() - started;
    assert(e instanceof Anthropic.APIUserAbortError, `got ${(e as Error).constructor.name}`);
    assert(elapsed < 1500, `stopped after ${elapsed} ms, not when the answer finished`);
    const res = modelErrorResponse(e, () => {});
    assertEquals([res.status, (await res.json()).error], [504, "upstream_timeout"]);
  } finally {
    await api.close();
  }
});

Deno.test("real SDK: structured output request carries the JSON schema", async () => {
  const sample = readSampleResponse();
  const api = startFakeAnthropic([
    message("end_turn", [text(JSON.stringify({ products: sample.products, notes: null }))]),
  ]);
  try {
    const sources = urlsIn(sample).map((url) => ({ url, title: null }));
    const { validation } = await runStructure(client(api.url), planRequest(readSampleRequest()), {
      notes: "n",
      sources,
      usage: { inputTokens: 0, outputTokens: 0, searches: 0, models: new Set() },
    });
    assert(validation.ok, JSON.stringify(validation));
    const format = (api.requests[0].body.output_config as { format: { type: string; schema: unknown } }).format;
    assertEquals(format.type, "json_schema");
    assert(JSON.stringify(format.schema).includes('"nuanceNotes"'));
  } finally {
    await api.close();
  }
});

Deno.test("real SDK: an HTTP 429 from the API becomes RateLimitError and a 503 from the function", async () => {
  const api = startFakeAnthropic([{ status: 429, error: { type: "rate_limit_error", message: "slow down" } }]);
  try {
    const { deps } = testDeps(client(api.url));
    const res = await createHandler(deps)(post(readSampleRequest()));
    assertEquals(res.status, 503);
    assertEquals((await res.json()).error, "upstream_busy");
  } finally {
    await api.close();
  }
});

Deno.test("real SDK: full request through the handler", async () => {
  const sample = readSampleResponse();
  const api = startFakeAnthropic(scriptFor({ products: sample.products, notes: sample.notes }, urlsIn(sample)));
  try {
    const { deps } = testDeps(client(api.url));
    const res = await createHandler(deps)(post(readSampleRequest()));
    const body = await res.json();
    assertEquals(res.status, 200, JSON.stringify(body));
    assertEquals(body.products.length, 3);
    assertEquals(api.requests.length, 2);
  } finally {
    await api.close();
  }
});
