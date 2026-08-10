import { createHash } from 'node:crypto';
import { z } from 'zod';

import type { BackupFileV2, BackupTable } from '@/types';

export const BACKUP_TABLES = [
  'people',
  'profiles',
  'families',
  'children',
  'contributions',
  'events',
  'media',
  'achievements',
  'fund_transactions',
  'scholarships',
  'clan_articles',
  'cau_duong_pools',
  'cau_duong_assignments',
  'clan_documents',
  'clan_settings',
] as const satisfies readonly BackupTable[];

const backupTableSet = new Set<string>(BACKUP_TABLES);
const backupRowSchema = z.record(z.string(), z.unknown());
const isoDateSchema = z.string().datetime({ offset: true });

const backupEnvelopeSchema = z.object({
  version: z.literal('2.0'),
  exported_at: isoDateSchema,
  included_tables: z.array(z.string()),
  counts: z.record(z.string(), z.number().int().nonnegative()),
  tables: z.record(z.string(), z.array(backupRowSchema)),
  checksum_sha256: z.string().regex(/^[a-f0-9]{64}$/),
});

export interface BackupTablesInput {
  exported_at?: string;
  tables: Partial<Record<BackupTable, Record<string, unknown>[]>>;
}

export interface NormalizedBackup {
  backup: BackupFileV2;
  partial: boolean;
  warnings: string[];
}

export type BackupPayloadWithoutChecksum = Omit<BackupFileV2, 'checksum_sha256'>;

/** Stable JSON used for checksums and audit-friendly deterministic exports. */
export function canonicalJson(value: unknown): string {
  if (value === null || typeof value !== 'object') return JSON.stringify(value);
  if (Array.isArray(value)) return `[${value.map(item => canonicalJson(item)).join(',')}]`;

  const object = value as Record<string, unknown>;
  return `{${Object.keys(object)
    .sort()
    .map(key => `${JSON.stringify(key)}:${canonicalJson(object[key])}`)
    .join(',')}}`;
}

export function checksumForBackup(payload: BackupPayloadWithoutChecksum): string {
  return createHash('sha256').update(canonicalJson(payload), 'utf8').digest('hex');
}

function emptyCounts(): Record<BackupTable, number> {
  return Object.fromEntries(BACKUP_TABLES.map(table => [table, 0])) as Record<BackupTable, number>;
}

function cleanTables(tables: BackupTablesInput['tables']): Partial<Record<BackupTable, Record<string, unknown>[]>> {
  const clean: Partial<Record<BackupTable, Record<string, unknown>[]>> = {};
  for (const [table, rows] of Object.entries(tables)) {
    if (!backupTableSet.has(table)) throw new Error(`Unknown backup table: ${table}`);
    if (!Array.isArray(rows) || rows.some(row => !row || typeof row !== 'object' || Array.isArray(row))) {
      throw new Error(`Invalid rows for backup table: ${table}`);
    }
    clean[table as BackupTable] = rows as Record<string, unknown>[];
  }
  return clean;
}

export async function buildBackupFileV2(input: BackupTablesInput): Promise<BackupFileV2> {
  const tables = cleanTables(input.tables);
  const included_tables = BACKUP_TABLES.filter(table => Object.prototype.hasOwnProperty.call(tables, table));
  const counts = emptyCounts();
  for (const table of included_tables) counts[table] = tables[table]?.length ?? 0;

  const payload: BackupPayloadWithoutChecksum = {
    version: '2.0',
    exported_at: input.exported_at ?? new Date().toISOString(),
    included_tables: [...included_tables],
    counts,
    tables,
  };

  return { ...payload, checksum_sha256: checksumForBackup(payload) };
}

