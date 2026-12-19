-- ============================================================================
-- BentoFlex Remote Cross-Promo ("More from Ruiroute") Schema & Seed
-- Run once in Supabase SQL Editor (Project: ilvfxxfuxglsjzzogbwm)
-- ============================================================================
-- All items start with is_visible = false so the Settings section stays hidden
-- until you flip is_visible = true on any row in the Supabase Table Editor.
-- ============================================================================

create table if not exists public.app_promo_items (
  id text primary key,
  is_visible boolean not null default false,
  sort_order integer not null default 0,
  kind text not null default 'app' check (kind in ('app', 'blog')),
  emoji text not null default '🚀',
  name text not null,
  tagline text not null,
  description text not null default '',
  url text not null check (url ~ '^https://'),
  accent_hex text not null default '#FF4D6D',
  updated_at timestamptz not null default now()
);

create index if not exists app_promo_items_visible_order_idx
  on public.app_promo_items (is_visible, sort_order, id);

alter table public.app_promo_items enable row level security;

revoke all on table public.app_promo_items from anon, authenticated;
grant select on table public.app_promo_items to anon, authenticated;

drop policy if exists app_promo_items_select_visible on public.app_promo_items;
create policy app_promo_items_select_visible
  on public.app_promo_items
  for select
  to anon, authenticated
  using (is_visible = true);

-- Seed initial Ruiroute apps & blog — all hidden by default (is_visible = false).
-- Uses ON CONFLICT DO NOTHING so re-running never resets your live toggles.
insert into public.app_promo_items (
  id, is_visible, sort_order, kind, emoji, name, tagline, description, url, accent_hex
) values
  (
    'wahsey',
    false,
    10,
    'app',
    '🍜',
    'WahSey',
    'Singapore Hawker & Food Review App',
    'Discover standalone food spots & hawker centres, post honest dish reviews, check in, and earn community badges.',
    'https://ruiroute.co/#wahsey',
    '#F43F5E'
  ),
  (
    'jalanly',
    false,
    20,
    'app',
    '✈️',
    'Jalanly',
    'Collaborative Travel Itinerary Planner',
    'Plan, customize, and coordinate multi-day travel itineraries seamlessly with friends and family.',
    'https://ruiroute.co/#jalanly',
    '#DC2626'
  ),
  (
    'eattravelshiok',
    false,
    30,
    'blog',
    '🥢',
    'EatTravelShiok.com',
    'SG Food & Travel Companion Blog',
    'Deep-dives into Singapore hawker stalls, aesthetic cafes, and curated local food & travel logs.',
    'https://eattravelshiok.com',
    '#0D9488'
  )
on conflict (id) do nothing;
