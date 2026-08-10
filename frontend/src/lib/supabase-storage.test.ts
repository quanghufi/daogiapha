import { beforeEach, describe, expect, it, vi } from 'vitest';

const createSignedUrls = vi.fn();
const upload = vi.fn();
const getPublicUrl = vi.fn();

vi.mock('./supabase', () => ({
  supabase: {
    storage: {
      from: vi.fn(() => ({
        createSignedUrls,
        createSignedUrl: vi.fn(),
        upload,
        getPublicUrl,
      })),
    },
  },
}));

import {
  SIGNED_URL_EXPIRES_IN_SECONDS,
  getStorageObjectPath,
  resolveStorageUrls,
} from './supabase-storage';

describe('Supabase storage path helpers', () => {
  beforeEach(() => {
    createSignedUrls.mockReset();
  });

  it('extracts only paths belonging to the requested Supabase bucket', () => {
    const publicUrl = 'https://example.supabase.co/storage/v1/object/public/media/people/person-1/avatar.png';

    expect(getStorageObjectPath(publicUrl, 'media')).toBe('people/person-1/avatar.png');
    expect(getStorageObjectPath(publicUrl, 'documents')).toBeNull();
    expect(getStorageObjectPath('https://cdn.example.com/avatar.png', 'media')).toBeNull();
    expect(getStorageObjectPath('people/person-1/avatar.png', 'media')).toBe('people/person-1/avatar.png');
  });

  it('resolves a batch with one signed-url request per bucket and a one-hour TTL', async () => {
    createSignedUrls.mockResolvedValue({
      data: [
        { path: 'people/one/a.png', signedUrl: 'signed-one' },
        { path: 'people/two/b.png', signedUrl: 'signed-two' },
      ],
      error: null,
    });

    const result = await resolveStorageUrls([
      { key: 'one', bucket: 'media', path: 'people/one/a.png' },
      { key: 'two', bucket: 'media', path: 'people/two/b.png' },
    ]);

    expect(createSignedUrls).toHaveBeenCalledWith(
      ['people/one/a.png', 'people/two/b.png'],
      SIGNED_URL_EXPIRES_IN_SECONDS,
    );
    expect(result).toEqual({ one: 'signed-one', two: 'signed-two' });
  });

  it('keeps an external fallback when there is no object path', async () => {
    const result = await resolveStorageUrls([
      {
        key: 'external',
        bucket: 'media',
        path: null,
        fallbackUrl: 'https://cdn.example.com/avatar.png',
      },
    ]);

    expect(createSignedUrls).not.toHaveBeenCalled();
    expect(result).toEqual({ external: 'https://cdn.example.com/avatar.png' });
  });

  it('returns an object path for uploads and never asks Supabase for a public URL', async () => {
    upload.mockResolvedValue({ error: null });
    const { uploadFile } = await import('./supabase-storage');
    const file = new File(['image'], 'avatar.png', { type: 'image/png' });

    const path = await uploadFile(file, 'person-1');

    expect(path).toMatch(/^people\/person-1\/\d+\.png$/);
    expect(upload).toHaveBeenCalledWith(path, file, expect.objectContaining({ upsert: false }));
    expect(getPublicUrl).not.toHaveBeenCalled();
  });
});
