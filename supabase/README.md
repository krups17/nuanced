# Supabase backend for Nuanced

A shared, read-only makeup catalogue and the scheduled function that keeps it fresh. Nothing about any person
is sent here: the app downloads the catalogue and matches each person against it on the phone
(`Packages/Recs`).

## How it fits together

- `migrations/20261202000000_catalogue.sql`: `catalogue_products` and `catalogue_shades` (brands, formulas,
  shades with colours, prices and allow-listed buy links per market, sources, deep-skin evidence, range
  counts). Anyone with the anon or publishable key can read them; only the service role writes. Two private
  tables, `catalogue_cells` and `catalogue_runs`, record what the function did.
- `functions/refresh-catalogue`: a scheduled job, never called by the app. The catalogue is split into 150
  "cells" (category × market × depth band × undertone group, plus cells for colour correctors by depth,
  under-eye products with fine lines, lip products for two-tone lips, and lip shades for deep and deepest
  skin). Each run takes up to 3 cells, oldest first, and for each one:
  1. a research call to Claude Haiku 5.5 with web search (at most 4 searches);
  2. a structuring call that turns the notes into JSON against a schema;
  3. strict validation: every URL must have come back from search, every claim needs a source, buy links
     only on the allow-listed retailers and brand sites in `config.ts`, neutral wording;
  4. an upsert keyed by brand + product (+ shade). A row the cell no longer lists loses that cell; a row no
     cell lists is marked `stale`, never deleted.
- `schedule.sql`: pg_cron calls the function every 3 hours through pg_net, with a shared secret from Vault.

