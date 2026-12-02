import { SDK_MAX_RETRIES } from "./config.ts";
import { createHandler } from "./handler.ts";
import { createAnthropicClient } from "./model.ts";
import { runRefresh } from "./refresh.ts";
import { supabaseStore } from "./supabase_store.ts";

const supabaseUrl = Deno.env.get("SUPABASE_URL");
const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
if (!supabaseUrl || !serviceRoleKey) throw new Error("SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY must be set");

// Secrets are read from the function's environment only, and never logged.
const apiKey = Deno.env.get("ANTHROPIC_API_KEY");
const log = (event: Record<string, unknown>) => console.log(JSON.stringify(event));
const db = supabaseStore(supabaseUrl, serviceRoleKey);

Deno.serve(createHandler({
  secret: Deno.env.get("CATALOGUE_REFRESH_SECRET") ?? null,
  refresh: apiKey
    ? () =>
      runRefresh({
        db,
        model: createAnthropicClient(apiKey, SDK_MAX_RETRIES),
        now: () => new Date(),
        clock: () => Date.now(),
        log,
      })
    : null,
  log,
}));
