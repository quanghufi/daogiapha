import { describe, expect, it } from 'vitest';

import {
  assertNoRequestBody,
  isSameOriginRequest,
  parseAdminPassword,
  scopedBackupPath,
  validateAdminObjectPath,
} from '@/lib/admin-auth';

describe('admin request boundary', () => {
  it('accepts an Origin matching the request URL and rejects a cross-origin Origin', () => {
    const sameOrigin = new Request('https://gia-pha.example/api/admin/backup', {
      method: 'POST',
      headers: { origin: 'https://gia-pha.example' },
    });
    const crossOrigin = new Request('https://gia-pha.example/api/admin/backup', {
      method: 'POST',
      headers: { origin: 'https://evil.example' },
    });

    expect(isSameOriginRequest(sameOrigin)).toBe(true);
    expect(isSameOriginRequest(crossOrigin)).toBe(false);
  });

  it('requires an explicit same-origin signal instead of failing open', () => {
    const request = new Request('https://gia-pha.example/api/admin/backup', { method: 'POST' });
    expect(isSameOriginRequest(request)).toBe(false);
  });

  it('rejects an email supplied by the client and keeps password validation local', () => {
    expect(parseAdminPassword({ password: 'secret' })).toBe('secret');
    expect(() => parseAdminPassword({ password: '' })).toThrow(/password/i);
    expect(() => parseAdminPassword({ email: 'attacker@example.com', password: 'secret' })).toThrow(/email/i);
  });

  it('accepts an empty body only for the no-body backup contract', async () => {
    await expect(assertNoRequestBody(new Request('https://gia-pha.example', { method: 'POST' }))).resolves.toBeUndefined();
    await expect(
      assertNoRequestBody(new Request('https://gia-pha.example', { method: 'POST', body: '{}' })),
    ).rejects.toThrow(/body/i);
  });

  it('scopes backup objects to the authenticated admin UUID', () => {
    const adminId = '00000000-0000-4000-8000-000000000001';
    const path = scopedBackupPath(adminId, 'backup.json');
    expect(path).toMatch(new RegExp(`^${adminId}/`));
    expect(validateAdminObjectPath(path, adminId)).toBe(true);
    expect(validateAdminObjectPath('other-admin/backup.json', adminId)).toBe(false);
    expect(validateAdminObjectPath('../backup.json', adminId)).toBe(false);
  });
});
