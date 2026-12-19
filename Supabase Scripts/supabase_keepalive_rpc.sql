-- ============================================================================
-- BentoFlex Free-Tier Keep-Alive Heartbeat (Idempotent)
-- Project: ilvfxxfuxglsjzzogbwm
--
-- Purpose:
--   Supabase Free Tier pauses projects after 7 days with no Postgres activity.
--   This script creates a tiny single-row table and a SECURITY DEFINER RPC
--   that performs a real INSERT ... ON CONFLICT DO UPDATE write on every ping,
--   unambiguously resetting the inactivity clock without exposing table access.
-- ============================================================================

create table if not exists public.keepalive_heartbeat (
  id integer primary key check (id = 1),
  last_pinged_at timestamptz not null default now(),
  ping_count bigint not null default 1,
  last_source text not null default 'unknown'
);

-- Enable RLS and block all direct anon/authenticated table access.
alter table public.keepalive_heartbeat enable row level security;

revoke all on table public.keepalive_heartbeat from anon, authenticated;

-- Safe RPC callable via POST /rest/v1/rpc/bento_keepalive_ping
create or replace function public.bento_keepalive_ping(p_source text default 'cron')
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_source text;
  v_row public.keepalive_heartbeat%rowtype;
begin
  -- Sanitize caller label (length-bounded, printable characters only)
  v_source := coalesce(nullif(left(trim(p_source), 40), ''), 'cron');
  v_source := regexp_replace(v_source, '[^a-zA-Z0-9._:-]', '', 'g');
  if v_source = '' then
    v_source := 'cron';
  end if;

  insert into public.keepalive_heartbeat (id, last_pinged_at, ping_count, last_source)
  values (1, now(), 1, v_source)
  on conflict (id) do update
    set last_pinged_at = now(),
        ping_count = public.keepalive_heartbeat.ping_count + 1,
        last_source = excluded.last_source
  returning * into v_row;

  return jsonb_build_object(
    'ok', true,
    'ping_count', v_row.ping_count,
    'last_pinged_at', v_row.last_pinged_at,
    'last_source', v_row.last_source
  );
end;
$$;

revoke all on function public.bento_keepalive_ping(text) from public;
grant execute on function public.bento_keepalive_ping(text) to anon, authenticated;
