import { readFile } from 'node:fs/promises';
import { describe, expect, it } from 'vitest';

const migrationPath = 'supabase/migrations/20260802000201_security_projection_grants.sql';

describe('security projection grant migration', () => {
  it('removes inherited write grants before restoring read-only access', async () => {
    const sql = await readFile(migrationPath, 'utf8');

    const revokePosition = sql.indexOf('REVOKE ALL ON TABLE public.people_visible');
    const grantPosition = sql.indexOf('GRANT SELECT ON TABLE public.people_visible');

    expect(revokePosition).toBeGreaterThan(-1);
    expect(grantPosition).toBeGreaterThan(revokePosition);
    expect(sql).toMatch(/FROM anon, authenticated/i);
    expect(sql).toMatch(/FROM PUBLIC/i);
  });
});
