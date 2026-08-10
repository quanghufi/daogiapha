import { readFile } from 'node:fs/promises';
import { describe, expect, it } from 'vitest';

const migrationPath = 'supabase/migrations/20260802000301_storage_documents_bucket.sql';

describe('documents storage bucket migration', () => {
  it('creates the private documents bucket idempotently', async () => {
    const sql = await readFile(migrationPath, 'utf8');

    expect(sql).toMatch(/INSERT\s+INTO\s+storage\.buckets/i);
    expect(sql).toMatch(/'documents'\s*,\s*'documents'\s*,\s*false/i);
    expect(sql).toMatch(/ON\s+CONFLICT\s*\(id\)\s+DO\s+UPDATE/i);
    expect(sql).toMatch(/SET\s+public\s*=\s*false/i);
  });
});
