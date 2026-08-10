# Legacy SQL archive

These files preserve the complete pre-canonical SQL history as it existed before the reproducible Supabase harness was introduced. They are retained for audit and comparison only.

They are no longer canonical migrations. Do not run them after, before, or alongside the ordered files in `../migrations/`; doing so can duplicate schema objects and policies.

Canonical mapping:

- `full-migration.sql` → `../migrations/20260224000000_baseline.sql`
- `sprint8-migration.sql` → `../migrations/20260301000000_sprint8.sql`
- `signup-hotfix.sql` → `../migrations/20260301000001_signup_hotfix.sql`
- `guest-viewer-access-migration.sql`, `clan-settings-public-read-migration.sql`, then `update-storage-bucket.sql` → `../migrations/20260302000000_guest_access.sql`

All other files remain here because their history was already incorporated into `full-migration.sql` or represents a one-off historical data repair.
