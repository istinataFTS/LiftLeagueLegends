-- Migration: career basics (game step 2)
--
-- Body weight (owner-only table; other players read it only through
-- player_body_weight when the owner shows it), other players' PRs (best set
-- per exercise name through player_records — raw sets stay owner-only), and
-- a public avatars bucket where each user has one photo only they can change.

-- ---------------------------------------------------------------------------
-- player_body_weights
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
