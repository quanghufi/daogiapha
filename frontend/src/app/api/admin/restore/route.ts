import { NextResponse } from 'next/server';

import {
  AdminAuthError,
  adminErrorResponse,
  parseAdminPassword,
  recordAdminAudit,
  reauthenticateAdmin,
  requireActiveAdmin,
} from '@/lib/admin-auth';
import { restoreBackupObject } from '@/lib/backup-service';

const RESTORE_CONFIRMATION = 'KHÔI PHỤC DỮ LIỆU';

export async function POST(request: Request) {
  let context: Awaited<ReturnType<typeof requireActiveAdmin>> | null = null;
  try {
    context = await requireActiveAdmin(request);
    const body = await request.json();
    const password = parseAdminPassword(body);
    if (!body || typeof body.objectPath !== 'string' || body.confirmation !== RESTORE_CONFIRMATION) {
      throw new AdminAuthError('Restore confirmation and objectPath are required', 400, 'restore_confirmation_required');
    }
    await reauthenticateAdmin(context, password);
    await recordAdminAudit(context, 'restore', 'started');
    // The RPC must run on the cookie-bound client so auth.uid() identifies the
    // re-authenticated admin. The service-role client is intentionally limited
    // to server-side export/audit work and would make auth.uid() NULL.
    const result = await restoreBackupObject(context.sessionClient as never, {
      adminId: context.user.id,
      objectPath: body.objectPath,
    });
    return NextResponse.json({
      restored: result.result,
      partial: result.partial,
      warnings: result.warnings,
      version: result.backup.version,
      counts: result.backup.counts,
    });
  } catch (error) {
    if (context) {
      const code = error && typeof error === 'object' && 'code' in error && typeof error.code === 'string'
        ? error.code
        : 'restore_failed';
      await recordAdminAudit(context, 'restore', 'failed', {}, code).catch(() => undefined);
    }
    const result = adminErrorResponse(error);
    return NextResponse.json({ error: result.error, code: result.code }, { status: result.status });
  }
}
