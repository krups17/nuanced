import { assert, assertEquals } from "@std/assert";
import Anthropic from "@anthropic-ai/sdk";
import { allCells, type Cell } from "../cells.ts";
import { DAILY, RESEARCH, RUN, STRUCTURE } from "../config.ts";
import { CellError } from "../model.ts";
import { classify, nextCellBlocked, type RefreshDeps, runRefresh, type RunSummary } from "../refresh.ts";
import {
  cellById,
  FakeModel,
  MemoryDb,
  message,
  readCellOutput,
  type Scripted,
  scriptFor,
  searchCall,
  searchResults,
  text,
  twoToneCell,
  urlsIn,
} from "./fakes.ts";

const NOW = new Date("2026-12-01T10:00:00Z");
const URLS = ["https://shop.example/a", "https://reviews.example/b"];
const EMPTY = { products: [], notes: "Nothing confirmed for this cell." };
const emptyCell = (): Scripted[] => scriptFor(EMPTY, URLS);
const fixtureCell = (): Scripted[] => scriptFor(readCellOutput(), urlsIn(readCellOutput()));

function deps(db: MemoryDb, script: Scripted[], over: Partial<RefreshDeps> = {}) {
  const logs: Record<string, unknown>[] = [];
  const model = new FakeModel(script);
  const d: RefreshDeps = {
    db,
    model,
    now: () => NOW,
    clock: () => 0,
    log: (e) => logs.push(e),
    ...over,
  };
  return { d, model, logs };
}

/** The cell each research request was for, read back from its prompt. */
function researchedCells(model: FakeModel, cells: Cell[]): string[] {
  return model.calls
    .filter((c) => c.body.tools)
    .map((c) => {
      const prompt = c.body.messages[0].content as string;
      return cells.find((cell) =>
        prompt.includes(`Focus: ${cell.focus}`) && prompt.includes(cell.market === "CA" ? "Canada" : "United States")
      )!.id;
    });
}

Deno.test("a run refreshes a cell end to end: rows saved, cell marked, run recorded", async () => {
  const db = new MemoryDb();
  const { d, logs } = deps(db, fixtureCell(), { cells: [twoToneCell()] });
  const s = await runRefresh(d);

  assertEquals(s.status, "ok");
  assertEquals(s.stoppedBecause, "done");
  assertEquals(s.cells, [{
    id: "lips-twotone:CA",
    status: "ok",
    error: null,
    productsFound: 3,
    productsDropped: 0,
    dropReasons: [],
  }]);
  assertEquals([s.productsAdded, s.shadesAdded, s.productsUpdated], [3, 4, 0]);
  assertEquals([s.inputTokens, s.outputTokens, s.searches], [2000, 400, 1]);
  assert(s.tokenCostUsd > 0);
  assertEquals([s.model, s.promptVersion.startsWith("catalogue-")], ["claude-haiku-5-5", true]);

  assertEquals(db.products.size, 3);
  assertEquals(db.shades.size, 4);
  assertEquals(db.cells.get("lips-twotone:CA"), {
    lastAttemptedAt: NOW.toISOString(),
    lastRefreshedAt: NOW.toISOString(),
    status: "ok",
    error: null,
  });
  assertEquals(db.runs.length, 1);
  assertEquals(db.runs[0].summary, s);
  assert(logs.some((l) => l.event === "output_adjusted"), "the off-list buy link was moved to sources");
  assertEquals(logs.at(-1)?.event, "run_finished");
});

Deno.test("cells are taken oldest first, up to the per-run cell cap", async () => {
  const cells = allCells().slice(0, 5);
  const db = new MemoryDb();
  const tried = ["2026-11-28T00:00:00Z", "2026-11-25T00:00:00Z", "2026-11-30T00:00:00Z", null, "2026-11-26T00:00:00Z"];
  cells.forEach((c, i) =>
    db.cells.set(c.id, { lastAttemptedAt: tried[i], lastRefreshedAt: null, status: null, error: null })
  );
  const { d, model } = deps(db, [...emptyCell(), ...emptyCell(), ...emptyCell(), ...emptyCell()], { cells });
  const s = await runRefresh(d);
  assertEquals(RUN.maxCells, 3);
  assertEquals(s.stoppedBecause, "max_cells");
  const expected = [cells[3].id, cells[1].id, cells[4].id];
  assertEquals(s.cells.map((c) => c.id), expected);
  assertEquals(researchedCells(model, cells), expected);
  for (const id of expected) assertEquals(db.cells.get(id)?.lastAttemptedAt, NOW.toISOString());
  assertEquals(db.cells.get(cells[0].id)?.lastAttemptedAt, tried[0], "untouched");
});

