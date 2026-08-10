import { describe, expect, it } from 'vitest';

import {
  BACKUP_TABLES,
  buildBackupFileV2,
  canonicalJson,
  normalizeBackup,
  validateBackupFileV2,
} from '@/lib/backup-format';

describe('backup format v2', () => {
  it('builds a deterministic checksum and counts every exported table', async () => {
    const backup = await buildBackupFileV2({
      exported_at: '2026-08-10T00:00:00.000Z',
      tables: {
        people: [{ id: 'p1', display_name: 'Ancestor' }],
        clan_settings: [{ key: 'clan_name', value: 'Đặng' }],
      },
    });

    expect(backup.version).toBe('2.0');
    expect(backup.included_tables).toEqual(['people', 'clan_settings']);
    expect(backup.counts.people).toBe(1);
    expect(backup.counts.clan_settings).toBe(1);
    expect(backup.checksum_sha256).toMatch(/^[a-f0-9]{64}$/);
    expect(validateBackupFileV2(backup)).toBe(true);
  });

  it('canonicalizes object keys without changing array order', () => {
    expect(canonicalJson({ b: 1, a: { d: 2, c: 3 }, rows: [{ z: 1, y: 2 }] })).toBe(
      '{"a":{"c":3,"d":2},"b":1,"rows":[{"y":2,"z":1}]}',
    );
  });

  it('normalizes v1 and warns that tables absent from v1 are preserved', async () => {
    const normalized = await normalizeBackup({
      version: '1.0',
      exported_at: '2026-08-09T00:00:00.000Z',
      tables: { people: [{ id: 'p1' }] },
    });

    expect(normalized.backup.version).toBe('2.0');
    expect(normalized.backup.included_tables).toEqual(['people']);
    expect(normalized.backup.counts.people).toBe(1);
    expect(normalized.partial).toBe(true);
    expect(normalized.warnings).toEqual(
      expect.arrayContaining([
        expect.stringContaining('clan_documents'),
        expect.stringContaining('clan_settings'),
      ]),
    );
    expect(BACKUP_TABLES).toContain('media');
  });

  it('rejects a tampered checksum', async () => {
    const backup = await buildBackupFileV2({ tables: { people: [{ id: 'original' }] } });
    const tampered = { ...backup, tables: { ...backup.tables, people: [{ id: 'tampered' }] } };

    expect(() => validateBackupFileV2(tampered)).toThrow(/checksum/i);
  });

  it('warns when protected profiles are present but intentionally not restored', async () => {
    const backup = await buildBackupFileV2({
      tables: {
        profiles: [{ id: 'profile-1', role: 'admin' }],
        people: [],
      },
    });
    const normalized = await normalizeBackup(backup);

    expect(normalized.partial).toBe(true);
    expect(normalized.warnings).toEqual(
      expect.arrayContaining([expect.stringContaining('profiles')]),
    );
  });
});
