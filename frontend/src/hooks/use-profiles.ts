/**
 * @project AncestorTree
 * @file src/hooks/use-profiles.ts
 * @description React Query hooks for user profiles
 * @version 1.0.0
 * @updated 2026-02-24
 */

'use client';

import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import {
  getProfiles,
  getProfile,
  updateOwnProfile,
  updateUserRole,
  updateLinkedPerson,
  updateEditRootPerson,
  verifyUser,
  suspendUser,
  unsuspendUser,
  deleteUserAccount,
  getUnverifiedUsers,
} from '@/lib/supabase-data';
import type { UserRole, UpdateOwnProfileInput } from '@/types';

// Query keys
export const profileKeys = {
  all: ['profiles'] as const,
  lists: () => [...profileKeys.all, 'list'] as const,
  unverified: () => [...profileKeys.all, 'unverified'] as const,
  details: () => [...profileKeys.all, 'detail'] as const,
  detail: (id: string) => [...profileKeys.details(), id] as const,
};

// ─── Queries ──────────────────────────────────────────────────────────────────

export function useProfiles() {
  return useQuery({
    queryKey: profileKeys.lists(),
    queryFn: getProfiles,
  });
}

export function useProfile(userId: string | undefined) {
  return useQuery({
    queryKey: profileKeys.detail(userId!),
    queryFn: () => getProfile(userId!),
    enabled: !!userId,
  });
}

// ─── Mutations ────────────────────────────────────────────────────────────────

export function useUpdateProfile() {
  const queryClient = useQueryClient();
  
  return useMutation({
    mutationFn: ({ input }: { userId?: string; input: UpdateOwnProfileInput }) =>
      updateOwnProfile(input),
    onSuccess: (_, { userId }) => {
      queryClient.invalidateQueries({ queryKey: profileKeys.all });
      if (userId) queryClient.invalidateQueries({ queryKey: profileKeys.detail(userId) });
    },
  });
}

export function useUpdateUserRole() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({ userId, role }: { userId: string; role: UserRole }) =>
      updateUserRole(userId, role),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: profileKeys.all });
    },
  });
}

// FR-507: link a user to a person in the family tree
export function useUpdateLinkedPerson() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({ userId, personId }: { userId: string; personId: string | null }) =>
      updateLinkedPerson(userId, personId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: profileKeys.all });
    },
  });
}

// FR-508: set the subtree edit boundary for a branch editor
export function useUpdateEditRootPerson() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({ userId, personId }: { userId: string; personId: string | null }) =>
      updateEditRootPerson(userId, personId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: profileKeys.all });
    },
  });
}

// ─── Sprint 8: Verification & Suspension ─────────────────────────────────────

export function useUnverifiedUsers(enabled = true) {
  return useQuery({
    queryKey: profileKeys.unverified(),
    queryFn: getUnverifiedUsers,
    enabled,
  });
}

export function useVerifyUser() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({ profileId, verifiedByProfileId }: { profileId: string; verifiedByProfileId: string }) =>
      verifyUser(profileId, verifiedByProfileId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: profileKeys.all });
    },
  });
}

export function useSuspendUser() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({ profileId, reason }: { profileId: string; reason: string }) =>
      suspendUser(profileId, reason),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: profileKeys.all });
    },
  });
}

export function useUnsuspendUser() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({ profileId }: { profileId: string }) =>
      unsuspendUser(profileId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: profileKeys.all });
    },
  });
}

export function useDeleteUser() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: ({ userId }: { userId: string }) =>
      deleteUserAccount(userId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: profileKeys.all });
    },
  });
}
