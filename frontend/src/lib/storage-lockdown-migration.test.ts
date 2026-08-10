import { readFile } from 'node:fs/promises';
import { describe, expect, it } from 'vitest';

const migrationPath = 'supabase/migrations/202608020003_storage_lockdown.sql';

describe('storage lockdown migration', () => {
  it('privatizes media/documents and gates reads through path capability helpers', async () => {
    const sql = await readFile(migrationPath, 'utf8');

    expect(sql).toMatch(/UPDATE\s+storage\.buckets[\s\S]+SET\s+public\s*=\s*false[\s\S]+WHERE\s+id\s*=\s*'media'/i);
    expect(sql).toMatch(/WHERE\s+id\s*=\s*'documents'/i);
    expect(sql).toMatch(/CREATE\s+OR\s+REPLACE\s+FUNCTION\s+public\.can_view_media_path/i);
    expect(sql).toMatch(/CREATE\s+POLICY[\s\S]+bucket_id\s*=\s*'media'[\s\S]+can_view_media_path/i);
    expect(sql).toMatch(/CREATE\s+POLICY[\s\S]+bucket_id\s*=\s*'documents'[\s\S]+can_view_document_path/i);
    expect(sql).toMatch(/can_manage_document_path[\s\S]+\^documents\/\[\^\/\]\+\$/i);
    expect(sql).not.toMatch(/Anyone can view media/i);
  });

  it('keeps legacy document objects uploaded in the media bucket addressable', async () => {
    const expandSql = await readFile('supabase/migrations/202608020001_security_expand.sql', 'utf8');
    expect(expandSql).toMatch(/clan_documents[\s\S]+storage\/v1\/object\/public\/media[\s\S]+file_path/i);
  });
});
