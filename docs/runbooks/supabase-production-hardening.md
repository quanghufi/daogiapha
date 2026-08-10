# Supabase production hardening runbook

This runbook is for the project owner or an approved operator. It never runs a
production migration from the application and it does not contain credentials.
Use a maintenance window, keep an out-of-band schema/data dump, and record the
operator and commit SHA in the change ticket.

## Hosting topology

Production is hosted by Vercel and Supabase Cloud: Vercel serves the Next.js
application, while Supabase Cloud provides Auth, PostgreSQL, and Storage. No
production virtual machine is part of this architecture. Docker/Podman in the
local verification instructions is only a local/CI Supabase test harness; the
production steps below are applied to the hosted Supabase project by an
authorized operator.

## 1. Preflight and stop conditions

1. Confirm the application commit, migration files, and CI run are identified.
2. Export a database dump and verify it can be read outside Supabase. Create a
   separate backup of Storage metadata; media files are not deleted by restore
   or reset.
3. Run the following read-only checks against the target database. Stop if any
   query fails or returns a schema different from the canonical baseline:

   ```sql
   select to_regclass('public.people'), to_regclass('public.profiles'),
          to_regclass('public.families'), to_regclass('public.children');
   select column_name from information_schema.columns
     where table_schema = 'public' and table_name = 'people'
     order by ordinal_position;
   select id, public from storage.buckets
     where id in ('media', 'documents', 'backups');
   ```

4. Confirm the migration history contains the baseline and Sprint 8 files,
   and that no production credential is present in a migration, log, or CI
   artifact. Do not run `full-migration.sql`, `supabase db reset`, or any seed
   file against production.

## 2. Expand (database compatibility phase)

Apply `frontend/supabase/migrations/202608020001_security_expand.sql` with the
normal migration mechanism. This phase adds nullable storage paths, privacy
constraints, security-barrier views, trusted helpers/RPCs, audit logging, and
the private backup bucket while leaving the old table policies usable during
the application deployment. Verify that the migration completed and that the
old application still has read access before proceeding.

Do not apply the later lockdown/admin files in this phase. The staged rollout
below follows the canonical filename order so migration history remains
linear; the application is compatible with the expand-phase policies while the
remaining files are queued.

## 3. Deploy the application

Deploy the application built from the same commit. Verify:

- an anonymous request sees only level-0 basic people data;
- a verified viewer sees level 0–1 with sensitive fields masked as specified;
- a linked viewer sees level-2 sensitive data only for the linked person;
- a scoped editor can read/write only its subtree and can create a child with
  either parent omitted;
- an admin can load the admin pages; invoke backup/restore/reset only after
  `202608020004_admin_safety.sql` is applied;
- profile/avatar and document uploads return object paths and reads use
  one-hour signed URLs.

Keep the old policy rollback available until all checks pass. The application
must be able to use both the compatibility media policy and the new paths in
this interval.

## 4. Lock down direct table access

After the application smoke test, apply the remaining canonical files in
order. First apply `202608020002_security_lockdown.sql`. It revokes direct CRUD access to
`people`, `profiles`, `families`, and `children`, removes broad policies, and
leaves only the compatibility media metadata policy for the storage phase.
Then apply `202608020003_storage_lockdown.sql`. It makes `media` and
`documents` private, replaces Storage policies with capability checks, and
removes the old public object-read path. This second file is intentionally
ordered after application deployment because old clients using public URLs
would otherwise lose media access.
Finally apply `202608020004_admin_safety.sql`. It replaces the expand-phase
restore/reset placeholders with the transactional RPCs used by the deployed
admin routes. Verify function signatures and grants before invoking any admin
data-safety operation; never run reset or restore as part of migration.

## 5. Post-lockdown smoke test

Run the role matrix twice (before and after the storage migration) and save
status codes, not payloads containing personal data:

- REST `GET/POST/PATCH/DELETE` on the four base tables is denied for anon and
  authenticated clients.
- The four `*_visible` views are readable only within their projection.
- Viewer level-2 fields are `NULL`; linked viewer, scoped editor, global editor,
  and admin receive exactly their allowed fields.
- Direct old media public URLs return 400/403; valid signed URLs open, expire
  after one hour, and do not permit another path.
- Backup signed download URLs expire in ten minutes. Restore and reset create
  `admin_audit_log` rows without passwords, signed URLs, or backup contents.
- A failed restore leaves every table unchanged. Reset keeps admin profiles and
  Storage objects while removing non-admin content and Auth users.

Monitor API, Auth, and Storage errors for at least one normal usage cycle.

## 6. Rollback

If smoke fails, stop writes and use the reviewed rollback migration supplied by
the project owner. A temporary policy rollback re-opens the old privacy risk;
it is an incident mitigation, not a completion state. Do not delete migration
history or reset production. Preserve audit rows and the out-of-band dump, then
prepare a schema diff before retrying.

## Local verification

From `frontend/` on a machine with Docker/Podman:

```bash
pnpm install --frozen-lockfile
pnpm db:start
pnpm db:reset
pnpm lint
pnpm typecheck
pnpm test:unit --run
pnpm test:db
pnpm build
pnpm test:e2e
pnpm db:stop
```

The local reset and seed are deterministic fixtures only; they are never a
production deployment mechanism.
