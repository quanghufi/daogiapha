/**
 * Database-backed person capabilities. The database is the authorization
 * boundary; this hook never derives permissions from the client profile.
 */

'use client';

import { useQuery } from '@tanstack/react-query';
import { useAuth } from '@/components/auth/auth-provider';
import { getPersonCapabilities } from '@/lib/supabase-data';
import type { PersonCapabilities } from '@/types';

export const NO_PERSON_CAPABILITIES: PersonCapabilities = {
  canViewSensitive: false,
  canSuggest: false,
  canEdit: false,
  canDelete: false,
};

export function usePersonCapabilities(personId: string | undefined) {
  const { user } = useAuth();
  const query = useQuery({
    queryKey: ['person-capabilities', user?.id ?? 'anonymous', personId],
    queryFn: () => getPersonCapabilities(personId!),
    enabled: Boolean(user && personId),
  });

  return {
    ...query,
    data: query.isError ? NO_PERSON_CAPABILITIES : query.data ?? NO_PERSON_CAPABILITIES,
  };
}
