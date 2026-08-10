import type { ReactNode } from 'react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { renderHook, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { getPersonCapabilities } from '@/lib/supabase-data';
import { usePersonCapabilities } from './use-person-capabilities';

const authState = vi.hoisted(() => ({
  user: { id: 'user-1' } as { id: string } | null,
}));

vi.mock('@/components/auth/auth-provider', () => ({
  useAuth: () => authState,
}));

vi.mock('@/lib/supabase-data', () => ({
  checkPersonInSubtree: vi.fn(),
  getPersonCapabilities: vi.fn(),
}));

const failClosedCapabilities = {
  canViewSensitive: false,
  canSuggest: false,
  canEdit: false,
  canDelete: false,
};

function createWrapper() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });

  return function Wrapper({ children }: { children: ReactNode }) {
    return <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>;
  };
}

describe('usePersonCapabilities', () => {
  beforeEach(() => {
    authState.user = { id: 'user-1' };
    vi.mocked(getPersonCapabilities).mockReset();
  });

  it('uses the database capability contract instead of deriving permissions from the profile', async () => {
    const capabilities = {
      canViewSensitive: true,
      canSuggest: true,
      canEdit: false,
      canDelete: false,
    };
    vi.mocked(getPersonCapabilities).mockResolvedValue(capabilities);

    const { result } = renderHook(() => usePersonCapabilities('person-1'), {
      wrapper: createWrapper(),
    });

    await waitFor(() => expect(result.current.data).toEqual(capabilities));
    expect(getPersonCapabilities).toHaveBeenCalledWith('person-1');
  });

  it('fails closed when the capability RPC rejects', async () => {
    vi.mocked(getPersonCapabilities).mockRejectedValue(new Error('rpc unavailable'));

    const { result } = renderHook(() => usePersonCapabilities('person-1'), {
      wrapper: createWrapper(),
    });

    await waitFor(() => expect(result.current.isError).toBe(true));
    expect(result.current.data).toEqual(failClosedCapabilities);
  });

  it('discards previously cached permissions when a refresh fails', async () => {
    vi.mocked(getPersonCapabilities)
      .mockResolvedValueOnce({
        canViewSensitive: true,
        canSuggest: true,
        canEdit: true,
        canDelete: true,
      })
      .mockRejectedValueOnce(new Error('rpc unavailable'));

    const { result } = renderHook(() => usePersonCapabilities('person-1'), {
      wrapper: createWrapper(),
    });

    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    await result.current.refetch();
    await waitFor(() => expect(result.current.isError).toBe(true));
    expect(result.current.data).toEqual(failClosedCapabilities);
  });

  it('does not reuse or request authenticated capabilities without a session', () => {
    authState.user = null;

    const { result } = renderHook(() => usePersonCapabilities('person-1'), {
      wrapper: createWrapper(),
    });

    expect(result.current.data).toEqual(failClosedCapabilities);
    expect(getPersonCapabilities).not.toHaveBeenCalled();
  });
});
