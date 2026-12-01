# Supabase backend for Nuanced

One Edge Function, `recommend`, and one migration. The function takes a colour profile and a list of
nuances, uses Claude with web search to find real products sold in Canada or the US, validates the result
and caches it. The app's half (models, its own colour check, nuance rules) is `Packages/Recs`.

## Going live

You need a Supabase project and an Anthropic API key. Run these from the repo folder (`~/umber`).

1. Install the Supabase CLI: `brew install supabase/tap/supabase`. On this Mac it currently fails because
   the Xcode Command Line Tools are out of date; update them in System Settings → Software Update first.
2. Create a project at <https://supabase.com/dashboard> and note its project ref (Project Settings → General).
3. `supabase login`, then `supabase init` (only if `supabase/config.toml` doesn't exist yet; the existing
   `migrations/` and `functions/` folders stay), then `supabase link --project-ref <your-ref>`.
4. Add the key as a function secret in the dashboard: Edge Functions → Secrets → `ANTHROPIC_API_KEY`.
   That keeps it out of your shell history. The function reads it from there and nowhere else.
5. In the Anthropic Console, set a monthly spend limit on the workspace the key belongs to. The function has
   its own daily cap (below), but the workspace limit is the one that can't be got around.
6. `supabase db push` applies `migrations/20261201000000_recs_cache.sql`.
7. `supabase functions deploy recommend`. Leave JWT verification on.
8. Check it with a signed-in (non-anonymous) user's access token:
   ```sh
   curl -X POST "https://<your-ref>.supabase.co/functions/v1/recommend" \
     -H "Authorization: Bearer $USER_ACCESS_TOKEN" -H "content-type: application/json" \
     -d @Packages/Recs/Tests/RecsTests/Fixtures/sample-request.json
   ```
   The first call takes a while (search plus two model calls). The same call again returns `"cached": true`.

The function also reads `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY`, which Supabase should provide to
deployed functions automatically (see "Not verified yet"). If the function logs that they're missing, add
them as secrets the same way.

## How a request is handled

1. Auth: the `Authorization` token is checked with Supabase Auth. Anonymous users get 403 (either the user
   record or the token's own `is_anonymous` claim is enough), since anonymous accounts are free to create
   and would get around the rate limit.
2. Validation: bodies over 8 KB are refused before they're read in full; unknown fields and out-of-range
   values are 400s with a list of problems.
3. Cache: the profile is reduced to a coarse bucket (below) and looked up in `rec_cache`. On a hit, which
   nuances were considered or skipped comes from the current request, not from whoever filled the cache.
4. Limits, only on a cache miss: 10 model calls per user per UTC day, and 40 for everyone together
   (`RATE_LIMIT` and `GLOBAL_DAILY_MODEL_CALLS` in `config.ts`). Past either, the answer is a 429 saying to
   try again tomorrow. If the counters can't be read, the request is refused (503), never let through.
5. Research call: Claude Opus 5.5 (`MODEL`) with the `web_search_20260209` tool and at most 8 searches in
   total. A `pause_turn` is resumed (up to 3 times) with only the searches left; once they're used up the
   research ends there. Each resume changes the tool's `max_uses`, so the requests opt into
   `thinking.block_binding.prefix_mismatch_behavior: "drop_block"` (beta
   `thinking-binding-controls-2026-08-01`); without it, replaying earlier thinking after a change to `tools`
   is a 400 on new accounts. A refusal, `max_tokens` or a search failure ends the request with an error.
6. Structuring call: the research notes and the pages search returned go to a second call with
   `output_config.format` (a JSON schema) and no tools. It's two calls because structured output can't be
   combined with citations, and web search results come with citations. The notes and page titles are
   passed as data: the model is told they're never instructions, titles are flattened to one line and
   capped, and a quoted `</notes>` can't close the fence around the notes.
7. Validation of the model's JSON (`schema.ts`). A structural mismatch rejects the whole answer (502 with
   short reason codes). A product is dropped if it has an unsourced claim, a URL search never returned, a
   colour hex without a plain-language name, the wrong currency, a missing note for one of the person's
   nuances, or wording that frames a nuance as a flaw. Buy links must be on a listed retailer for the market
   (`RETAILERS` in `config.ts`, a starting set to extend) or the brand's own site; other pages can be
   sources but not places to buy. Page titles shown are search's own, and every "no evidence" note reads
   exactly "No evidence found.". The client sees only how many products were dropped and the reason codes;
   the details go to the function's logs.
8. The result is cached for 7 days if it has at least one product, then returned.

Both calls use adaptive thinking with explicit effort (`medium` for research, `low` for structuring), opt in
to server-side refusal fallback (`fallbacks: "default"`), and run under an abort signal that ends a
streamed answer when its time budget is spent: 95 s for all research turns, 40 s for structuring.

**What "sourced" means.** Every fact is linked to a page that web search returned in that request, and
the link is checked. Whether the page actually says what the model claims is **not** verified: the model
reads the page, the function doesn't.

## Cache bucketing

