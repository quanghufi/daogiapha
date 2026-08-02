# Supabase database source of truth

The ordered files in `migrations/` are the only canonical migration chain for local reset, CI, and future deployments. Supabase applies them lexicographically, then loads `seed.sql` for deterministic local security fixtures.

From `frontend/`, use `pnpm db:start` and `pnpm db:reset` for the local stack.

Gate 1 database coverage lives in `tests/database/`: four contract suites (`001`–`004`) plus the supplemental `005_table_lockdown.sql` direct-CRUD matrix. `pnpm test:db` runs the Supabase CLI's database-test discovery for this directory.

Files in `legacy/` are immutable historical inputs retained for traceability. They are not canonical migrations and must not be applied in addition to `migrations/`.

Never run `legacy/full-migration.sql` or `pnpm db:reset` against production.
