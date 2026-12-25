-- Offbeat Free Cloud Sync Table (Supabase Free Tier)
-- Run this once in your Supabase SQL Editor to enable Mobile <-> Laptop sync.

create table if not exists public.offbeat_sync_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  playlists_json text not null default '[]',
  liked_ids text[] not null default '{}',
  rematched_sources jsonb not null default '{}'::jsonb,
  handoff_track_id text,
  handoff_track_title text,
  handoff_position_seconds integer not null default 0,
  handoff_device_name text,
  updated_at timestamptz not null default now()
);

alter table public.offbeat_sync_profiles enable row level security;

create policy "Users manage their own Offbeat sync profile"
  on public.offbeat_sync_profiles
  for all
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);