A refusal, timeout or unusable answer fails only that cell (it's retried on a later run). The model service
or the database failing stops the run. Each run writes a row to `catalogue_runs`: cells, products added,
updated, marked stale and dropped, tokens, searches and estimated cost.

### Model settings

`claude-haiku-5-5` in one constant (`MODEL` in `config.ts`). Both calls use adaptive thinking (its default)
with explicit effort (`medium` for research, `low` for structuring) and no sampling parameters. Haiku 5.5 has
no server-side refusal fallback, so there's no fallback beta: a refusal is recorded and the cell moves on.
The research call uses `web_search_20250305`: the bundled API reference lists the newer `web_search_20260209`
for other models but not Haiku 5.5. A paused research turn is resumed with only the searches left, which
changes `tools`, so the research call opts into `drop_block` for replayed thinking (beta
`thinking-binding-controls-2026-08-01`). Structured output and citations can't be combined, which is why
there are two calls.

**Message Batches: not used.** Batches cost half as much, but they're asynchronous (results can take up to
24 hours), can't stream, and a paused search turn would need a second batch round. That would turn one
synchronous job into a submit, poll and collect loop with more saved state, to save roughly $3 to $6 a month
of token cost (search fees aren't covered by the batch discount). Worth revisiting if token cost grows.

### Limits (all in `config.ts`)

| | Per run | Per UTC day (summed from `catalogue_runs`) |
|---|---|---|
| Cells | 3 | (8 scheduled runs → 24) |
| Web searches | 12 (4 per cell) | 100 |
| Tokens | 400K | 3M |
| Time | 140 s; a cell only starts if its worst case still fits | |

## Cost (estimate, not measured)

Haiku 5.5 is $0.10 / $0.50 per million input / output tokens when a request's prompt is 100K tokens or fewer,
and $0.50 / $2.50 above that. The function logs each run's tokens and estimated cost using whichever rate
applies to each request.

| Per cell | Input | Output | Tokens cost |
|---|---|---|---|
| Research (prompt + up to 4 searches' results) | ~30K to 80K | ~4K to 10K | ~$0.005 to $0.013 |
| Structuring (schema + notes + sources) | ~8K to 12K | ~4K to 8K | ~$0.003 to $0.005 |
| **One cell** | | | **about $0.01 to $0.02** |

Haiku 5.5's tokenizer counts about 30% more tokens than older models; these ranges already lean high for that.
A research request whose prompt passes 100K tokens (very long search results) costs about five times as much
for that request.

Web search fee: the reference gives no per-search price for the Messages API tool, only $10 per 1,000 searches
for Managed Agents. At that rate a cell's 4 searches add up to $0.04, which is more than its tokens.

- **Per run** (3 cells): about $0.02 to $0.06 of tokens, plus up to $0.12 of searches.
- **Per month** (each of the 150 cells about once a week, about 650 cells): about $5 to $12 of tokens, plus up
  to about $26 of searches. **Roughly $5 to $40 a month**, most of it search fees if that rate applies.
- **Ceiling from the daily caps**: 100 searches a day (about $30 a month) and 3M tokens a day. All 3M at the
  higher rate, with the usual mix of about 85% input, is about $2.40 a day (about $72 a month), so the caps
  hold the total near $100 a month. Set a monthly spend limit on the Anthropic workspace as the backstop.

Replace these guesses with the real numbers from `catalogue_runs` after the first week.

## Going live

Run these from the repo folder (`~/umber`) with `npx supabase` (CLI 3.5.0). The project is called "nuanced".

1. `npx supabase login`, then `npx supabase link --project-ref <project-ref>` (Project Settings → General).
   If `link` asks for a config file, run `npx supabase init` first (it writes `supabase/config.jsonc`).
2. Add two function secrets in the dashboard (Edge Functions → Secrets), so neither goes through your shell
   history or this chat:
   - `ANTHROPIC_API_KEY`: your Anthropic key.
   - `CATALOGUE_REFRESH_SECRET`: a long random value (at least 32 characters), e.g. from a password manager.
3. In the Anthropic Console, set a monthly spend limit on the workspace the key belongs to.
4. `npx supabase db push --remote` applies the migration. (In this CLI version, `db push` without `--remote`
   targets a local database.) `--dry-run` shows what it would apply.
5. `npx supabase functions deploy refresh-catalogue --no-verify-jwt --use-api`. JWT verification is off
   because the scheduler sends the shared secret instead; the function refuses every call without it.
   `--use-api` bundles on Supabase's side, so Docker isn't needed.
6. In the dashboard's SQL editor, store the project URL and the same refresh secret in Vault, then run
   `schedule.sql` (both steps are spelled out at its top).
7. Check a first run without waiting for the schedule: in the SQL editor, run the `select net.http_post(...)`
   from inside `schedule.sql` on its own. After a couple of minutes, `select * from catalogue_runs order by id
   desc limit 1;` shows what it did; the function's logs show any dropped products and why.

The app then needs only the project URL and the anon or publishable key (never the service role key).

## Working on it locally

No project or key needed. From `supabase/functions/refresh-catalogue`:

```sh
deno task test    # unit tests with a fake model, plus the real SDK against a local fake API
deno task check   # type-check
```

The migration's SQL test runs against any Postgres that has Supabase's roles and the migration applied:
`psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/catalogue_test.sql` (it rolls itself back).

## Not verified yet

- A live Claude call: search quality, real token counts and cost, and whether Haiku 5.5 accepts
  `web_search_20250305` and `drop_block` with a changed `max_uses` on a resumed turn, as the reference
  suggests.
- The deployed function and schedule: Supabase's request time limit (I believe about 150 s; the run budget is
  140 s), whether the function keeps running if pg_net's connection drops first, and `schedule.sql` against
  real pg_cron, pg_net and Vault. It was only syntax-checked against stand-ins written from their docs.
- That deployed functions get `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` automatically, and which Deno
  version Supabase bundles (`deno.json` pins `@anthropic-ai/sdk` 1.15.0 and `@supabase/supabase-js` 2.120.0
  exactly, with no lockfile).
- A publishable key (`sb_publishable_…`) against the real gateway. The app sends it as `apikey` and as a
  bearer token, as supabase-js 2.120 does for the REST API; locally only legacy JWT keys could be tried.
