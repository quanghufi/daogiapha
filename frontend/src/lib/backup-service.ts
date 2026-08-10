import 'server-only';

import { randomUUID } from 'node:crypto';

import {
  buildBackupFileV2,
  normalizeBackup,
  serializeBackup,
  type NormalizedBackup,
} from '@/lib/backup-format';
import { scopedBackupPath, validateAdminObjectPath } from '@/lib/admin-auth';
import { BACKUP_TABLES } from '@/lib/backup-format';
import type { BackupFileV2, BackupTable } from '@/types';

const BACKUPS_BUCKET = 'backups';
const SIGNED_DOWNLOAD_TTL_SECONDS = 10 * 60;
const BACKUP_RETENTION_MS = 24 * 60 * 60 * 1000;

type StorageFile = { name: string; created_at?: string | null; updated_at?: string | null };
type StorageBucket = {
  upload: (path: string, body: Blob | ArrayBuffer | Uint8Array, options?: Record<string, unknown>) => Promise<{ error: { message: string } | null }>;
  createSignedUrl: (path: string, expiresIn: number) => Promise<{ data: { signedUrl: string } | null; error: { message: string } | null }>;
  createSignedUploadUrl: (path: string, options?: Record<string, unknown>) => Promise<{ data: { signedUrl: string; path: string; token: string } | null; error: { message: string } | null }>;
  download: (path: string) => Promise<{ data: Blob | null; error: { message: string } | null }>;
  remove: (paths: string[]) => Promise<{ data?: unknown; error: { message: string } | null }>;
  list: (prefix?: string, options?: Record<string, unknown>) => Promise<{ data: StorageFile[] | null; error: { message: string } | null }>;
};

export interface BackupServiceClient {
  from: (table: string) => {
    select: (columns?: string) => Promise<{ data: Record<string, unknown>[] | null; error: { message: string } | null }>;
  };
  storage: { from: (bucket: string) => StorageBucket };
  rpc: (fn: string, args?: Record<string, unknown>) => Promise<{ data: unknown; error: { message: string; code?: string } | null }>;
}

export interface BackupDownloadMetadata {
  objectPath: string;
  signedUrl: string;
  expiresIn: number;
  version: BackupFileV2['version'];
  exported_at: string;
  included_tables: BackupTable[];
  counts: BackupFileV2['counts'];
  checksum_sha256: string;
}

function storageError(error: { message: string } | null, operation: string): never | void {
  if (error) throw new Error(`${operation}: ${error.message}`);
}

export async function exportBackupToPrivateBucket(
  client: BackupServiceClient,
  adminId: string,
  exportedAt = new Date().toISOString(),
): Promise<BackupDownloadMetadata> {
  const tables: Partial<Record<BackupTable, Record<string, unknown>[]>> = {};
  for (const table of BACKUP_TABLES) {
    const { data, error } = await client.from(table).select('*');
    if (error) throw new Error(`Backup table ${table} could not be read: ${error.message}`);
    tables[table] = data ?? [];
  }

  const backup = await buildBackupFileV2({ exported_at: exportedAt, tables });
  const objectPath = scopedBackupPath(adminId, `${exportedAt.replace(/[:.]/g, '-')}-${randomUUID()}.json`);
  const bucket = client.storage.from(BACKUPS_BUCKET);
  const { error: uploadError } = await bucket.upload(objectPath, new Blob([serializeBackup(backup)]), {
    contentType: 'application/json',
    upsert: false,
  });
  storageError(uploadError, 'Backup upload failed');

  const { data: signed, error: signedError } = await bucket.createSignedUrl(objectPath, SIGNED_DOWNLOAD_TTL_SECONDS);
  storageError(signedError, 'Backup signed URL failed');
  if (!signed?.signedUrl) throw new Error('Backup signed URL was not returned');

  await cleanupExpiredBackupFiles(client, adminId);
  return {
    objectPath,
    signedUrl: signed.signedUrl,
    expiresIn: SIGNED_DOWNLOAD_TTL_SECONDS,
    version: backup.version,
    exported_at: backup.exported_at,
    included_tables: backup.included_tables,
    counts: backup.counts,
    checksum_sha256: backup.checksum_sha256,
  };
}

export async function createBackupUploadUrl(client: BackupServiceClient, adminId: string) {
  const objectPath = scopedBackupPath(adminId, `incoming-${randomUUID()}.json`);
  const { data, error } = await client.storage.from(BACKUPS_BUCKET).createSignedUploadUrl(objectPath, { upsert: false });
  storageError(error, 'Backup upload URL failed');
  if (!data) throw new Error('Backup upload URL was not returned');
  return { objectPath: data.path || objectPath, signedUrl: data.signedUrl, token: data.token, expiresIn: 10 * 60 };
}

export async function cleanupExpiredBackupFiles(client: BackupServiceClient, adminId: string, now = Date.now()): Promise<number> {
  const bucket = client.storage.from(BACKUPS_BUCKET);
  const { data, error } = await bucket.list(adminId, { limit: 1000, sortBy: { column: 'created_at', order: 'asc' } });
  storageError(error, 'Backup cleanup listing failed');
  const stale = (data ?? [])
    .filter(file => {
      const created = Date.parse(file.created_at ?? file.updated_at ?? '');
      return Number.isFinite(created) && now - created > BACKUP_RETENTION_MS;
    })
    .map(file => `${adminId}/${file.name}`);
  if (stale.length === 0) return 0;
  const { error: removeError } = await bucket.remove(stale);
  storageError(removeError, 'Backup cleanup failed');
  return stale.length;
}

async function blobText(data: Blob): Promise<string> {
  return typeof data.text === 'function' ? data.text() : new TextDecoder().decode(await data.arrayBuffer());
}

export async function restoreBackupObject(
  client: BackupServiceClient,
  input: { adminId: string; objectPath: string },
): Promise<{ result: unknown; partial: boolean; warnings: string[]; backup: BackupFileV2 }> {
  if (!validateAdminObjectPath(input.objectPath, input.adminId)) {
    throw new Error('Backup object path is outside the authenticated admin scope');
  }

  const bucket = client.storage.from(BACKUPS_BUCKET);
  try {
    const { data, error } = await bucket.download(input.objectPath);
    storageError(error, 'Backup download failed');
    if (!data) throw new Error('Backup download returned no file');
    const normalized: NormalizedBackup = await normalizeBackup(JSON.parse(await blobText(data)));
    const replaceTables = normalized.backup.included_tables.filter(table => table !== 'profiles');
    const { data: result, error: restoreError } = await client.rpc('admin_restore_backup', {
      backup: normalized.backup,
      replace_tables: replaceTables,
    });
    if (restoreError) {
      const failure = new Error(`Backup restore failed: ${restoreError.message}`) as Error & { code?: string };
      failure.code = restoreError.code;
      throw failure;
    }
    return {
      result,
      partial: normalized.partial,
      warnings: normalized.warnings,
      backup: normalized.backup,
    };
  } finally {
    // The object is a one-shot upload. Best-effort removal also covers parse,
    // checksum, and download failures so temporary backup files do not become
    // an unbounded private archive.
    await bucket.remove([input.objectPath]).catch(() => undefined);
  }
}

export async function resetAllData(client: BackupServiceClient): Promise<unknown> {
  const { data, error } = await client.rpc('admin_reset_all_data');
  if (error) {
    const failure = new Error(`Data reset failed: ${error.message}`) as Error & { code?: string };
    failure.code = error.code;
    throw failure;
  }
  return data;
}
