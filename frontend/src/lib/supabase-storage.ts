/**
 * Supabase Storage helpers.
 *
 * Storage objects are addressed by bucket + object path.  Public URLs are
 * accepted only as a backwards-compatible input; new uploads never expose a
 * public URL and callers resolve protected objects through signed URLs.
 */

import { supabase } from './supabase';
import {
  ALLOWED_DOCUMENT_TYPES,
  ALLOWED_IMAGE_TYPES,
  MAX_DOCUMENT_UPLOAD_SIZE_BYTES,
  MAX_UPLOAD_SIZE_BYTES,
  STORAGE_BUCKET,
} from '@/lib/constants';

export const DOCUMENTS_BUCKET = 'documents';
export const SIGNED_URL_EXPIRES_IN_SECONDS = 60 * 60;

export class StorageError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'StorageError';
  }
}

export interface StorageUrlReference {
  /** Stable key used to associate the resolved URL with a row/component. */
  key: string;
  bucket: string;
  /** Object path, or a legacy public URL that can be normalized to a path. */
  path?: string | null;
  /** URL outside Supabase Storage; it remains a safe fallback. */
  fallbackUrl?: string | null;
}

/**
 * Return the object path when `value` is a path or a Supabase Storage URL for
 * `bucket`.  External URLs are intentionally returned as null so callers can
 * retain them as an explicit fallback instead of trying to sign them.
 */
export function getStorageObjectPath(
  value: string | null | undefined,
  bucket: string,
): string | null {
  if (!value) return null;
  const trimmed = value.trim();
  if (!trimmed) return null;

  if (/^[a-z][a-z\d+.-]*:\/\//i.test(trimmed)) {
    try {
      const url = new URL(trimmed);
      const markerPattern = new RegExp(
        `/storage/v1/object/(?:public|sign|authenticated)/${escapeRegExp(bucket)}/(.+)$`,
      );
      const match = url.pathname.match(markerPattern);
      return match?.[1] ? decodeURIComponent(match[1]) : null;
    } catch {
      return null;
    }
  }

  // Object paths must be relative and may not contain a URL scheme or a
  // leading slash.  Keep the path encoded exactly as Storage expects it.
  if (trimmed.startsWith('/') || trimmed.includes('://')) return null;
  return trimmed;
}