function parseV2(data: unknown): BackupFileV2 {
  const parsed = backupEnvelopeSchema.parse(data);
  const included = parsed.included_tables as BackupTable[];
  if (included.length !== new Set(included).size || included.some(table => !backupTableSet.has(table))) {
    throw new Error('Backup included_tables contains an unknown or duplicate table');
  }

  const countKeys = Object.keys(parsed.counts);
  if (countKeys.some(table => !backupTableSet.has(table)) || countKeys.length !== BACKUP_TABLES.length) {
    throw new Error('Backup counts contains an unknown or missing table');
  }
  if (BACKUP_TABLES.some((table) => !included.includes(table) && parsed.counts[table] !== 0)) {
    throw new Error('Backup counts includes rows for a table not listed in included_tables');
  }

  const tables: Partial<Record<BackupTable, Record<string, unknown>[]>> = {};
  for (const [table, rows] of Object.entries(parsed.tables)) {
    if (!backupTableSet.has(table)) throw new Error(`Unknown backup table: ${table}`);
    if (!included.includes(table as BackupTable)) throw new Error(`Backup table ${table} is not listed in included_tables`);
    tables[table as BackupTable] = rows;
  }
  for (const table of included) {
    if (!Object.prototype.hasOwnProperty.call(tables, table)) {
      throw new Error(`Backup table ${table} is missing its rows`);
    }
    if (parsed.counts[table] !== tables[table as BackupTable]?.length) {
      throw new Error(`Backup count mismatch for table ${table}`);
    }
  }

  const payload: BackupPayloadWithoutChecksum = {
    version: '2.0',
    exported_at: parsed.exported_at,
    included_tables: included,
    counts: Object.assign(emptyCounts(), parsed.counts) as Record<BackupTable, number>,
    tables,
  };
  const expectedChecksum = checksumForBackup(payload);
  if (parsed.checksum_sha256 !== expectedChecksum) throw new Error('Backup checksum is invalid');
  return { ...payload, checksum_sha256: parsed.checksum_sha256 };
}

export function validateBackupFileV2(data: unknown): data is BackupFileV2 {
  parseV2(data);
  return true;
}

function parseV1(data: unknown): { exported_at: string; tables: Partial<Record<BackupTable, Record<string, unknown>[]>> } {
  if (!data || typeof data !== 'object') throw new Error('Backup payload must be an object');
  const value = data as Record<string, unknown>;
  if (typeof value.exported_at !== 'string' || !value.exported_at) throw new Error('Backup exported_at is missing');
  if (!value.tables || typeof value.tables !== 'object' || Array.isArray(value.tables)) {
    throw new Error('Backup tables are missing');
  }
  return { exported_at: value.exported_at, tables: cleanTables(value.tables as BackupTablesInput['tables']) };
}

export async function normalizeBackup(data: unknown): Promise<NormalizedBackup> {
  if (data && typeof data === 'object' && (data as Record<string, unknown>).version === '2.0') {
    const backup = parseV2(data);
    const missing = BACKUP_TABLES.filter(table => !backup.included_tables.includes(table));
    const profilesPreserved = backup.included_tables.includes('profiles');
    return {
      backup,
      partial: missing.length > 0 || profilesPreserved,
      warnings: [
        ...missing.map(table => `Bảng ${table} không có trong backup; dữ liệu hiện tại sẽ được giữ nguyên.`),
        ...(profilesPreserved ? ['Bảng profiles được bảo toàn; role/trạng thái tài khoản không được restore từ backup.'] : []),
      ],
    };
  }

  const v1 = parseV1(data);
  const backup = await buildBackupFileV2(v1);
  const missing = BACKUP_TABLES.filter(table => !backup.included_tables.includes(table));
  return {
    backup,
    partial: missing.length > 0,
    warnings: [
      'Backup v1 đã được chuẩn hóa sang v2.',
      ...missing.map(table => `Bảng ${table} không có trong backup v1; dữ liệu hiện tại sẽ được giữ nguyên.`),
    ],
  };
}

export function serializeBackup(backup: BackupFileV2): string {
  return `${canonicalJson(backup)}\n`;
}
