import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { renderHook, waitFor } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import type { StorageUrlReference } from '@/lib/supabase-storage';

const { resolveStorageUrls } = vi.hoisted(() => ({ resolveStorageUrls: vi.fn() }));
vi.mock('@/lib/supabase-storage', async () => {
  const actual = await vi.importActual<typeof import('@/lib/supabase-storage')>('@/lib/supabase-storage');
  return { ...actual, resolveStorageUrls };
});

import { useSignedStorageUrls } from './use-storage-urls';

describe('useSignedStorageUrls', () => {
  it('caches a one-hour signed URL batch in React Query', async () => {
    resolveStorageUrls.mockResolvedValue({ avatar: 'https://signed.example/avatar' });
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    const references: StorageUrlReference[] = [
      { key: 'avatar', bucket: 'media', path: 'people/person/avatar.png' },
    ];

    const { result } = renderHook(() => useSignedStorageUrls(references), {
      wrapper: ({ children }) => (
        <QueryClientProvider client={client}>{children}</QueryClientProvider>
      ),
    });

    await waitFor(() => expect(result.current.data).toEqual({ avatar: 'https://signed.example/avatar' }));
    expect(resolveStorageUrls).toHaveBeenCalledWith(references, 3600);
    expect(client.getQueryCache().findAll()).toHaveLength(1);
    expect((client.getQueryCache().findAll()[0]?.options as { staleTime?: number }).staleTime)
      .toBe(45 * 60 * 1000);
  });
});
