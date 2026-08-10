'use client';

import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import {
  getDocuments,
  getAllDocuments,
  getDocument,
  createDocument,
  updateDocument,
  archiveDocument,
  restoreDocument,
  deleteDocument,
} from '@/lib/supabase-data-documents';
import type { DocumentCategory, CreateClanDocumentInput, UpdateClanDocumentInput } from '@/types';
import { DOCUMENTS_BUCKET, getStorageObjectPath, resolveStorageUrls } from '@/lib/supabase-storage';
import { STORAGE_BUCKET } from '@/lib/constants';
import { SIGNED_URL_STALE_TIME_MS } from '@/hooks/use-storage-urls';

async function resolveDocumentUrls<T extends { id: string; file_url?: string | null; file_path?: string | null }>(documents: T[]): Promise<T[]> {
  if (documents.length === 0) return documents;
  const references = documents.map((document) => {
    const legacyMediaPath = document.file_url && /^[a-z][a-z\d+.-]*:\/\//i.test(document.file_url)
      ? getStorageObjectPath(document.file_url, STORAGE_BUCKET)
      : null;
    const bucket = legacyMediaPath ? STORAGE_BUCKET : DOCUMENTS_BUCKET;
    const raw = document.file_path ?? legacyMediaPath ?? document.file_url ?? null;
    const path = getStorageObjectPath(raw, bucket);
    return {
      key: document.id,
      bucket,
      path,
      fallbackUrl: path ? null : document.file_url ?? null,
    };
  });
  const urls = await resolveStorageUrls(references);
  return documents.map((document) => ({
    ...document,
    file_url: urls[document.id] ?? document.file_url ?? null,
  }));
}

export const documentKeys = {
  all: ['documents'] as const,
  lists: () => [...documentKeys.all, 'list'] as const,
  list: (category?: DocumentCategory) => [...documentKeys.lists(), { category }] as const,
  adminList: (category?: DocumentCategory) => [...documentKeys.all, 'admin', { category }] as const,
  details: () => [...documentKeys.all, 'detail'] as const,
  detail: (id: string) => [...documentKeys.details(), id] as const,
};

export function useDocuments(category?: DocumentCategory) {
  return useQuery({
    queryKey: documentKeys.list(category),
    queryFn: async () => resolveDocumentUrls(await getDocuments(category)),
    staleTime: SIGNED_URL_STALE_TIME_MS,
    gcTime: SIGNED_URL_STALE_TIME_MS + 15 * 60 * 1000,
  });
}

export function useAllDocuments(category?: DocumentCategory) {
  return useQuery({
    queryKey: documentKeys.adminList(category),
    queryFn: async () => resolveDocumentUrls(await getAllDocuments(category)),
    staleTime: SIGNED_URL_STALE_TIME_MS,
    gcTime: SIGNED_URL_STALE_TIME_MS + 15 * 60 * 1000,
  });
}

export function useDocument(id: string | undefined) {
  return useQuery({
    queryKey: documentKeys.detail(id!),
    queryFn: async () => {
      const document = await getDocument(id!);
      return document ? (await resolveDocumentUrls([document]))[0] : null;
    },
    enabled: !!id,
    staleTime: SIGNED_URL_STALE_TIME_MS,
    gcTime: SIGNED_URL_STALE_TIME_MS + 15 * 60 * 1000,
  });
}

export function useCreateDocument() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (input: CreateClanDocumentInput) => createDocument(input),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: documentKeys.all });
    },
  });
}

export function useUpdateDocument() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({ id, input }: { id: string; input: UpdateClanDocumentInput }) =>
      updateDocument(id, input),
    onSuccess: (_, { id }) => {
      queryClient.invalidateQueries({ queryKey: documentKeys.detail(id) });
      queryClient.invalidateQueries({ queryKey: documentKeys.lists() });
    },
  });
}

export function useArchiveDocument() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (id: string) => archiveDocument(id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: documentKeys.all });
    },
  });
}

export function useRestoreDocument() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (id: string) => restoreDocument(id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: documentKeys.all });
    },
  });
}

export function useDeleteDocument() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: (id: string) => deleteDocument(id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: documentKeys.all });
    },
  });
}