Deno.test("a full pass reaches every cell: the cells tried this run go to the back of the queue", async () => {
  const cells = allCells().slice(0, 7);
  const db = new MemoryDb();
  const seen: string[] = [];
  for (let run = 0; run < 3; run++) {
    const at = new Date(NOW.getTime() + run * 3_600_000);
    const { d } = deps(db, Array.from({ length: 3 }, emptyCell).flat(), { cells, now: () => at });
    seen.push(...(await runRefresh(d)).cells.map((c) => c.id));
  }
  assertEquals(new Set(seen.slice(0, 7)).size, 7, "the first seven attempts cover all seven cells");
  assertEquals(seen.slice(7), [seen[0], seen[1]], "then the oldest again");
});

Deno.test("a cell only starts if its worst-case time still fits the run's budget", async () => {
  const ticks = [0, 0, RUN.timeBudgetMs - (RESEARCH.timeoutMs + STRUCTURE.timeoutMs) + 1];
  const { d } = deps(new MemoryDb(), [...emptyCell(), ...emptyCell()], {
    cells: allCells().slice(0, 3),
    clock: () => ticks.shift() ?? 999_999,
  });
  const s = await runRefresh(d);
  assertEquals(s.cells.length, 1);
  assertEquals(s.stoppedBecause, "time");
});

Deno.test("the run's token cap stops the next cell", async () => {
  const big = message("end_turn", [searchCall("s"), searchResults("s", URLS), text("notes")], {
    usage: {
      ...message("end_turn", []).usage,
      input_tokens: RUN.maxTokens - RUN.tokensPerCellReserve,
      output_tokens: 1,
    },
  });
  const { d } = deps(new MemoryDb(), [big, message("end_turn", [text(JSON.stringify(EMPTY))]), ...emptyCell()], {
    cells: allCells().slice(0, 2),
  });
  const s = await runRefresh(d);
  assertEquals(s.cells.length, 1);
  assertEquals(s.stoppedBecause, "run_tokens");
});

Deno.test("each cap blocks the next cell on its own", () => {
  const summary = (over: Partial<RunSummary> = {}) =>
    ({ cells: [], searches: 0, inputTokens: 0, outputTokens: 0, ...over }) as unknown as RunSummary;
  const none = { searches: 0, tokens: 0 };
  assertEquals(nextCellBlocked(summary(), none, 0), null);
  assertEquals(
    nextCellBlocked(summary({ searches: RUN.maxSearches - RESEARCH.maxSearches + 1 }), none, 0),
    "run_searches",
  );
  assertEquals(nextCellBlocked(summary({ searches: RUN.maxSearches - RESEARCH.maxSearches }), none, 0), null);
  assertEquals(
    nextCellBlocked(summary({ outputTokens: RUN.maxTokens - RUN.tokensPerCellReserve + 1 }), none, 0),
    "run_tokens",
  );
  assertEquals(
    nextCellBlocked(summary(), { searches: DAILY.maxSearches - RESEARCH.maxSearches + 1, tokens: 0 }, 0),
    "daily_searches",
  );
  assertEquals(
    nextCellBlocked(summary(), { searches: 0, tokens: DAILY.maxTokens - RUN.tokensPerCellReserve + 1 }, 0),
    "daily_tokens",
  );
  assertEquals(
    nextCellBlocked(summary({ searches: 2 }), { searches: DAILY.maxSearches - RESEARCH.maxSearches - 1, tokens: 0 }, 0),
    "daily_searches",
    "this run's searches count toward the day",
  );
  assertEquals(nextCellBlocked(summary(), none, RUN.timeBudgetMs), "time");
  // The per-run caps fit the per-run cell count, and the day fits at least one full run.
  assert(RUN.maxCells * RESEARCH.maxSearches <= RUN.maxSearches);
  assert(RUN.maxSearches <= DAILY.maxSearches && RUN.maxTokens <= DAILY.maxTokens);
});

