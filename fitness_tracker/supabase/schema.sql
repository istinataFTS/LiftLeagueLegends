-- =============================================================================
-- Fitness Tracker — Supabase schema
-- Run this file against a clean Supabase project to fully bootstrap the schema.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- Helper: automatically bump updated_at on every row change
-- ---------------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;


-- ---------------------------------------------------------------------------
-- exercises
-- ---------------------------------------------------------------------------
create table public.exercises (
  id            uuid        primary key default gen_random_uuid(),
  user_id       uuid        not null references auth.users(id) on delete cascade,
  name          text        not null,
  muscle_groups text[]      not null default '{}',
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  -- Mirrors the local sqlite UNIQUE(name, COALESCE(owner_user_id, '')).
  -- Without this, the client's pull step trips its local UNIQUE index when
  -- two cloud rows share (user_id, name).
  constraint exercises_user_id_name_key unique (user_id, name)
);

create index idx_exercises_user_id   on public.exercises(user_id);
create index idx_exercises_updated_at on public.exercises(updated_at);

create trigger trg_exercises_updated_at
  before update on public.exercises
  for each row execute function public.set_updated_at();

alter table public.exercises enable row level security;

create policy "exercises: owner select"
  on public.exercises for select
  to authenticated
  using (user_id = auth.uid());

create policy "exercises: owner insert"
  on public.exercises for insert
  to authenticated
  with check (user_id = auth.uid());

