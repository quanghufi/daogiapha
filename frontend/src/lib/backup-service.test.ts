import { describe, expect, it, vi } from 'vitest';

import { buildBackupFileV2 } from '@/lib/backup-format';
import { restoreBackupObject } from '@/lib/backup-service';

describe('backup restore service', () => {
  it('delegates the entire restore to one transactional RPC and removes the temporary object', async () => {
    const rpc = vi.fn().mockResolvedValue({ data: { restored_tables: ['people'] }, error: null });
    const download = vi.fn().mockResolvedValue({
      data: new Blob([
        JSON.stringify(
          await buildBackupFileV2({
            exported_at: '2026-08-10T00:00:00.000Z',
            tables: { people: [{ id: 'p1' }] },
          }),
        ),
      ]),
      error: null,
    });
    const remove = vi.fn().mockResolvedValue({ error: null });
    const client = {
      storage: { from: vi.fn(() => ({ download, remove })) },
      rpc,
    };

    const result = await restoreBackupObject(client as never, {
      adminId: '00000000-0000-4000-8000-000000000001',
      objectPath: '00000000-0000-4000-8000-000000000001/incoming.json',
    });

    expect(rpc).toHaveBeenCalledTimes(1);
    expect(rpc.mock.calls[0]?.[0]).toBe('admin_restore_backup');
    expect(remove).toHaveBeenCalledWith(['00000000-0000-4000-8000-000000000001/incoming.json']);
    expect(result.partial).toBe(true);
  });

  it('still removes the temporary object when the transactional RPC fails', async () => {
    const rpc = vi.fn().mockResolvedValue({ data: null, error: { message: 'fault injection', code: 'XX001' } });
    const download = vi.fn().mockResolvedValue({
      data: new Blob([JSON.stringify(await buildBackupFileV2({ tables: { people: [] } }))]),
      error: null,
    });
    const remove = vi.fn().mockResolvedValue({ error: null });
    const client = { storage: { from: vi.fn(() => ({ download, remove })) }, rpc };

    await expect(
      restoreBackupObject(client as never, {
        adminId: '00000000-0000-4000-8000-000000000001',
        objectPath: '00000000-0000-4000-8000-000000000001/incoming.json',
      }),
    ).rejects.toThrow(/fault injection/i);
    expect(remove).toHaveBeenCalledWith(['00000000-0000-4000-8000-000000000001/incoming.json']);
  });
});
