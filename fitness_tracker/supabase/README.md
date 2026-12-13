# Supabase — Fitness Tracker Backend

This directory holds the Postgres schema, migrations, and one-off
maintenance scripts for the app's Supabase backend. There are no Edge
Functions here — the voice bot that used to live in `functions/` was
removed in Spec A, along with its migrations, tables, and functions. The
live project no longer has the voice tables, so the one-off script that
dropped them was deleted. If the `voice_session_append_turn` or
`global_voice_spend_since` database functions are still there, drop them by
hand. The last version with the voice bot is the `voice-frozen` tag.

## Contents

- `schema.sql` — bootstraps a clean Supabase project (tables, indexes, RLS
  policies, and the shared `set_updated_at()` trigger helper). Run once
  against a brand-new project only; an existing project evolves through
  `migrations/` instead.
- `migrations/` — ordered SQL migrations for the linked Supabase project.
- `config.toml` — local Supabase CLI configuration (used by `supabase
  start` / `supabase db push`).
- `cleanup_duplicate_exercises_and_meals.sql`,
  `cleanup_legacy_catalog_ids.sql` — ad-hoc, idempotent cleanup scripts (see
  "One-off maintenance scripts" below).

## First-time setup

```sh
supabase login
supabase link --project-ref <your-project-ref>
```

## Local development

Run from the `fitness_tracker/` directory:

```sh
supabase start    # starts the local Postgres + Supabase stack
supabase db push  # applies pending migrations to the linked project
```

Nothing in this directory needs its own `.env.local` or secrets anymore —
that requirement belonged to the Edge Functions (`OPENAI_API_KEY` and
friends), which no longer exist in this repo.

## Deploying

Deploys are manual: trigger the `Supabase Deploy` GitHub Action
(`workflow_dispatch`, defined at `.github/workflows/supabase-deploy.yml` in
the repo root) to push pending migrations to the linked project. Review the
pending migrations first — never deploy out of order.

## Old voice migrations

Spec A deleted the four voice migrations from history instead of adding
reverting ones. If `supabase db push` complains about remote versions with
no local migration file, mark them reverted:

```sh
supabase migration repair --status reverted 20260507000000
supabase migration repair --status reverted 20260511000000
supabase migration repair --status reverted 20260527000000
supabase migration repair --status reverted 20260625000000
```

## One-off maintenance scripts

SQL scripts in this directory that are **not** Supabase migrations — they
are applied manually and are idempotent (safe to re-run).

| Script | Purpose |
|---|---|
| `cleanup_duplicate_exercises_and_meals.sql` | Collapses duplicate `(user_id, name)` exercise/meal rows and adds the UNIQUE constraint that backs them. |
| `cleanup_legacy_catalog_ids.sql` | Rewrites exercise/meal rows whose `id` used the pre-owner-scoping name-only UUIDv5 formula to the current owner-scoped formula. |

Each script contains a **STEP 1 DRY RUN** block and a **STEP 2 CLEANUP**
block — read the file header, run STEP 1 first, inspect the output, then
run STEP 2.
