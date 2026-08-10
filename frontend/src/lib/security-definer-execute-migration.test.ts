import { readFile } from 'node:fs/promises';
import { describe, expect, it } from 'vitest';

const migrationPath = 'supabase/migrations/20260802000401_security_definer_execute.sql';
const viewHelperMigrationPath = 'supabase/migrations/20260802000402_security_view_helpers.sql';

describe('security definer execute migration', () => {
  it('revokes public execution and restores only anonymous storage helpers', async () => {
    const sql = await readFile(migrationPath, 'utf8');

    expect(sql).toMatch(/REVOKE\s+ALL\s+ON\s+FUNCTION[\s\S]+FROM\s+PUBLIC,\s*anon/i);
    expect(sql).toMatch(/GRANT\s+EXECUTE\s+ON\s+FUNCTION\s+public\.can_view_media_path\(text\)[\s\S]+TO\s+anon/i);
    expect(sql).toMatch(/GRANT\s+EXECUTE\s+ON\s+FUNCTION\s+public\.can_view_document_path\(text\)[\s\S]+TO\s+anon/i);
    expect(sql).toMatch(/GRANT\s+EXECUTE\s+ON\s+FUNCTION\s+public\.can_view_person_asset\(uuid\)[\s\S]+TO\s+anon/i);
  });

  it('restores only the anonymous view helpers required by privacy projections', async () => {
    const sql = await readFile(viewHelperMigrationPath, 'utf8');

    expect(sql).toMatch(/GRANT\s+EXECUTE\s+ON\s+FUNCTION\s+public\.is_active_member\(\)[\s\S]+TO\s+anon/i);
    expect(sql).toMatch(/GRANT\s+EXECUTE\s+ON\s+FUNCTION\s+public\.is_current_user_admin\(\)[\s\S]+TO\s+anon/i);
    expect(sql).toMatch(/GRANT\s+EXECUTE\s+ON\s+FUNCTION\s+public\.can_view_sensitive_person\(uuid\)[\s\S]+TO\s+anon/i);
  });
});
