import { NextResponse } from 'next/server';

import { adminErrorResponse, assertNoRequestBody, requireActiveAdmin } from '@/lib/admin-auth';
import { createBackupUploadUrl } from '@/lib/backup-service';

export async function POST(request: Request) {
  try {
    await assertNoRequestBody(request);
    const context = await requireActiveAdmin(request);
    const data = await createBackupUploadUrl(context.serviceClient as never, context.user.id);
    return NextResponse.json(data);
  } catch (error) {
    const result = adminErrorResponse(error);
    return NextResponse.json({ error: result.error, code: result.code }, { status: result.status });
  }
}
