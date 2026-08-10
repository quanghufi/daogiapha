'use client';

import { useQuery } from '@tanstack/react-query';
import {
  resolveStorageUrls,
  SIGNED_URL_EXPIRES_IN_SECONDS,
  type StorageUrlReference,
} from '@/lib/supabase-storage';

export const SIGNED_URL_STALE_TIME_MS = 45 * 60 * 1000;

export function storageUrlQueryKey(
  references: readonly StorageUrlReference[],
): readonly unknown[] {
  const identity = references
    .map((reference) => ({
      key: reference.key,
      bucket: reference.bucket,
      path: reference.path ?? null,
      fallbackUrl: reference.fallbackUrl ?? null,
    }))
    .sort((a, b) => a.key.localeCompare(b.key));
  return ['storage-urls', identity] as const;
}

export function useSignedStorageUrls(
  references: readonly StorageUrlReference[],
  enabled = true,
) {
  return useQuery({
    queryKey: storageUrlQueryKey(references),
    queryFn: () => resolveStorageUrls(references, SIGNED_URL_EXPIRES_IN_SECONDS),
    enabled: enabled && references.length > 0,
    staleTime: SIGNED_URL_STALE_TIME_MS,
    gcTime: SIGNED_URL_STALE_TIME_MS + 15 * 60 * 1000,
    retry: 1,
  });
}
