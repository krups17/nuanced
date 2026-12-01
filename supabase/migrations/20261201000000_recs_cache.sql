-- Shared cache of model recommendations, a per-user counter of model calls, and a global daily counter.
--
-- rec_cache holds no personal data: rows are keyed by a hash of the coarse profile bucket (depth, whether
-- it's confirmed, undertone/redness/chroma bands, contrast, lip depth relative to the skin, known nuance
-- kinds/areas/severities), category, market, budget, prompt version and model. No user id, photo, raw colour
-- value or free text is stored; requests carrying free-text nuances are never cached.
--
-- Only the edge function (service role) touches these tables. Row-level security is on with no
-- policies, and app roles get no table or function privileges, so signed-in users can't read the
-- cache or reset a counter through the API.

create table public.rec_cache (
  cache_key text primary key check (cache_key ~ '^recs:[0-9a-f]{64}$'),
  category text not null check (category in ('lips', 'foundationConcealer', 'blushBronzer', 'eyes')),
  market text not null check (market in ('CA', 'US')),
  prompt_version text not null,
  bucket jsonb not null,
  response jsonb not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  check (expires_at > created_at)
);

create index rec_cache_expires_at_idx on public.rec_cache (expires_at);

alter table public.rec_cache enable row level security;
revoke all on table public.rec_cache from anon, authenticated;

-- Per-user, fixed-window count of requests that reached the model. Rows are deleted with the account.
create table public.rec_rate_limits (
  user_id uuid not null references auth.users (id) on delete cascade,
  window_start timestamptz not null,
  calls integer not null check (calls > 0),
  primary key (user_id, window_start)
);

alter table public.rec_rate_limits enable row level security;
revoke all on table public.rec_rate_limits from anon, authenticated;

-- All users' model calls per UTC day: a backstop on spend.
create table public.rec_daily_model_calls (
  day date primary key,
  calls integer not null check (calls > 0)
);

alter table public.rec_daily_model_calls enable row level security;
revoke all on table public.rec_daily_model_calls from anon, authenticated;

-- Counts one model call for p_user_id if both limits allow it. Returns 'ok', 'user' (this user's limit for
-- the window) or 'global' (everyone's limit for the UTC day). A user already over their limit never touches
-- the global count, and a call the global limit refuses isn't charged to the user. Windows are aligned to
-- the Unix epoch, so a one-day window is the UTC day and the function can compute Retry-After.
create function public.rec_take_model_call(
  p_user_id uuid,
  p_window_seconds integer,
  p_max_user_calls integer,
  p_max_daily_calls integer
)
returns text
language plpgsql
set search_path = ''
as $$
declare
  v_window timestamptz;
  v_day date;
  v_user_calls integer;
  v_daily_calls integer;
begin
  if p_window_seconds <= 0 or p_max_user_calls <= 0 or p_max_daily_calls <= 0 then
    raise exception 'window and limits must be positive';
  end if;
  v_window := to_timestamp(floor(extract(epoch from now()) / p_window_seconds) * p_window_seconds);
  v_day := (now() at time zone 'utc')::date;

  insert into public.rec_rate_limits as r (user_id, window_start, calls)
  values (p_user_id, v_window, 1)
  on conflict (user_id, window_start) do update set calls = r.calls + 1
  returning r.calls into v_user_calls;

  delete from public.rec_rate_limits
  where user_id = p_user_id and window_start < v_window;

  if v_user_calls > p_max_user_calls then
    return 'user';
  end if;

  insert into public.rec_daily_model_calls as d (day, calls)
  values (v_day, 1)
  on conflict (day) do update set calls = d.calls + 1
  returning d.calls into v_daily_calls;

  delete from public.rec_daily_model_calls where day < v_day - 30;

  if v_daily_calls > p_max_daily_calls then
    delete from public.rec_rate_limits
    where user_id = p_user_id and window_start = v_window and calls = 1;
    update public.rec_rate_limits set calls = calls - 1
    where user_id = p_user_id and window_start = v_window and calls > 1;
    return 'global';
  end if;

  return 'ok';
end;
$$;

revoke all on function public.rec_take_model_call(uuid, integer, integer, integer) from public, anon, authenticated;
grant execute on function public.rec_take_model_call(uuid, integer, integer, integer) to service_role;
