import 'server-only';

import { createHash } from 'node:crypto';

import { STORAGE_BUCKET } from '@/lib/constants';
import { getStorageObjectPath } from '@/lib/supabase-storage';

const LIST_PAGE_SIZE = 1000;
const REMOVE_BATCH_SIZE = 100;

type StorageListEntry = {
  name: string;
  id?: string | null;
  metadata?: { size?: number | string | null } | null;
  size?: number | string | null;
  updated_at?: string | null;
  created_at?: string | null;
};

type StorageBucketClient = {
  list: (prefix?: string, options?: Record<string, unknown>) => Promise<{
    data: StorageListEntry[] | null;
    error: { message: string } | null;
  }>;
  remove: (paths: string[]) => Promise<{ error: { message: string } | null }>;
};

export interface MediaOrphanClient {
  from: (table: string) => {
    select: (columns: string) => Promise<{
      data: Record<string, unknown>[] | null;
      error: { message: string } | null;
    }>;
  };
  storage: { from: (bucket: string) => StorageBucketClient };
}

export interface MediaOrphanFile {
  bucket: typeof STORAGE_BUCKET;
  path: string;
  size: number;
  updated_at: string | null;
}

export interface MediaOrphanPreview {
  files: MediaOrphanFile[];
  total_files: number;
  total_bytes: number;
  fingerprint: string;
}

function asPath(value: unknown, bucket: string): string | null {
  if (typeof value !== 'string' || !value.trim()) return null;
  return getStorageObjectPath(value, bucket);
}

function fileSize(entry: StorageListEntry): number {
  const value = entry.metadata?.size ?? entry.size ?? 0;
  const parsed = typeof value === 'number' ? value : Number(value);
  return Number.isFinite(parsed) && parsed >= 0 ? parsed : 0;
}

function isFolder(entry: StorageListEntry): boolean {
  // Supabase Storage represents folders with a null id and no object
  // metadata. A test double may omit id; treating an entry with metadata as a
  // file keeps the service deterministic in either representation.
  return entry.id === null || (entry.id === undefined && entry.metadata == null && entry.size == null);
}

async function listAllFiles(bucket: StorageBucketClient, prefix = ''): Promise<MediaOrphanFile[]> {
  const files: MediaOrphanFile[] = [];
  const seen = new Set<string>();

  for (let offset = 0; ; offset += LIST_PAGE_SIZE) {
    const { data, error } = await bucket.list(prefix, { limit: LIST_PAGE_SIZE, offset });
    if (error) throw new Error(`Media listing failed: ${error.message}`);
    const entries = data ?? [];
    if (entries.length === 0) break;

    for (const entry of entries) {
      if (!entry.name || entry.name === '.' || entry.name === '..') continue;
      const path = prefix ? `${prefix}/${entry.name}` : entry.name;
      if (seen.has(path)) continue;
      seen.add(path);

      if (isFolder(entry)) {
        files.push(...await listAllFiles(bucket, path));
        continue;
      }

      files.push({
        bucket: STORAGE_BUCKET,
        path,
        size: fileSize(entry),
        updated_at: entry.updated_at ?? entry.created_at ?? null,
      });
    }

    if (entries.length < LIST_PAGE_SIZE) break;
  }

  return files;
}

function fingerprintFor(files: readonly MediaOrphanFile[]): string {
  const payload = files
    .slice()
    .sort((left, right) => left.path.localeCompare(right.path))
    .map((file) => `${file.bucket}\0${file.path}\0${file.size}\0${file.updated_at ?? ''}`)
    .join('\n');
  return createHash('sha256').update(payload, 'utf8').digest('hex');
}

async function referencedMediaPaths(client: MediaOrphanClient): Promise<Set<string>> {
  const [media, people, profiles] = await Promise.all([
    client.from('media').select('storage_path,url'),
    client.from('people').select('avatar_path,avatar_url'),
    client.from('profiles').select('avatar_path,avatar_url'),
  ]);
  for (const result of [media, people, profiles]) {
    if (result.error) throw new Error(`Media reference lookup failed: ${result.error.message}`);
  }

  const references = new Set<string>();
  for (const row of [...(media.data ?? []), ...(people.data ?? []), ...(profiles.data ?? [])]) {
    // Keep every valid representation. A stale path must not suppress a live
    // legacy URL (or vice versa), otherwise preview/delete could classify a
    // referenced object as an orphan.
    for (const value of [row.storage_path, row.avatar_path, row.url, row.avatar_url]) {
      const path = asPath(value, STORAGE_BUCKET);
      if (path) references.add(path);
    }
  }
  return references;
}

export async function previewMediaOrphans(client: MediaOrphanClient): Promise<MediaOrphanPreview> {
  const [files, references] = await Promise.all([
    listAllFiles(client.storage.from(STORAGE_BUCKET)),
    referencedMediaPaths(client),
  ]);
  const orphanFiles = files
    .filter((file) => !references.has(file.path))
    .sort((left, right) => left.path.localeCompare(right.path));

  return {
    files: orphanFiles,
    total_files: orphanFiles.length,
    total_bytes: orphanFiles.reduce((total, file) => total + file.size, 0),
    fingerprint: fingerprintFor(orphanFiles),
  };
}

export async function deleteMediaOrphans(
  client: MediaOrphanClient,
  fingerprint: string,
): Promise<{ files_deleted: number; bytes_deleted: number; fingerprint: string }> {
  const preview = await previewMediaOrphans(client);
  if (!/^[a-f0-9]{64}$/i.test(fingerprint) || fingerprint.toLowerCase() !== preview.fingerprint) {
    throw new Error('Orphan preview is stale; create a new preview before deleting');
  }

  const bucket = client.storage.from(STORAGE_BUCKET);
  for (let index = 0; index < preview.files.length; index += REMOVE_BATCH_SIZE) {
    const paths = preview.files.slice(index, index + REMOVE_BATCH_SIZE).map((file) => file.path);
    const { error } = await bucket.remove(paths);
    if (error) throw new Error(`Media orphan deletion failed: ${error.message}`);
  }

  return {
    files_deleted: preview.total_files,
    bytes_deleted: preview.total_bytes,
    fingerprint: preview.fingerprint,
  };
}
