# Supabase database source of truth

Supabase Cloud is the production backend for Auth, PostgreSQL, and Storage;
Vercel hosts the Next.js application. The local CLI/Docker commands in this
file are test-harness commands only and do not describe a production VM.

The ordered files in `migrations/` are the only canonical migration chain for local reset, CI, and future deployments. Supabase applies them lexicographically, then loads `seed.sql` for deterministic local security fixtures.

From `frontend/`, use `pnpm db:start` and `pnpm db:reset` for the local stack.

The production-hardening migrations are additive and ordered after the
baseline: `202608020001_security_expand.sql` creates the privacy projections
and trusted RPC boundary; deploy the path-aware application; then
`202608020002_security_lockdown.sql` revokes direct table access and keeps a
temporary media compatibility policy; finally
`202608020003_storage_lockdown.sql` makes `media` and `documents` private and
enforces signed-URL capability policies; `202608020004_admin_safety.sql` is
applied last in the staged rollout and installs the transactional
backup/restore/reset RPCs. Never run these files against
production without the preflight and rollback procedure in `docs/runbooks/`.

Gate 1 database coverage lives in `tests/database/`: five pgTAP contract suites with 279 TAP assertions total — `001_profile_authorization.sql` (6), `002_people_visibility.sql` (149), `003_scoped_editor.sql` (28), `004_admin_operations.sql` (24), and `005_table_lockdown.sql` (72). `pnpm test:db` runs the Supabase CLI's database-test discovery for this directory.

Files in `legacy/` are immutable historical inputs retained for traceability. They are not canonical migrations and must not be applied in addition to `migrations/`.

Never run `legacy/full-migration.sql` or `pnpm db:reset` against production.
