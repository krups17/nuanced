import { assert, assertEquals, assertRejects } from "@std/assert";
import Anthropic from "@anthropic-ai/sdk";
import { createHandler } from "../handler.ts";
import { runResearch, runStructure } from "../model.ts";
import { classify, runRefresh } from "../refresh.ts";
import { startFakeAnthropic } from "./fake_anthropic_server.ts";
import {
  MemoryDb,
  message,
  readCellOutput,
  scriptFor,
  searchCall,
  searchResults,
  text,
  thinking,
  twoToneCell,
  urlsIn,
} from "./fakes.ts";

// The real SDK client, talking to a local fake API over HTTP and SSE. A dummy key, never a real one.
const DUMMY_KEY = "test-key-not-real";
const client = (baseURL: string) => new Anthropic({ apiKey: DUMMY_KEY, baseURL, maxRetries: 0 });

Deno.test("real SDK: the research request on the wire, and a pause_turn resumed through the stream accumulator", async () => {
  const urls = urlsIn(readCellOutput());
  const api = startFakeAnthropic([
    message("pause_turn", [thinking(), searchCall("srvtoolu_1"), searchResults("srvtoolu_1", urls.slice(0, 2))]),
    message("end_turn", [searchCall("srvtoolu_2"), searchResults("srvtoolu_2", urls.slice(2)), text("PRODUCT: …")]),
  ]);
  try {
    const research = await runResearch(client(api.url), twoToneCell());
    assertEquals(research.notes, "PRODUCT: …");
    assertEquals(research.usage.searches, 2);

    const [first, second] = api.requests;
    assertEquals(first.path, "/v1/messages");
    assertEquals(first.headers.get("anthropic-beta"), "thinking-binding-controls-2026-08-01");
    assertEquals(first.headers.get("authorization"), `Bearer ${DUMMY_KEY}`);
    assertEquals(first.headers.get("anthropic-version"), "2026-10-21");
    assertEquals(first.body.stream, true);
    assertEquals(first.body.model, "claude-haiku-5-5");
    assert(!("fallbacks" in first.body));
    assertEquals(first.body.thinking, { type: "adaptive", block_binding: { prefix_mismatch_behavior: "drop_block" } });
    assertEquals(first.body.output_config, { effort: "medium" });
    assert(!("betas" in first.body), "betas travel as a header, not in the body");
    assert(!JSON.stringify(first.body).includes(DUMMY_KEY));

    // The resumed request carries the SDK-accumulated assistant turn: tool input parsed back into an object.
    const resumed = second.body.messages as { role: string; content: { type: string; input?: unknown }[] }[];
    assertEquals(resumed.map((m) => m.role), ["user", "assistant"]);
    assertEquals(resumed[1].content.map((b) => b.type), ["thinking", "server_tool_use", "web_search_tool_result"]);
    assertEquals(resumed[1].content[1].input, { query: "q" });
    const tool = (r: typeof first) => (r.body.tools as { type: string; max_uses: number }[])[0];
    assertEquals([tool(first).type, tool(first).max_uses, tool(second).max_uses], ["web_search_20250305", 4, 3]);
  } finally {
    await api.close();
  }
});

Deno.test("real SDK: the time budget aborts an answer that is still streaming, and the run moves on", async () => {
  const urls = urlsIn(readCellOutput());
  // Headers at once, then one event every 300 ms: about 3 s for the whole answer.
  const api = startFakeAnthropic(
    [message("end_turn", [searchCall("s1"), searchResults("s1", urls), text("slow notes")])],
    0,
    300,
  );
  try {
    const started = Date.now();
    const e = await assertRejects(() => runResearch(client(api.url), twoToneCell(), { timeoutMs: 500 }));
    const elapsed = Date.now() - started;
    assert(e instanceof Anthropic.APIUserAbortError, `got ${(e as Error).constructor.name}`);
    assert(elapsed < 1500, `stopped after ${elapsed} ms, not when the answer finished`);
    assertEquals(classify(e), { code: "timed_out", stopRun: false });
  } finally {
    await api.close();
  }
});

Deno.test("real SDK: the structuring request carries the JSON schema and no beta header", async () => {
  const output = readCellOutput();
  const api = startFakeAnthropic([message("end_turn", [text(JSON.stringify(output))])]);
  try {
    const sources = urlsIn(output).map((url) => ({ url, title: null }));
    const { validation } = await runStructure(client(api.url), twoToneCell(), {
      notes: "n",
      sources,
      usage: { inputTokens: 0, outputTokens: 0, searches: 0, tokenCostUsd: 0 },
    });
    assert(validation.ok, JSON.stringify(validation));
    const req = api.requests[0];
    assertEquals(req.headers.get("anthropic-beta"), null);
    const format = (req.body.output_config as { format: { type: string; schema: unknown } }).format;
    assertEquals(format.type, "json_schema");
    assert(JSON.stringify(format.schema).includes('"shades"'));
  } finally {
    await api.close();
  }
});

Deno.test("real SDK: an HTTP 429 stops the run after one cell, recorded as rate_limited", async () => {
  const api = startFakeAnthropic([{ status: 429, error: { type: "rate_limit_error", message: "slow down" } }]);
  try {
    const db = new MemoryDb();
    const s = await runRefresh({
      db,
      model: client(api.url),
      now: () => new Date("2026-12-01T10:00:00Z"),
      clock: Date.now,
      log: () => {},
    });
    assertEquals([s.cells.length, s.cells[0].error, s.stoppedBecause], [1, "rate_limited", "error"]);
    assertEquals(api.requests.length, 1, "no retries inside the run");
  } finally {
    await api.close();
  }
});

Deno.test("real SDK: a scheduled call through the handler refreshes a cell into the catalogue", async () => {
  const output = readCellOutput();
  const api = startFakeAnthropic(scriptFor(output, urlsIn(output)));
  const db = new MemoryDb();
  try {
    const secret = "x".repeat(32);
    const handler = createHandler({
      secret,
      log: () => {},
      refresh: () =>
        runRefresh({
          db,
          model: client(api.url),
          now: () => new Date("2026-12-01T10:00:00Z"),
          clock: Date.now,
          log: () => {},
          cells: [twoToneCell()],
        }),
    });
    const res = await handler(
      new Request("http://localhost/", { method: "POST", headers: { "x-refresh-secret": secret } }),
    );
    const body = await res.json();
    assertEquals(res.status, 200, JSON.stringify(body));
    assertEquals([body.status, body.productsAdded, body.shadesAdded], ["ok", 3, 4]);
    assertEquals(api.requests.length, 2);
    assertEquals(db.products.size, 3);
  } finally {
    await api.close();
  }
});
