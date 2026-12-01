import { SDK_MAX_RETRIES } from "./config.ts";
import { createHandler } from "./handler.ts";
import { createAnthropicClient } from "./model.ts";
import { supabaseDeps } from "./supabase_adapters.ts";

const supabaseUrl = Deno.env.get("SUPABASE_URL");
const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
if (!supabaseUrl || !serviceRoleKey) throw new Error("SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY must be set");

// Read from the function's secrets only; never from the request and never logged.
const apiKey = Deno.env.get("ANTHROPIC_API_KEY");

Deno.serve(createHandler({
  ...supabaseDeps(supabaseUrl, serviceRoleKey),
  model: apiKey ? createAnthropicClient(apiKey, SDK_MAX_RETRIES) : null,
  now: () => new Date(),
  log: (event) => console.log(JSON.stringify(event)),
}));
