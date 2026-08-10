import { NextResponse } from 'next/server';

import {
  adminErrorResponse,
  assertNoRequestBody,
  recordAdminAudit,
  requireActiveAdmin,
} from '@/lib/admin-auth';
import { exportBackupToPrivateBucket } from '@/lib/backup-service';

export async function POST(request: Request) {
  let context: Awaited<ReturnType<typeof requireActiveAdmin>> | null = null;
  try {
    await assertNoRequestBody(request);
    context = await requireActiveAdmin(request);
    const backup = await exportBackupToPrivateBucket(context.serviceClient as never, context.user.id);
    await recordAdminAudit(context, 'backup', 'succeeded', backup.counts);
    return NextResponse.json(backup);
  } catch (error) {
    if (context) {
      const code = error && typeof error === 'object' && 'code' in error && typeof error.code === 'string'
        ? error.code
        : 'backup_failed';
      await recordAdminAudit(context, 'backup', 'failed', {}, code).catch(() => undefined);
    }
    const result = adminErrorResponse(error);
    return NextResponse.json({ error: result.error, code: result.code }, { status: result.status });
  }
}
