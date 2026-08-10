/**
 * @project AncestorTree
 * @file src/hooks/use-people.ts
 * @description React Query hooks for people data
 * @version 1.0.0
 * @updated 2026-02-24
 */

'use client';

import { useQuery, useInfiniteQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import {
  getPeople,
  getPerson,
  createPerson,
  createChildPerson,
  createSpousePerson,
  updatePerson,
  deletePerson,
  searchPeople,
  getPeopleByGeneration,
  getStats,
  cascadeGenerationUpdate,
  getPeoplePage,
  type PeoplePageFilters,
} from '@/lib/supabase-data';
import type { CreatePersonInput, UpdatePersonInput } from '@/types';
import { STORAGE_BUCKET } from '@/lib/constants';
import { getStorageObjectPath, resolveStorageUrls } from '@/lib/supabase-storage';
import { SIGNED_URL_STALE_TIME_MS } from '@/hooks/use-storage-urls';

type PersonWithAvatar = {
  id: string;
  avatar_url?: string | null;
  avatar_path?: string | null;
};

async function resolvePersonAvatars<T extends PersonWithAvatar>(rows: T[]): Promise<T[]> {
  if (rows.length === 0) return rows;
  const references = rows.map((row) => {
    const raw = row.avatar_path ?? row.avatar_url ?? null;
    const path = getStorageObjectPath(raw, STORAGE_BUCKET);
    return {
      key: row.id,
      bucket: STORAGE_BUCKET,
      path,
      fallbackUrl: path ? null : row.avatar_url ?? null,
    };
  });
  const urls = await resolveStorageUrls(references);
  return rows.map((row) => ({
    ...row,
    avatar_url: urls[row.id] ?? row.avatar_url ?? null,
  }));
}

// Query keys
export const peopleKeys = {
  all: ['people'] as const,
  lists: () => [...peopleKeys.all, 'list'] as const,
  list: (filters: Record<string, unknown>) => [...peopleKeys.lists(), filters] as const,
  details: () => [...peopleKeys.all, 'detail'] as const,
  detail: (id: string) => [...peopleKeys.details(), id] as const,
  search: (query: string) => [...peopleKeys.all, 'search', query] as const,
  byGeneration: (gen: number) => [...peopleKeys.all, 'generation', gen] as const,
  stats: () => [...peopleKeys.all, 'stats'] as const,
};

// ─── Queries ──────────────────────────────────────────────────────────────────

export function usePeople() {
  return useQuery({
    queryKey: peopleKeys.lists(),
    queryFn: async () => resolvePersonAvatars(await getPeople()),
    staleTime: SIGNED_URL_STALE_TIME_MS,
    gcTime: SIGNED_URL_STALE_TIME_MS + 15 * 60 * 1000,
  });
}

/** Directory/listing query: database-filtered pages of at most 100 rows. */
export function usePeoplePage(filters: PeoplePageFilters = {}) {
  return useInfiniteQuery({
    queryKey: [...peopleKeys.lists(), 'cursor', filters] as const,
    queryFn: async ({ pageParam }) => {
      const page = await getPeoplePage(pageParam, 100, filters);
      return { ...page, items: await resolvePersonAvatars(page.items) };
    },
    initialPageParam: null as string | null,
    getNextPageParam: (lastPage) => lastPage.nextCursor ?? undefined,
    staleTime: SIGNED_URL_STALE_TIME_MS,
  });
}

export function usePerson(id: string | undefined) {
  return useQuery({
    queryKey: peopleKeys.detail(id!),
    queryFn: async () => {
      const person = await getPerson(id!);
      return person ? (await resolvePersonAvatars([person]))[0] : null;
    },
    enabled: !!id,
    staleTime: SIGNED_URL_STALE_TIME_MS,
    gcTime: SIGNED_URL_STALE_TIME_MS + 15 * 60 * 1000,
  });
}

export function useSearchPeople(query: string) {
  return useQuery({
    queryKey: peopleKeys.search(query),
    queryFn: async () => resolvePersonAvatars(await searchPeople(query)),
    enabled: query.length >= 2,
    staleTime: SIGNED_URL_STALE_TIME_MS,
  });
}

export function usePeopleByGeneration(generation: number) {
  return useQuery({
    queryKey: peopleKeys.byGeneration(generation),
    queryFn: async () => resolvePersonAvatars(await getPeopleByGeneration(generation)),
    staleTime: SIGNED_URL_STALE_TIME_MS,
  });
}

export function useStats() {
  return useQuery({
    queryKey: peopleKeys.stats(),
    queryFn: getStats,
  });
}

// ─── Mutations ────────────────────────────────────────────────────────────────

export function useCreatePerson() {
  const queryClient = useQueryClient();
  
  return useMutation({
    mutationFn: (input: CreatePersonInput) => createPerson(input),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: peopleKeys.all });
    },
  });
}

export function useCreateChildPerson() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({
      input,
      fatherId,
      motherId,
    }: {
      input: CreatePersonInput;
      fatherId: string | null;
      motherId: string | null;
    }) => createChildPerson(input, fatherId, motherId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: peopleKeys.all });
      queryClient.invalidateQueries({ queryKey: ['families'] });
      queryClient.invalidateQueries({ queryKey: ['tree'] });
    },
  });
}

export function useCreateSpousePerson() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({
      input,
      anchorPersonId,
    }: {
      input: CreatePersonInput;
      anchorPersonId: string;
    }) => createSpousePerson(input, anchorPersonId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: peopleKeys.all });
      queryClient.invalidateQueries({ queryKey: ['families'] });
      queryClient.invalidateQueries({ queryKey: ['tree'] });
    },
  });
}

export function useUpdatePerson() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: async ({ id, input, oldGeneration }: { id: string; input: UpdatePersonInput; oldGeneration?: number }) => {
      const updated = await updatePerson(id, input);
      // Cascade generation change to all descendants
      if (oldGeneration !== undefined && input.generation !== undefined && input.generation !== oldGeneration) {
        await cascadeGenerationUpdate(id, input.generation - oldGeneration);
      }
      return updated;
    },
    onSuccess: (_, { id }) => {
      queryClient.invalidateQueries({ queryKey: peopleKeys.detail(id) });
      queryClient.invalidateQueries({ queryKey: peopleKeys.lists() });
      queryClient.invalidateQueries({ queryKey: ['tree'] });
    },
  });
}

export function useDeletePerson() {
  const queryClient = useQueryClient();
  
  return useMutation({
    mutationFn: (id: string) => deletePerson(id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: peopleKeys.all });
    },
  });
}