Deno.test("the daily caps count today's earlier runs, not yesterday's", async () => {
  const db = new MemoryDb();
  const earlier = (startedAt: string, searches: number, tokens: number) =>
    db.runs.push({
      id: db.runs.length + 1,
      startedAt,
      summary: { searches, inputTokens: tokens, outputTokens: 0 } as RunSummary,
    });
  earlier("2026-11-30T23:59:00Z", 99, 2_999_999);
  let s = await runRefresh(deps(db, emptyCell(), { cells: allCells().slice(0, 1) }).d);
  assertEquals(s.cells.length, 1, "yesterday's usage doesn't count");

  earlier("2026-12-01T00:00:00Z", DAILY.maxSearches - RESEARCH.maxSearches, 0);
  s = await runRefresh(deps(db, emptyCell(), { cells: allCells().slice(0, 1) }).d);
  assertEquals([s.cells.length, s.stoppedBecause], [0, "daily_searches"]);
  assertEquals(s.status, "ok");
  assertEquals(db.runs.at(-1)?.summary?.stoppedBecause, "daily_searches", "a run that did nothing is still recorded");
});

Deno.test("a refused, timed-out or unusable cell is recorded and the run moves on", async () => {
  // Never tried, so they run in id order.
  const cells = allCells().slice(0, 4).sort((a, b) => (a.id < b.id ? -1 : 1));
  const script: Scripted[] = [
    message("refusal", []),
    new Anthropic.APIUserAbortError(),
    message("end_turn", [searchCall("s"), searchResults("s", URLS), text("notes")]),
    message("end_turn", [text('{"products": "nope"}')]),
    ...emptyCell(),
  ];
  const db = new MemoryDb();
  const { d, logs } = deps(db, script, { cells, now: () => NOW });
  const s = await runRefresh(d);
  assertEquals(s.cells.map((c) => [c.id, c.status, c.error]), [
    [cells[0].id, "failed", "refused"],
    [cells[1].id, "failed", "timed_out"],
    [cells[2].id, "failed", "invalid_output"],
  ]);
  assertEquals(s.status, "failed");
  assertEquals(s.stoppedBecause, "max_cells");
  for (const c of s.cells) {
    const row = db.cells.get(c.id)!;
    assertEquals([row.lastAttemptedAt, row.lastRefreshedAt, row.status], [NOW.toISOString(), null, "failed"]);
  }
  assert(logs.some((l) => l.event === "cell_failed" && Array.isArray(l.problems) && l.problems.length > 0));
  // The third cell's search and both of its calls are counted even though it failed.
  assertEquals(s.searches, 1);
  assertEquals(s.inputTokens, 3000);
});

Deno.test("one failed cell among good ones makes the run partial", async () => {
  const cells = allCells().slice(0, 2);
  const { d } = deps(new MemoryDb(), [message("refusal", []), ...emptyCell()], { cells });
  const s = await runRefresh(d);
  assertEquals(s.cells.map((c) => c.status), ["failed", "ok"]);
  assertEquals(s.status, "partial");
});

