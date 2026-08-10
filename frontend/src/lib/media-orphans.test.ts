import { describe, expect, it, vi } from 'vitest';

import { deleteMediaOrphans, previewMediaOrphans } from '@/lib/media-orphans';

function makeClient(
  extraMedia: Record<string, unknown>[] = [],
  extraFiles: { name: string; id: string; metadata: { size: number }; updated_at: string }[] = [],
) {
  const rows: Record<string, Record<string, unknown>[]> = {
    media: [
      { storage_path: 'people/linked/photo.jpg', url: null },
      { storage_path: null, url: 'https://cdn.example.test/photo.jpg' },
      ...extraMedia,
    ],
    people: [{ avatar_path: 'people/linked/avatar.png', avatar_url: null }],
    profiles: [{ avatar_path: null, avatar_url: 'https://cdn.example.test/profile.png' }],
  };
  const files = [
    { name: 'people/linked/photo.jpg', id: 'media-1', metadata: { size: 10 }, updated_at: '2026-08-10T00:00:00.000Z' },
    { name: 'people/linked/avatar.png', id: 'media-2', metadata: { size: 20 }, updated_at: '2026-08-10T00:00:00.000Z' },
    { name: 'people/orphan.jpg', id: 'media-3', metadata: { size: 30 }, updated_at: '2026-08-10T00:00:00.000Z' },
    ...extraFiles,
  ];
  const remove = vi.fn().mockResolvedValue({ error: null });
  return {
    from: (table: string) => ({ select: vi.fn().mockResolvedValue({ data: rows[table] ?? [], error: null }) }),
    storage: { from: vi.fn(() => ({
      list: vi.fn().mockImplementation(async (prefix = '') => ({
        data: prefix ? files.filter((file) => file.name.startsWith(`${prefix}/`)).map((file) => ({ ...file, name: file.name.slice(prefix.length + 1) })) : files,
        error: null,
      })),
      remove,
    })) },
    remove,
  };
}

describe('media orphan cleanup', () => {
  it('previews only unreferenced objects and computes a stable fingerprint', async () => {
    const preview = await previewMediaOrphans(makeClient() as never);

    expect(preview.total_files).toBe(1);
    expect(preview.total_bytes).toBe(30);
    expect(preview.files[0]).toMatchObject({ path: 'people/orphan.jpg', size: 30 });
    expect(preview.fingerprint).toMatch(/^[a-f0-9]{64}$/);
  });

  it('rejects a stale fingerprint before deleting anything', async () => {
    const client = makeClient();
    await expect(deleteMediaOrphans(client as never, 'stale')).rejects.toThrow(/preview is stale/i);
    expect(client.remove).not.toHaveBeenCalled();
  });

  it('deletes only the files represented by the current preview', async () => {
    const client = makeClient();
    const preview = await previewMediaOrphans(client as never);
    const result = await deleteMediaOrphans(client as never, preview.fingerprint);

    expect(result).toEqual({ files_deleted: 1, bytes_deleted: 30, fingerprint: preview.fingerprint });
    expect(client.remove).toHaveBeenCalledWith(['people/orphan.jpg']);
  });

  it('keeps a legacy URL referenced when a stale path is also present', async () => {
    const client = makeClient([
      {
        storage_path: 'legacy/path-that-no-longer-exists.jpg',
        url: 'https://project.supabase.co/storage/v1/object/public/media/people/linked/legacy.jpg',
      },
    ], [
      { name: 'people/linked/legacy.jpg', id: 'media-4', metadata: { size: 40 }, updated_at: '2026-08-10T00:00:00.000Z' },
    ]);
    const preview = await previewMediaOrphans(client as never);

    expect(preview.files.map((file) => file.path)).not.toContain('people/linked/legacy.jpg');
  });
});
