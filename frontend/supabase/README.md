# Supabase database source of truth

The ordered files in `migrations/` are the only canonical migration chain for local reset, CI, and future deployments. Supabase applies them lexicographically, then loads `seed.sql` for deterministic local security fixtures.

From `frontend/`, use `pnpm db:start` and `pnpm db:reset` for the local stack.

Gate 1 database coverage lives in `tests/database/`: five pgTAP contract suites with 260 TAP assertions total — `001_profile_authorization.sql` (6), `002_people_visibility.sql` (149), `003_scoped_editor.sql` (20), `004_admin_operations.sql` (13), and `005_table_lockdown.sql` (72). `pnpm test:db` runs the Supabase CLI's database-test discovery for this directory.

Files in `legacy/` are immutable historical inputs retained for traceability. They are not canonical migrations and must not be applied in addition to `migrations/`.

Never run `legacy/full-migration.sql` or `pnpm db:reset` against production.
