import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';

const migration = readFileSync(resolve(process.cwd(), 'supabase/migrations/202608020004_admin_safety.sql'), 'utf8');
const expandMigration = readFileSync(resolve(process.cwd(), 'supabase/migrations/202608020001_security_expand.sql'), 'utf8');
const lockdownMigration = readFileSync(resolve(process.cwd(), 'supabase/migrations/202608020002_security_lockdown.sql'), 'utf8');

describe('admin data safety migration contract', () => {
  it('implements restore and reset as definer RPCs with a transaction lock', () => {
    expect(migration).toMatch(/CREATE OR REPLACE FUNCTION public\.admin_restore_backup/i);
    expect(migration).toMatch(/CREATE OR REPLACE FUNCTION public\.admin_reset_all_data/i);
    expect(migration).toMatch(/pg_advisory_xact_lock/i);
    expect(migration).toMatch(/EXCEPTION WHEN OTHERS/i);
    expect(migration).toMatch(/jsonb_object_keys\(backup\)/i);
    expect(migration).toMatch(/information_schema\.columns/i);
  });

  it('deletes non-admin auth users during reset but never deletes media files or rows', () => {
    expect(migration).toMatch(/DELETE FROM auth\.users/i);
    expect(migration).toMatch(/role\s*=\s*'admin'/i);
    expect(migration).not.toMatch(/DELETE FROM public\.media/i);
    expect(migration).not.toMatch(/storage\.objects[^\n]*DELETE/i);
  });

  it('allows only the authenticated role to execute the admin RPCs', () => {
    expect(migration).toMatch(/REVOKE ALL ON FUNCTION public\.admin_restore_backup[\s\S]*?FROM PUBLIC/i);
    expect(migration).toMatch(/GRANT EXECUTE ON FUNCTION public\.admin_restore_backup[\s\S]*?TO authenticated/i);
    expect(migration).toMatch(/REVOKE ALL ON FUNCTION public\.admin_reset_all_data[\s\S]*?FROM PUBLIC/i);
    expect(migration).toMatch(/GRANT EXECUTE ON FUNCTION public\.admin_reset_all_data[\s\S]*?TO authenticated/i);
  });

  it('fails closed during the expand-to-admin-safety rollout window', () => {
    expect(expandMigration).toMatch(/admin safety migration pending; apply 202608020004_admin_safety\.sql/i);
    expect(expandMigration).not.toMatch(/RETURN jsonb_build_object\('status',\s*'validated'/i);
  });

  it('restores media metadata and keeps contribution writes RPC-only', () => {
    expect(migration).toMatch(/ON CONFLICT \(id\) DO UPDATE SET[\s\S]*person_id = EXCLUDED\.person_id/i);
    expect(lockdownMigration).toMatch(/REVOKE INSERT, UPDATE, DELETE ON TABLE public\.contributions FROM anon, authenticated/i);
    expect(expandMigration).toMatch(/contributions_target_person_fkey[\s\S]*ON DELETE SET NULL/i);
  });
});