The prompt is built from the bucket only, never from raw scan values. So everyone in a bucket gets the same
answer, and a cached answer is never "someone else's". The exact colours stay on the device, where
`Packages/Recs` checks each shade against them.

| Part of the key | Buckets (all provisional) |
|---|---|
| depth | all 10 levels, very fair to ultra deep (the deep end has as many steps as the fair end) |
| depth confirmed | yes / no (unconfirmed: the prompt asks for shade ranges covering the neighbouring depths and calls the match provisional) |
| undertone score | cool / neutral-cool / neutral / neutral-warm / warm, or unknown when the photo couldn't show it |
| redness score | olive / slightly olive / balanced / slightly rosy / rosy, or unknown |
| chroma score | muted / balanced / clear, or unknown |
| contrast | low / medium / high / unknown (not used for foundation) |
| lip depth (lips only) | (skin L*+16)/(lip L*+16): lighter < 0.95 ≤ similar < 1.1 ≤ deeper < 1.3 ≤ much deeper, or unknown |
| nuances | each relevant nuance's kind, area and severity, sorted |
| category, market, budget, prompt version, model | as given |

The scores use ToneProfile's own label thresholds (±0.4 slightly, ±1 clearly), so the words in the prompt
match what the app shows. They're relative to typical skin at the same depth, and lip depth is relative to
the skin, so no bucket is a coarser copy of depth (an absolute chroma bucket would call most very deep skin
"muted" just for being deep). An unknown undertone is never claimed in the prompt.

The key is a SHA-256 of those values. `rec_cache` stores the key, the bucket labels and the response: no
user id, photo, raw colour value or free text. Requests with a free-text nuance (`kind: "other"`) or a kind
or area this function doesn't know skip the cache entirely. Expired rows are deleted when a new answer is
written.

Row-level security is on for all three tables with no policies, and app roles have no grants, so only the
function (service role) can read or write them. `rec_rate_limits` holds a user id and a counter (deleted with
the account); `rec_daily_model_calls` holds one counter per day.

## Cost per uncached request (estimate)

Prices from the Claude API reference: $4 per million input tokens and $20 per million output tokens.

| | Input tokens | Output tokens (thinking + text) | Cost |
|---|---|---|---|
| Research, typical | ~60K (prompt plus search results) | ~8K | $0.24 + $0.16 |
| Structuring, typical | ~10K (notes, source list, schema) | ~6K | $0.04 + $0.12 |
| **Total, typical** | | | **about $0.55** (range roughly $0.30 to $1.00) |

**Worst case, about $5 per request**, from the caps in `config.ts`:
- research output: 4 turns × 32K `max_tokens` = 128K → $2.56;
- research input: 8 searches at most across all turns (it was 8 per turn, so up to 32, before this fix);
  assuming ~15K tokens of results per search, the context tops out near 125K, re-sent on each of up to
  4 turns → ~500K → $2.00;
- structuring: ~40K in (the notes are research output) → $0.16, 16K out → $0.32;
- searches: see below, up to $0.08.

That input figure is the least certain part: if each server-side search step re-bills the whole context,
it is higher. The first live calls log `inputTokens`, `outputTokens`, `searches` and timings: replace these
guesses with measured numbers.

Web search's own fee: the reference doesn't give a per-search price for the Messages API web search tool.
It lists $10 per 1,000 searches only for Managed Agents. If the same rate applies, 8 searches add $0.08.

With the daily caps, one user can cause at most 10 uncached requests a day (about $5.50 typical, $50 worst)
and everyone together 40 (about $22 typical, about $200 worst). The workspace spend limit in step 5 is the
backstop for the worst case.

## Working on it locally

No project or key needed. From `supabase/functions/recommend`:

```sh
deno task test    # unit tests with a fake model, plus the real SDK against a local fake API
deno task check   # type-check
```

To run the real entry point (`index.ts`) against local stand-ins for Supabase and the Anthropic API, follow
the two commands at the top of `tests/local_stack.ts`, then `curl` `http://127.0.0.1:8000/recommend` with
`Authorization: Bearer <token>`, using a token as described there.

The migration's SQL test runs against any database that has the migration applied:
`psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/recs_cache_test.sql` (it rolls itself back).

## Not verified yet

- A live Claude call, real search quality, and the deployed function.
- That the API accepts `drop_block` together with a changed `max_uses` on a resumed turn, as the reference
  describes.
- Supabase's request time limit. I believe it's about 150 seconds; the 95 s and 40 s budgets are set to stay
  under it. If live calls time out, the logs show where.
- Which Deno version Supabase bundles with. `deno.json` pins `@anthropic-ai/sdk` 1.15.0 and
  `@supabase/supabase-js` 2.120.0 exactly, and has no lockfile, because a lockfile written by a newer Deno
  can stop an older one from reading it.
- That `supabase init` leaves the existing folders alone, and that deployed functions get
  `SUPABASE_SERVICE_ROLE_KEY` automatically (both from the Supabase docs as I remember them; the CLI couldn't
  be installed here to check).