Deno.test("an outage stops the run: rate limits, auth errors and the database failing", async () => {
  const cells = allCells().slice(0, 3);
  const rateLimited = Anthropic.APIError.generate(
    429,
    { type: "error", error: { type: "rate_limit_error", message: "slow down" } },
    "slow down",
    new Headers(),
  );
  for (
    const [first, code] of [
      [rateLimited, "rate_limited"],
      [Anthropic.APIError.generate(401, undefined, "bad key", new Headers()), "auth_error"],
      [Anthropic.APIError.generate(529, undefined, "overloaded", new Headers()), "api_error"],
      [new Error("socket hang up"), "internal_error"],
    ] as const
  ) {
    const db = new MemoryDb();
    const { d } = deps(db, [first, ...emptyCell(), ...emptyCell()], { cells });
    const s = await runRefresh(d);
    assertEquals(s.cells.map((c) => c.error), [code]);
    assertEquals(s.stoppedBecause, "error");
    assertEquals(db.cells.get(cells[0].id)?.status, "failed");
    assertEquals(db.cells.has(cells[1].id), false, "the next cell wasn't attempted");
  }

  const db = new MemoryDb();
  db.failSave = true;
  const s = await runRefresh(
    deps(db, [...fixtureCell(), ...fixtureCell()], { cells: [twoToneCell(), cellById("lips-twotone:US")] }).d,
  );
  assertEquals([s.cells.length, s.cells[0].error, s.stoppedBecause], [1, "internal_error", "error"]);
  assertEquals(db.products.size, 0);
});

Deno.test("classify: cell problems continue, service problems stop", () => {
  assertEquals(classify(new CellError("refused", "x")), { code: "refused", stopRun: false });
  assertEquals(classify(new Anthropic.APIUserAbortError()), { code: "timed_out", stopRun: false });
  assertEquals(classify(new Anthropic.APIConnectionTimeoutError()), { code: "timed_out", stopRun: true });
  assertEquals(classify(Anthropic.APIError.generate(400, undefined, "bad", new Headers())), {
    code: "bad_request",
    stopRun: true,
  });
  assertEquals(classify(Anthropic.APIError.generate(403, undefined, "no", new Headers())), {
    code: "auth_error",
    stopRun: true,
  });
  assertEquals(classify("weird"), { code: "internal_error", stopRun: true });
});

Deno.test("a database failure before any cell still records the run as failed", async () => {
  const db = new MemoryDb();
  db.cellStates = () => Promise.reject(new Error("db down"));
  const { d, logs } = deps(db, []);
  const s = await runRefresh(d);
  assertEquals(s.status, "failed");
  assertEquals(db.runs[0].summary?.status, "failed");
  assert(logs.some((l) => l.event === "run_failed"));
});

Deno.test("a failure to mark a failed cell is logged, not thrown", async () => {
  const db = new MemoryDb();
  db.markCell = () => Promise.reject(new Error("db down"));
  const { d, logs } = deps(db, [message("refusal", []), ...emptyCell()], { cells: allCells().slice(0, 1) });
  const s = await runRefresh(d);
  assertEquals(s.cells[0].error, "refused");
  assert(logs.some((l) => l.event === "mark_cell_failed"));
});

Deno.test("across runs: a product the cell stops listing becomes stale and stays in the catalogue", async () => {
  const db = new MemoryDb();
  await runRefresh(deps(db, fixtureCell(), { cells: [twoToneCell()] }).d);
  const fewer = readCellOutput();
  fewer.products = fewer.products.slice(0, 1);
  const later = new Date("2026-12-08T10:00:00Z");
  const s = await runRefresh(deps(db, scriptFor(fewer, urlsIn(fewer)), { cells: [twoToneCell()], now: () => later }).d);
  assertEquals([s.productsUpdated, s.productsMarkedStale, s.shadesMarkedStale], [1, 2, 2]);
  assertEquals(db.products.size, 3);
  assertEquals([...db.products.values()].filter((p) => p.stale).map((p) => p.id).sort(), [
    "example-cosmetics/satin-lip-liner",
    "placeholder-labs/water-lip-tint",
  ]);
  const lipstick = db.products.get("sample-beauty/velvet-cream-lipstick")!;
  assertEquals([lipstick.first_seen_at, lipstick.last_verified_at], [NOW.toISOString(), later.toISOString()]);
});

Deno.test("dropped products are counted and their reasons logged as codes", async () => {
  const out = readCellOutput();
  out.products[1].sources = [];
  const { d, logs } = deps(new MemoryDb(), scriptFor(out, urlsIn(readCellOutput())), { cells: [twoToneCell()] });
  const s = await runRefresh(d);
  assertEquals([s.productsDropped, s.productsAdded], [1, 2]);
  assertEquals(s.cells[0].dropReasons, ["unsourced_claim"]);
  assert(logs.some((l) => l.event === "products_dropped"));
});