function escapeRegExp(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function normalizeReference(reference: StorageUrlReference): {
  path: string | null;
  fallbackUrl: string | null;
} {
  const rawPath = reference.path ?? null;
  const path = getStorageObjectPath(rawPath, reference.bucket);
  const fallbackUrl = reference.fallbackUrl ?? (path ? null : rawPath);
  return { path, fallbackUrl };
}

/**
 * Batch-create signed URLs, grouped by bucket.  The result is intentionally a
 * plain object so it can be returned directly from a React Query queryFn and
 * cached by a stable key in the caller.
 */
export async function resolveStorageUrls(
  references: readonly StorageUrlReference[],
  expiresIn = SIGNED_URL_EXPIRES_IN_SECONDS,
): Promise<Record<string, string | null>> {
  const result: Record<string, string | null> = {};
  const groups = new Map<string, Map<string, string[]>>();
  const normalized = references.map((reference) => {
    const value = normalizeReference(reference);
    result[reference.key] = value.path ? null : value.fallbackUrl;

    if (value.path) {
      const bucketPaths = groups.get(reference.bucket) ?? new Map<string, string[]>();
      const keys = bucketPaths.get(value.path) ?? [];
      keys.push(reference.key);
      bucketPaths.set(value.path, keys);
      groups.set(reference.bucket, bucketPaths);
    }

    return { reference, ...value };
  });

  for (const [bucket, paths] of groups) {
    const objectPaths = [...paths.keys()];
    const { data, error } = await supabase.storage
      .from(bucket)
      .createSignedUrls(objectPaths, expiresIn);

    if (error) {
      const hasFallbackForEveryPath = normalized
        .filter((entry) => entry.reference.bucket === bucket && entry.path)
        .every((entry) => Boolean(entry.fallbackUrl));
      if (hasFallbackForEveryPath) {
        for (const entry of normalized) {
          if (entry.reference.bucket === bucket && entry.path) {
            result[entry.reference.key] = entry.fallbackUrl ?? null;
          }
        }
        continue;
      }
      throw new StorageError(`Không thể tạo signed URL: ${error.message}`);
    }

    const signedByPath = new Map(
      (data ?? []).map((item) => [item.path, item.signedUrl]),
    );
    for (const [path, keys] of paths) {
      const signedUrl = signedByPath.get(path);
      for (const key of keys) {
        const entry = normalized.find((candidate) => candidate.reference.key === key);
        result[key] = signedUrl ?? entry?.fallbackUrl ?? null;
      }
    }
  }

  return result;
}

export async function resolveStorageUrl(
  reference: Omit<StorageUrlReference, 'key'>,
  expiresIn = SIGNED_URL_EXPIRES_IN_SECONDS,
): Promise<string | null> {
  const resolved = await resolveStorageUrls([{ ...reference, key: 'value' }], expiresIn);
  return resolved.value ?? null;
}

function safeExtension(file: File, allowedTypes: readonly string[]): string {
  const extensionByType: Record<string, string> = {
    'image/jpeg': 'jpg',
    'image/png': 'png',
    'image/webp': 'webp',
    'image/gif': 'gif',
    'application/pdf': 'pdf',
  };
  if (extensionByType[file.type] && allowedTypes.includes(file.type)) {
    return extensionByType[file.type];
  }
  throw new StorageError('Định dạng tệp không hợp lệ.');
}

function safeOwnerSegment(ownerId: string): string {
  if (!/^(?:profile-)?[A-Za-z0-9_-]+$/.test(ownerId)) {
    throw new StorageError('Định danh thư mục không hợp lệ.');
  }
  return ownerId;
}

/** Upload a genealogy image and return its object path (never a public URL). */
export async function uploadFile(file: File, personId: string): Promise<string> {
  if (file.size > MAX_UPLOAD_SIZE_BYTES) {
    throw new StorageError('File quá lớn. Tối đa 5MB.');
  }

  if (!ALLOWED_IMAGE_TYPES.includes(file.type)) {
    throw new StorageError('Định dạng không hỗ trợ. Chấp nhận: JPEG, PNG, WebP, GIF.');
  }

  const owner = safeOwnerSegment(personId);
  const ext = safeExtension(file, ALLOWED_IMAGE_TYPES);
  const path = `people/${owner}/${Date.now()}.${ext}`;

  const { error } = await supabase.storage
    .from(STORAGE_BUCKET)
    .upload(path, file, {
      cacheControl: '3600',
      upsert: false,
    });

  if (error) throw new StorageError(error.message);
  return path;
}

/** Upload a clan document and return its object path (never a public URL). */
export async function uploadDocumentFile(file: File): Promise<string> {
  if (file.size > MAX_DOCUMENT_UPLOAD_SIZE_BYTES) {
    throw new StorageError('File quá lớn. Tối đa 100MB.');
  }
  if (!ALLOWED_DOCUMENT_TYPES.includes(file.type)) {
    throw new StorageError('Định dạng không hỗ trợ.');
  }

  const ext = safeExtension(file, ALLOWED_DOCUMENT_TYPES);
  const path = `documents/${Date.now()}.${ext}`;
  const { error } = await supabase.storage
    .from(DOCUMENTS_BUCKET)
    .upload(path, file, { cacheControl: '3600', upsert: false });
  if (error) throw new StorageError(error.message);
  return path;
}

/** Delete a path or a legacy Supabase public URL; external URLs are ignored. */
export async function deleteFile(pathOrUrl: string, bucket = STORAGE_BUCKET): Promise<void> {
  const path = getStorageObjectPath(pathOrUrl, bucket);
  if (!path) return;

  const { error } = await supabase.storage.from(bucket).remove([path]);
  if (error) throw new StorageError(error.message);
}
