import Anthropic from "@anthropic-ai/sdk";
import { mergeCell } from "./catalogue.ts";
import { allCells, type Cell, cellsDue, type CellState } from "./cells.ts";
import { DAILY, MODEL, PROMPT_VERSION, RESEARCH, RUN, STRUCTURE } from "./config.ts";
import { CellError, emptyUsage, type ModelClient, runResearch, runStructure, type Usage } from "./model.ts";
import { productKey, uniqueCodes } from "./schema.ts";
import type { ProductRow, ShadeRow } from "./types.ts";

export type CellStatus = "ok" | "failed";

/** Storage the run needs. The Supabase implementation is supabase_store.ts; tests use an in-memory one. */
export interface CatalogueDb {
  cellStates(): Promise<Map<string, CellState>>;
  /** Searches and tokens recorded by runs started at or after `since`. */
  usageSince(since: Date): Promise<{ searches: number; tokens: number }>;
  startRun(at: Date): Promise<number>;
  finishRun(id: number, summary: RunSummary): Promise<void>;
  /** Rows this cell listed before, and rows of the given products. */
  loadForCell(cellId: string, productIds: string[]): Promise<{ products: ProductRow[]; shades: ShadeRow[] }>;
  save(products: ProductRow[], shades: ShadeRow[]): Promise<void>;
  markCell(cellId: string, at: Date, status: CellStatus, error: string | null): Promise<void>;
}

export interface CellResult {
  id: string;
  status: CellStatus;
  /** A short reason code when it failed (e.g. "refused", "timed_out", "api_error"). */
  error: string | null;
  productsFound: number;
  productsDropped: number;
  /** Fixed codes only; the detail is logged. */
  dropReasons: string[];
}

export interface RunSummary {
  status: "ok" | "partial" | "failed";
  model: string;
  promptVersion: string;
  cells: CellResult[];
  productsAdded: number;
  productsUpdated: number;
  productsMarkedStale: number;
  productsDropped: number;
  shadesAdded: number;
  shadesUpdated: number;
  shadesMarkedStale: number;
  inputTokens: number;
  outputTokens: number;
  searches: number;
  tokenCostUsd: number;
  /** Why the run stopped taking cells. "error": the model service or database failed; the last cell says how. */
  stoppedBecause:
    | "done"
    | "max_cells"
    | "time"
    | "run_searches"
    | "run_tokens"
    | "daily_searches"
    | "daily_tokens"
    | "error";
}

export interface RefreshDeps {
  db: CatalogueDb;
  model: ModelClient;
  now(): Date;
  /** Milliseconds, for the run's time budget. */
  clock(): number;
  log(event: Record<string, unknown>): void;
  cells?: Cell[];
}

function startOfUtcDay(d: Date): Date {
  return new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()));
}

function emptySummary(): RunSummary {
  return {
    status: "ok",
    model: MODEL,
    promptVersion: PROMPT_VERSION,
    cells: [],
    productsAdded: 0,
    productsUpdated: 0,
    productsMarkedStale: 0,
    productsDropped: 0,
    shadesAdded: 0,
    shadesUpdated: 0,
    shadesMarkedStale: 0,
    inputTokens: 0,
    outputTokens: 0,
    searches: 0,
    tokenCostUsd: 0,
    stoppedBecause: "done",
  };
}

/** Which limit, if any, stops the next cell from starting. */
export function nextCellBlocked(
  summary: RunSummary,
  day: { searches: number; tokens: number },
  elapsedMs: number,
): RunSummary["stoppedBecause"] | null {
  const runTokens = summary.inputTokens + summary.outputTokens;
  if (summary.cells.length >= RUN.maxCells) return "max_cells";
  if (RUN.timeBudgetMs - elapsedMs < RESEARCH.timeoutMs + STRUCTURE.timeoutMs) return "time";
  if (summary.searches + RESEARCH.maxSearches > RUN.maxSearches) return "run_searches";
  if (runTokens + RUN.tokensPerCellReserve > RUN.maxTokens) return "run_tokens";
  if (day.searches + summary.searches + RESEARCH.maxSearches > DAILY.maxSearches) return "daily_searches";
  if (day.tokens + runTokens + RUN.tokensPerCellReserve > DAILY.maxTokens) return "daily_tokens";
  return null;
}

