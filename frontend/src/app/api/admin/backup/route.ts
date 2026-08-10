import { NextResponse } from 'next/server';

import { adminErrorResponse, assertNoRequestBody, requireActiveAdmin } from '@/lib/admin-auth';
import { exportBackupToPrivateBucket } from '@/lib/backup-service';

export async function POST(request: Request) {
  try {
    await assertNoRequestBody(request);
    const context = await requireActiveAdmin(request);
    const backup = await exportBackupToPrivateBucket(context.serviceClient as never, context.user.id);
    await context.serviceClient.from('admin_audit_log').insert({
      actor_user_id: context.user.id,
      action: 'backup',
      status: 'succeeded',
      counts: backup.counts,
    });
    return NextResponse.json(backup);
  } catch (error) {
    const result = adminErrorResponse(error);
    return NextResponse.json({ error: result.error, code: result.code }, { status: result.status });
  }
}
