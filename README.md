# SPEARE

Fragrance catalogue, collection, discovery, retail and collector community.
Flutter (Android + iOS) on Supabase. The product brief is the
*SPEARE Master Product & Security Blueprint*; read it before changing architecture.

## Status: M01 Foundation done, M02 in progress

| Area | State |
|---|---|
| Flutter shell: required sign-in, five tabs (Home, Discover, Shop, Collection, Profile; owner decision 2026-11-22, Community folds into the Home feed), dark/gold theme | Done, analyzer clean, widget test passes |
| Discover: catalogue search by name (published fragrances only) | Done, untested against a live project |
| Supabase schema `supabase/migrations/0001_initial_schema.sql` | Applies on Postgres 16 |
| RLS on every table, default deny, no anon access | Done |
| RLS negative tests `supabase/tests/rls_test.sql` (44 checks) | Pass on Postgres 16 with a Supabase auth stub |
| CI: format, analyze, Flutter tests, migration + RLS tests, Gitleaks | Written, not yet run on GitHub |
| M02: profile editing (username, bio, private account) | Done, untested against a live project |
| M02: fragrance detail with note pyramid; add to collection, wishlist, sampled | Done, untested against a live project |
| M02: collection and wishlist lists, remove, show/hide on profile | Done, untested against a live project |
| M02: private bottle details (price paid, remaining), preferences, data export, account deletion | Not done |
| Stage 1: show-password, gold wordmark, profile pictures (private bucket, metadata stripped), fragrance photo slots, notification settings (`0002_profile_media_settings.sql`) | Done, RLS tests pass |
| Stage 2: splash and gold spear icon, people search, public profiles (posts, showcased bottles, next buys), follow, feed (For you / Following), SOTD and reviews, likes, comments, report, block, hourly rate limits (`0003_social.sql`) | Done, RLS tests pass |
| Live Supabase dev project, Android test build | Done |

Not in M01 by design: seller writes, payments, order mutations, moderation tools and role
assignment. Those go through trusted backend functions in later milestones. Rate limits on
posts/follows/likes are also still to do (M05).

## Run the app

1. Create a **development** Supabase project (keep dev, staging and production separate).
2. Apply the migrations in order: `supabase db push`, or paste each file in `supabase/migrations/` into the SQL editor.
3. Optional, dev only: run `supabase/seed.sql` to load six sample fragrances.
4. `cp .env.example.json .env.json` and fill in the project URL and **publishable** key.
   Never put the service-role key in the app or the repo.
5. `flutter run --dart-define-from-file=.env.json`

## Run the database tests locally

Against any throwaway Postgres 15+ database (not a Supabase project, the stub creates its own `auth` schema):

```sh
psql -v ON_ERROR_STOP=1 -f supabase/tests/00_supabase_stub.sql -f supabase/migrations/0001_initial_schema.sql
psql -qtA -v ON_ERROR_STOP=1 -f supabase/tests/rls_test.sql
```

## Security model in one paragraph

The app is an untrusted client. Every table has RLS forced on and starts with no grants;
access is opened per table and per column. Roles, seller status, catalogue, retail
listings and orders are read-only to clients. Private collection details (price paid,
notes) live in an owner-only table so a showcase can never leak them. Follow status is set
by the server, blocks remove follows and hide content both ways.
