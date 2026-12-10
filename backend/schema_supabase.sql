-- Virtual Mum Production PostgreSQL Schema (Supabase + pgvector + PostGIS)
-- Run this in Supabase SQL Editor when moving from local SQLite to managed cloud persistence.

create extension if not exists "pgcrypto";
create extension if not exists "vector";
create extension if not exists "postgis";

create table if not exists public.users (
    id uuid primary key default gen_random_uuid(),
    display_name text not null,
    locale text not null default 'ar_eg',
    baseline_role text not null default 'warm_companion',
    radar_opt_in boolean not null default false,
    incognito_default boolean not null default false,
    location_consent boolean not null default false,
    created_at timestamptz not null default now()
);

create table if not exists public.persona_profiles (
    user_id uuid primary key references public.users(id) on delete cascade,
    baseline_role text not null default 'warm_companion',
    traits_json jsonb not null default '{
      "preferred_language": "ar_eg",
      "humor_level": 2,
      "formality_level": 2,
      "response_length": "balanced",
      "encouragement_style": "gentle_practical",
      "check_in_frequency": "medium",
      "confidence_score": 0.35
    }'::jsonb,
    interaction_count int not null default 0,
    updated_at timestamptz not null default now()
);

create table if not exists public.memories (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.users(id) on delete cascade,
    category text not null check (category in ('identity', 'goal', 'habit', 'preference', 'schedule', 'wellbeing', 'general')),
    content text not null,
    importance int not null default 3 check (importance between 1 and 5),
    embedding vector(3072),
    user_verified boolean not null default false,
    created_at timestamptz not null default now()
);

create table if not exists public.reminders (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.users(id) on delete cascade,
    title text not null,
    notes text,
    due_at timestamptz not null,
    status text not null default 'pending' check (status in ('pending', 'done', 'passed', 'snoozed')),
    snooze_count int not null default 0,
    pass_count int not null default 0,
    followup_sent boolean not null default false,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table if not exists public.messages (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.users(id) on delete cascade,
    role text not null check (role in ('user', 'assistant', 'system')),
    content text not null,
    media_type text,
    is_incognito boolean not null default false,
    created_at timestamptz not null default now()
);

create table if not exists public.emergency_contacts (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.users(id) on delete cascade,
    contact_name text not null,
    phone_number text not null,
    relation text,
    priority int not null default 1,
    created_at timestamptz not null default now()
);

create table if not exists public.sos_events (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.users(id) on delete cascade,
    location geography(point, 4326) not null,
    message text not null,
    notified_contacts jsonb not null default '[]'::jsonb,
    created_at timestamptz not null default now()
);

create table if not exists public.radar_locations (
    user_id uuid primary key references public.users(id) on delete cascade,
    location geography(point, 4326) not null,
    current_goal text,
    is_visible boolean not null default false,
    updated_at timestamptz not null default now()
);

create table if not exists public.friendships (
    id uuid primary key default gen_random_uuid(),
    requester_id uuid not null references public.users(id) on delete cascade,
    addressee_id uuid not null references public.users(id) on delete cascade,
    status text not null default 'pending' check (status in ('pending', 'accepted', 'rejected')),
    share_exact_location boolean not null default false,
    location_expires_at timestamptz,
    created_at timestamptz not null default now(),
    unique (requester_id, addressee_id)
);

-- Enable Row Level Security (RLS) so each user can only access their own personal data
alter table public.users enable row level security;
alter table public.persona_profiles enable row level security;
alter table public.memories enable row level security;
alter table public.reminders enable row level security;
alter table public.messages enable row level security;
alter table public.emergency_contacts enable row level security;
alter table public.sos_events enable row level security;
alter table public.radar_locations enable row level security;
alter table public.friendships enable row level security;
