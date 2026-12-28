-- Migration: fatigue adjustments (game step 3a)
--
-- A player's manual changes to one muscle's fatigue: −10 to +20 points,
-- at most once every 7 days per muscle, counted by the server's clock
-- (created_at). made_at is when the phone says it was made, at most a day
-- off. Rows can't be changed or deleted, so a later competition can trust
-- them.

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