/** Refreshes the cells due next, within the time budget and the per-run and per-day caps. */
export async function runRefresh(deps: RefreshDeps): Promise<RunSummary> {
  const started = deps.clock();
  const now = deps.now();
  const summary = emptySummary();
  const runId = await deps.db.startRun(now);
  try {
    const day = await deps.db.usageSince(startOfUtcDay(now));
    const due = cellsDue(deps.cells ?? allCells(), await deps.db.cellStates());
    for (const cell of due) {
      const blocked = nextCellBlocked(summary, day, deps.clock() - started);
      if (blocked) {
        summary.stoppedBecause = blocked;
        break;
      }
      const usage = emptyUsage();
      const result = await refreshCell(deps, cell, usage);
      summary.cells.push(result.cell);
      summary.inputTokens += usage.inputTokens;
      summary.outputTokens += usage.outputTokens;
      summary.searches += usage.searches;
      summary.tokenCostUsd += usage.tokenCostUsd;
      if (result.stats) {
        summary.productsAdded += result.stats.productsAdded;
        summary.productsUpdated += result.stats.productsUpdated;
        summary.productsMarkedStale += result.stats.productsMarkedStale;
        summary.shadesAdded += result.stats.shadesAdded;
        summary.shadesUpdated += result.stats.shadesUpdated;
        summary.shadesMarkedStale += result.stats.shadesMarkedStale;
      }
      summary.productsDropped += result.cell.productsDropped;
      if (result.stopRun) {
        summary.stoppedBecause = "error";
        break;
      }
    }
    const failed = summary.cells.filter((c) => c.status === "failed").length;
    summary.status = failed === 0 ? "ok" : failed === summary.cells.length ? "failed" : "partial";
  } catch (e) {
    summary.status = "failed";
    deps.log({ event: "run_failed", message: e instanceof Error ? e.message : String(e) });
  }
  await deps.db.finishRun(runId, summary);
  deps.log({ event: "run_finished", ...summary, cells: summary.cells.map((c) => `${c.id}:${c.error ?? c.status}`) });
  return summary;
}

async function refreshCell(
  deps: RefreshDeps,
  cell: Cell,
  usage: Usage,
): Promise<{ cell: CellResult; stats?: ReturnType<typeof mergeCell>["stats"]; stopRun: boolean }> {
  const result: CellResult = {
    id: cell.id,
    status: "ok",
    error: null,
    productsFound: 0,
    productsDropped: 0,
    dropReasons: [],
  };
  const now = deps.now();
  try {
    const research = await runResearch(deps.model, cell, { now, usage });
    const { validation } = await runStructure(deps.model, cell, research, { usage });
    if (!validation.ok) throw new CellError("invalid_output", "output failed validation", validation.problems);
    result.productsFound = validation.products.length;
    result.productsDropped = validation.dropped.length;
    result.dropReasons = uniqueCodes(validation.dropped.flatMap((d) => d.problems));
    if (validation.dropped.length) {
      deps.log({
        event: "products_dropped",
        cell: cell.id,
        products: validation.dropped.slice(0, 10).map((d) => ({
          product: `${d.brand} ${d.productName}`.slice(0, 120),
          problems: d.problems.slice(0, 10).map((p) => `${p.code}: ${p.detail.slice(0, 200)}`),
        })),
      });
    }
    if (validation.adjustments.length) {
      deps.log({ event: "output_adjusted", cell: cell.id, adjustments: validation.adjustments });
    }
    const ids = validation.products.map((p) => productKey(p.brand, p.productName));
    const existing = await deps.db.loadForCell(cell.id, ids);
    const merged = mergeCell(cell, validation.products, existing.products, existing.shades, now);
    await deps.db.save(merged.products, merged.shades);
    await deps.db.markCell(cell.id, now, "ok", null);
    return { cell: result, stats: merged.stats, stopRun: false };
  } catch (e) {
    const { code, stopRun } = classify(e);
    result.status = "failed";
    result.error = code;
    deps.log({
      event: "cell_failed",
      cell: cell.id,
      code,
      message: e instanceof Error ? e.message.slice(0, 300) : String(e),
      problems: e instanceof CellError
        ? e.problems.slice(0, 20).map((p) => `${p.code}: ${p.detail.slice(0, 200)}`)
        : undefined,
    });
    try {
      await deps.db.markCell(cell.id, now, "failed", code);
    } catch (markError) {
      deps.log({ event: "mark_cell_failed", cell: cell.id, message: String(markError) });
    }
    return { cell: result, stopRun };
  }
}

/**
 * A short code for a failed cell, and whether to stop the run: a problem with this cell (a refusal, our own
 * time budget, unusable output) moves on to the next one; the model service or the database being down
 * would fail every remaining cell the same way, so the run stops.
 */
export function classify(e: unknown): { code: string; stopRun: boolean } {
  if (e instanceof CellError) return { code: e.kind, stopRun: false };
  if (e instanceof Anthropic.APIUserAbortError) return { code: "timed_out", stopRun: false };
  if (e instanceof Anthropic.BadRequestError) return { code: "bad_request", stopRun: true };
  if (e instanceof Anthropic.RateLimitError) return { code: "rate_limited", stopRun: true };
  if (e instanceof Anthropic.AuthenticationError || e instanceof Anthropic.PermissionDeniedError) {
    return { code: "auth_error", stopRun: true };
  }
  if (e instanceof Anthropic.APIConnectionTimeoutError) return { code: "timed_out", stopRun: true };
  if (e instanceof Anthropic.APIError) return { code: "api_error", stopRun: true };
  return { code: "internal_error", stopRun: true };
}
