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

The deploy workflow pins Supabase CLI **3.7.0**. From v3 on, `db push`,
`migration list` and `migration repair` act on the **local** database unless
you pass `--remote`.

```sh
supabase login
supabase link <your-project-ref>
```

## Local development

Run from the `fitness_tracker/` directory:

```sh
supabase start             # starts the local Postgres + Supabase stack
supabase db push           # applies pending migrations to the local stack
supabase db push --remote  # applies them to the linked (live) project
```

Nothing in this directory needs its own `.env.local` or secrets anymore —
that requirement belonged to the Edge Functions (`OPENAI_API_KEY` and
friends), which no longer exist in this repo.

## Deploying

Deploys are manual: trigger the `Supabase Deploy` GitHub Action
(`workflow_dispatch`, defined at `.github/workflows/supabase-deploy.yml` in
the repo root). It needs the repository secrets `SUPABASE_ACCESS_TOKEN` and
`SUPABASE_PROJECT_REF`; `SUPABASE_DB_PASSWORD` is optional (without it the
CLI signs in with a temporary login role).

1. Run it with **dry run** ticked (the default). It prints the local and
   remote migration history and the migrations a push would apply. A dry
   run may start from any branch.
2. Read the log, then run it again from `main` with dry run unticked. A
   real push refuses to start from any other branch or from a tag.

A dry run shows the migrations of the branch it ran on, so do the last one
before a push from `main`.

Never deploy out of order.

**A migration that creates a table must also grant access to it** (`grant
select, … on table … to authenticated`, `grant all … to service_role`) next
to its policies. Since 2026-10-30 Supabase no longer does this for new
tables, and the app gets "permission denied" without it. See
`20261219000000_career_basics.sql`.

## Old voice migrations

Spec A deleted the four voice migrations from history instead of adding
reverting ones, but the live project's history still lists them (#203
baselined all six migrations there with `migration repair`). Until they are
dropped from that history, `db push` refuses to run. Put them in the
workflow's `revert_versions` input:

```
20260507000000 20260511000000 20260527000000 20260625000000
```

A dry run then previews the push as if they were gone, and skips any that
already are; a real push drops them from
`supabase_migrations.schema_migrations` (no schema change) before applying
the rest. Only a version with no file in `migrations/` can go in the list.
By hand, the same is:

```sh
supabase migration repair 20260507000000 20260511000000 20260527000000 20260625000000 \
  --status reverted --remote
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
