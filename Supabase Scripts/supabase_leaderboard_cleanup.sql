-- ============================================================================
-- BentoFlex Global Leaderboard Cleanup, Unique Index & Upsert RPC
-- Run once in Supabase SQL Editor (Project: ilvfxxfuxglsjzzogbwm)
-- ============================================================================

-- 1. Purge existing duplicate/lower rows per (player_name, country_code, game_id),
--    retaining only each player's highest score (and earliest achieved_at on ties).
with ranked as (
  select
    id,
    row_number() over (
      partition by
        lower(trim(player_name)),
        upper(trim(coalesce(country_code, 'SG'))),
        coalesce(nullif(lower(trim(game_id)), ''), 'bento_stretch')
      order by score desc, achieved_at asc, id asc
    ) as rn
  from public.bento_leaderboard
)
delete from public.bento_leaderboard t
using ranked r
where t.id = r.id
  and r.rn > 1;

-- 2. Prevent future duplicate rows for the same player + country + game_id.
create unique index if not exists bento_leaderboard_unique_player_game_idx
  on public.bento_leaderboard (
    lower(trim(player_name)),
    upper(trim(country_code)),
    game_id
  );

-- 3. Atomic, security-definer score submission RPC (replaces older lower scores in place).
create or replace function public.bento_submit_score(
  p_player_name text,
  p_country_code text,
  p_score integer,
  p_grid_size integer default 8,
  p_game_id text default 'bento_stretch',
  p_achieved_at timestamptz default now(),
  p_crowned_at timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := regexp_replace(trim(coalesce(p_player_name, '')), '\s+', ' ', 'g');
  v_country text := upper(regexp_replace(trim(coalesce(p_country_code, 'SG')), '[^A-Za-z]', '', 'g'));
  v_game text := lower(trim(coalesce(p_game_id, 'bento_stretch')));
  v_grid integer := greatest(1, least(coalesce(p_grid_size, 8), 100));
  v_achieved timestamptz := coalesce(p_achieved_at, now());
begin
  if length(v_name) < 2 or length(v_name) > 18 then
    raise exception 'Invalid player_name length';
  end if;

  if length(v_country) <> 2 then
    v_country := 'SG';
  end if;

  if v_game not in ('bento_stretch', 'spin_swap', 'macro_swap', 'bridge_runner') then
    v_game := 'bento_stretch';
  end if;

  if p_score is null or p_score < 0 or p_score > 10000000 then
    raise exception 'Score out of valid range';
  end if;

  insert into public.bento_leaderboard (
    player_name,
    country_code,
    score,
    grid_size,
    game_id,
    achieved_at,
    crowned_at
  )
  values (
    v_name,
    v_country,
    p_score,
    v_grid,
    v_game,
    v_achieved,
    p_crowned_at
  )
  on conflict (
    lower(trim(player_name)),
    upper(trim(country_code)),
    game_id
  )
  do update set
    player_name = excluded.player_name,
    score = excluded.score,
    grid_size = excluded.grid_size,
    achieved_at = excluded.achieved_at,
    crowned_at = coalesce(public.bento_leaderboard.crowned_at, excluded.crowned_at)
  where excluded.score > public.bento_leaderboard.score;

  return jsonb_build_object('ok', true);
end;
$$;

grant execute on function public.bento_submit_score(text, text, integer, integer, text, timestamptz, timestamptz)
  to anon, authenticated;