create policy "exercises: owner update"
  on public.exercises for update
  to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create policy "exercises: owner delete"
  on public.exercises for delete
  to authenticated
  using (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- meals
-- ---------------------------------------------------------------------------
create table public.meals (
  id                 uuid        primary key default gen_random_uuid(),
  user_id            uuid        not null references auth.users(id) on delete cascade,
  name               text        not null,
  serving_size_grams double precision not null,
  carbs_per_100g     double precision not null,
  protein_per_100g   double precision not null,
  fat_per_100g       double precision not null,
  calories_per_100g  double precision not null,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  -- See note on public.exercises.exercises_user_id_name_key.
  constraint meals_user_id_name_key unique (user_id, name)
);

create index idx_meals_user_id    on public.meals(user_id);
create index idx_meals_updated_at on public.meals(updated_at);

create trigger trg_meals_updated_at
  before update on public.meals
  for each row execute function public.set_updated_at();

alter table public.meals enable row level security;

create policy "meals: owner select"
  on public.meals for select
  to authenticated
  using (user_id = auth.uid());

create policy "meals: owner insert"
  on public.meals for insert
  to authenticated
  with check (user_id = auth.uid());

create policy "meals: owner update"
  on public.meals for update
  to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create policy "meals: owner delete"
  on public.meals for delete
  to authenticated
  using (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- workout_sets
-- References exercises(id) — exercises must be synced first.
-- ---------------------------------------------------------------------------
create table public.workout_sets (
  id           uuid        primary key default gen_random_uuid(),
  user_id      uuid        not null references auth.users(id) on delete cascade,
  exercise_id  uuid        not null references public.exercises(id) on delete cascade,
  reps         integer     not null,
  weight       double precision not null,
  intensity    integer     not null,
  performed_at timestamptz not null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create index idx_workout_sets_user_id      on public.workout_sets(user_id);
create index idx_workout_sets_exercise_id  on public.workout_sets(exercise_id);
create index idx_workout_sets_performed_at on public.workout_sets(performed_at);
create index idx_workout_sets_updated_at   on public.workout_sets(updated_at);

create trigger trg_workout_sets_updated_at
  before update on public.workout_sets
  for each row execute function public.set_updated_at();

alter table public.workout_sets enable row level security;

create policy "workout_sets: owner select"
  on public.workout_sets for select
  to authenticated
  using (user_id = auth.uid());

create policy "workout_sets: owner insert"
  on public.workout_sets for insert
  to authenticated
  with check (user_id = auth.uid());

create policy "workout_sets: owner update"
  on public.workout_sets for update
  to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create policy "workout_sets: owner delete"
  on public.workout_sets for delete
  to authenticated
  using (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- nutrition_logs
-- meal_id is nullable — a log may reference a saved meal or be ad-hoc.
-- ---------------------------------------------------------------------------
create table public.nutrition_logs (
  id             uuid        primary key default gen_random_uuid(),
  user_id        uuid        not null references auth.users(id) on delete cascade,
  meal_id        uuid        references public.meals(id) on delete set null,
  meal_name      text        not null,
  grams_consumed double precision,
  protein_grams  double precision not null,
  carbs_grams    double precision not null,
  fat_grams      double precision not null,
  calories       double precision not null,
  logged_at      timestamptz not null,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create index idx_nutrition_logs_user_id    on public.nutrition_logs(user_id);
create index idx_nutrition_logs_meal_id    on public.nutrition_logs(meal_id);
create index idx_nutrition_logs_logged_at  on public.nutrition_logs(logged_at);
create index idx_nutrition_logs_updated_at on public.nutrition_logs(updated_at);

create trigger trg_nutrition_logs_updated_at
  before update on public.nutrition_logs
  for each row execute function public.set_updated_at();

alter table public.nutrition_logs enable row level security;

create policy "nutrition_logs: owner select"
  on public.nutrition_logs for select
  to authenticated
  using (user_id = auth.uid());

create policy "nutrition_logs: owner insert"
  on public.nutrition_logs for insert
  to authenticated
  with check (user_id = auth.uid());

create policy "nutrition_logs: owner update"
  on public.nutrition_logs for update
  to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create policy "nutrition_logs: owner delete"
  on public.nutrition_logs for delete
  to authenticated
  using (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- user_profiles
-- One row per auth user. id is the FK to auth.users.
-- is_public controls profile discoverability in the social graph.
-- ---------------------------------------------------------------------------
create table public.user_profiles (
  id           uuid        primary key references auth.users(id) on delete cascade,
  username     text        not null unique,
  display_name text,
  bio          text,
  avatar_url   text,
  is_public    boolean     not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create index idx_user_profiles_username   on public.user_profiles(username);
create index idx_user_profiles_updated_at on public.user_profiles(updated_at);

create trigger trg_user_profiles_updated_at
  before update on public.user_profiles
  for each row execute function public.set_updated_at();

alter table public.user_profiles enable row level security;

-- Owner always sees their own profile; others see it only when is_public = true.
create policy "user_profiles: select"
  on public.user_profiles for select
  to authenticated
  using (id = auth.uid() or is_public = true);

create policy "user_profiles: owner insert"
  on public.user_profiles for insert
  to authenticated
  with check (id = auth.uid());

create policy "user_profiles: owner update"
  on public.user_profiles for update
  to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

create policy "user_profiles: owner delete"
  on public.user_profiles for delete
  to authenticated
  using (id = auth.uid());

-- ---------------------------------------------------------------------------
-- Access for the app to the five tables above. New Supabase projects don't
-- give it by default (since 2026-05-30); the policies still decide which
-- rows. Tables below grant their own.
-- ---------------------------------------------------------------------------
grant select, insert, update, delete
  on table public.exercises, public.meals, public.workout_sets,
           public.nutrition_logs, public.user_profiles
  to authenticated;
grant all
  on table public.exercises, public.meals, public.workout_sets,
           public.nutrition_logs, public.user_profiles
  to service_role;

-- ---------------------------------------------------------------------------
-- player_body_weights (game: matchmaking and the Career card)
-- Owner-only. Other players read a weight only through player_body_weight().
-- ---------------------------------------------------------------------------
create table if not exists public.player_body_weights (
  user_id    uuid             primary key references auth.users(id) on delete cascade,
  weight_kg  double precision not null check (weight_kg between 30 and 300),
  weighed_at timestamptz      not null,
  is_visible boolean          not null default true,
  updated_at timestamptz      not null default now()
);

drop trigger if exists trg_player_body_weights_updated_at
  on public.player_body_weights;
create trigger trg_player_body_weights_updated_at
  before update on public.player_body_weights
  for each row execute function public.set_updated_at();

-- A save held up on the network can reach the server after a newer one
-- (the app gives up waiting after 10 s, the request may still arrive). The
-- older weighing never replaces the newer; visibility changes still apply.
create or replace function public.keep_latest_body_weight()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.weighed_at < old.weighed_at then
    new.weight_kg  := old.weight_kg;
    new.weighed_at := old.weighed_at;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_player_body_weights_keep_latest
  on public.player_body_weights;
create trigger trg_player_body_weights_keep_latest
  before update on public.player_body_weights
  for each row execute function public.keep_latest_body_weight();

alter table public.player_body_weights enable row level security;

-- Since 2026-10-30 Supabase no longer opens new tables to the app: without
-- these grants every request is refused. The policies still decide which
-- rows. The revoke gives the same access on projects with the old default.
revoke all on table public.player_body_weights from anon, authenticated;
grant select, insert, update on table public.player_body_weights to authenticated;
grant all on table public.player_body_weights to service_role;

drop policy if exists "player_body_weights: owner select"
  on public.player_body_weights;
create policy "player_body_weights: owner select"
  on public.player_body_weights for select
  to authenticated
  using (user_id = auth.uid());

drop policy if exists "player_body_weights: owner insert"
  on public.player_body_weights;
create policy "player_body_weights: owner insert"
  on public.player_body_weights for insert
  to authenticated
  with check (user_id = auth.uid());

drop policy if exists "player_body_weights: owner update"
  on public.player_body_weights;
create policy "player_body_weights: owner update"
  on public.player_body_weights for update
  to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- player_body_weight(target): another player's weight, only when they show
-- it and their profile is public. Your own is always returned.
-- ---------------------------------------------------------------------------
create or replace function public.player_body_weight(target uuid)
returns double precision
language sql
stable
security definer
set search_path = public
as $$
  select w.weight_kg
  from public.player_body_weights w
  join public.user_profiles p on p.id = w.user_id
  where w.user_id = target
    and (target = auth.uid() or (w.is_visible and p.is_public));
$$;

-- ---------------------------------------------------------------------------
-- player_records(target): a player's best set per exercise name — heaviest,
-- then most reps, then earliest. Only these rows leave the server; the raw
-- sets stay owner-only. Nothing for a private profile (unless it is yours).
-- ---------------------------------------------------------------------------
create or replace function public.player_records(target uuid)
returns table (
  exercise_name text,
  weight        double precision,
  reps          integer,
  performed_at  timestamptz
)
language sql
stable
security definer
set search_path = public
as $$
  select distinct on (lower(btrim(e.name)))
         btrim(e.name), s.weight, s.reps, s.performed_at
  from public.workout_sets s
  -- The set's owner must own the exercise too: a set can point at any
  -- exercise id (the foreign key checks only that it exists), and this
  -- function reads past the exercises' owner-only policy.
  join public.exercises e on e.id = s.exercise_id and e.user_id = s.user_id
  where s.user_id = target
    and (
      target = auth.uid()
      or exists (
        select 1 from public.user_profiles p
        where p.id = target and p.is_public
      )
    )
  order by lower(btrim(e.name)), s.weight desc, s.reps desc, s.performed_at asc;
$$;

revoke all on function public.player_body_weight(uuid) from public, anon;
revoke all on function public.player_records(uuid) from public, anon;
grant execute on function public.player_body_weight(uuid) to authenticated;
grant execute on function public.player_records(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- avatars bucket: anyone can read a photo by its link. Each user has one
-- file, <their id>/avatar.jpg, and only they can write, replace or delete
-- it. The select policy is needed as well: Storage reads the row before an
-- upload that may overwrite (upsert) and before a remove, so without it
-- uploads are refused and removes delete nothing. It also keeps listing to
-- the user's own file.
-- 2 MB and JPEG only: a 512 px photo is far smaller, and nothing else (big
-- files, web pages) can be stored and served from the project.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 2097152, array['image/jpeg'])
on conflict (id) do update
  set public             = excluded.public,
      file_size_limit    = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "avatars: owner select" on storage.objects;
create policy "avatars: owner select"
  on storage.objects for select
  to authenticated
  using (
    bucket_id = 'avatars'
    and name = auth.uid()::text || '/avatar.jpg'
  );

drop policy if exists "avatars: owner insert" on storage.objects;
create policy "avatars: owner insert"
  on storage.objects for insert
  to authenticated
  with check (
    bucket_id = 'avatars'
    and name = auth.uid()::text || '/avatar.jpg'
  );

drop policy if exists "avatars: owner update" on storage.objects;
create policy "avatars: owner update"
  on storage.objects for update
  to authenticated
  using (
    bucket_id = 'avatars'
    and name = auth.uid()::text || '/avatar.jpg'
  )
  with check (
    bucket_id = 'avatars'
    and name = auth.uid()::text || '/avatar.jpg'
  );

drop policy if exists "avatars: owner delete" on storage.objects;
create policy "avatars: owner delete"
  on storage.objects for delete
  to authenticated
  using (
    bucket_id = 'avatars'
    and name = auth.uid()::text || '/avatar.jpg'
  );

-- ---------------------------------------------------------------------------
-- fatigue_adjustments: a player's manual changes to one muscle's fatigue,
-- -10 to +20 points, at most once every 7 days per muscle by the server's
-- clock (created_at). made_at is when the phone says it was made, at most a
-- day off. Rows can't be changed or deleted.
-- ---------------------------------------------------------------------------
create table if not exists public.fatigue_adjustments (
  id           uuid        primary key default gen_random_uuid(),
  user_id      uuid        not null references auth.users(id) on delete cascade,
  muscle       text        not null check (muscle in (
                 'shoulders', 'rear-delts', 'upper-traps', 'lower-traps',
                 'chest', 'lats', 'biceps', 'triceps', 'forearms', 'abs',
                 'obliques', 'lovehandles', 'lower-back', 'glutes',
                 'hipadductors', 'quads', 'hamstrings', 'calves')),
  delta_points smallint    not null
                 check (delta_points between -10 and 20 and delta_points <> 0),
  made_at      timestamptz not null default now(),
  created_at   timestamptz not null default now()
);

create index if not exists idx_fatigue_adjustments_user_muscle_created
  on public.fatigue_adjustments (user_id, muscle, created_at desc);

-- Server time, and once every 7 days per muscle. The lock makes two
-- adjustments sent at the same moment take turns.
create or replace function public.fatigue_adjustment_rules()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.created_at := now();
  -- By the phone's clock, like its sets, so the two stay in order. One that
  -- is more than a day off is not a clock running fast or slow.
  if new.made_at is null
    or new.made_at not between now() - interval '1 day' and now() + interval '1 day'
  then
    new.made_at := now();
  end if;
  perform pg_advisory_xact_lock(hashtext(new.user_id::text || ':' || new.muscle));
  if exists (
    select 1 from public.fatigue_adjustments a
    where a.user_id = new.user_id
      and a.muscle = new.muscle
      and a.created_at > now() - interval '7 days'
  ) then
    raise exception 'fatigue for % was already adjusted in the last 7 days',
      new.muscle using errcode = 'P0001';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_fatigue_adjustment_rules
  on public.fatigue_adjustments;
create trigger trg_fatigue_adjustment_rules
  before insert on public.fatigue_adjustments
  for each row execute function public.fatigue_adjustment_rules();

alter table public.fatigue_adjustments enable row level security;

-- Since 2026-10-30 Supabase no longer opens new tables to the app: without
-- these grants every request is refused. The policies still decide which
-- rows. The revoke gives the same access on projects with the old default.
revoke all on table public.fatigue_adjustments from anon, authenticated;
grant select, insert on table public.fatigue_adjustments to authenticated;
grant all on table public.fatigue_adjustments to service_role;

drop policy if exists "fatigue_adjustments: owner select"
  on public.fatigue_adjustments;
create policy "fatigue_adjustments: owner select"
  on public.fatigue_adjustments for select
  to authenticated
  using (user_id = auth.uid());

drop policy if exists "fatigue_adjustments: owner insert"
  on public.fatigue_adjustments;
create policy "fatigue_adjustments: owner insert"
  on public.fatigue_adjustments for insert
  to authenticated
  with check (user_id = auth.uid());
