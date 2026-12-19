-- ============================================================================
-- BentoFlex Cross-Device Cloud Sync Schema & Security RPCs (Free-Tier Safe)
-- Run once in Supabase SQL Editor (Project: ilvfxxfuxglsjzzogbwm)
-- ============================================================================

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.player_cloud_saves (
  code_hash text primary key,
  payload jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

-- Block all direct table access from anon/authenticated clients.
-- Clients must go through the SECURITY DEFINER RPCs below using their
-- 12-character high-entropy Chef Sync Code (BENTO-XXXX-XXXX-XXXX).
alter table public.player_cloud_saves enable row level security;

revoke all on table public.player_cloud_saves from anon, authenticated;

create or replace function public._is_valid_bento_sync_code(p_code text)
returns boolean
language sql
immutable
as $$
  select p_code is not null
    and p_code ~ '^BENTO-[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{4}-[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{4}-[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{4}$';
$$;

create or replace function public.bento_sync_push(p_sync_code text, p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_clean_code text := upper(trim(coalesce(p_sync_code, '')));
  v_hash text;
  v_now timestamptz := now();
begin
  if not public._is_valid_bento_sync_code(v_clean_code) then
    raise exception 'Invalid sync code format';
  end if;

  if p_payload is null or jsonb_typeof(p_payload) <> 'object' then
    raise exception 'Payload must be a JSON object';
  end if;

  if pg_column_size(p_payload) > 65536 then
    raise exception 'Payload exceeds 64KB limit';
  end if;

  v_hash := encode(digest(v_clean_code, 'sha256'), 'hex');

  insert into public.player_cloud_saves (code_hash, payload, updated_at)
  values (v_hash, p_payload, v_now)
  on conflict (code_hash)
  do update set
    payload = excluded.payload,
    updated_at = v_now;

  return jsonb_build_object(
    'ok', true,
    'updated_at', v_now
  );
end;
$$;

create or replace function public.bento_sync_pull(p_sync_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_clean_code text := upper(trim(coalesce(p_sync_code, '')));
  v_hash text;
  v_row public.player_cloud_saves%rowtype;
begin
  if not public._is_valid_bento_sync_code(v_clean_code) then
    raise exception 'Invalid sync code format';
  end if;

  v_hash := encode(digest(v_clean_code, 'sha256'), 'hex');

  select * into v_row
  from public.player_cloud_saves
  where code_hash = v_hash;

  if not found then
    return jsonb_build_object('found', false);
  end if;

  return jsonb_build_object(
    'found', true,
    'payload', v_row.payload,
    'updated_at', v_row.updated_at
  );
end;
$$;

create or replace function public.bento_sync_delete(p_sync_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_clean_code text := upper(trim(coalesce(p_sync_code, '')));
  v_hash text;
  v_deleted integer := 0;
begin
  if not public._is_valid_bento_sync_code(v_clean_code) then
    raise exception 'Invalid sync code format';
  end if;

  v_hash := encode(digest(v_clean_code, 'sha256'), 'hex');

  delete from public.player_cloud_saves
  where code_hash = v_hash;
  get diagnostics v_deleted = row_count;

  return jsonb_build_object(
    'ok', true,
    'deleted', v_deleted > 0
  );
end;
$$;

revoke all on function public._is_valid_bento_sync_code(text) from public;
grant execute on function public.bento_sync_push(text, jsonb) to anon, authenticated;
grant execute on function public.bento_sync_pull(text) to anon, authenticated;
grant execute on function public.bento_sync_delete(text) to anon, authenticated;
