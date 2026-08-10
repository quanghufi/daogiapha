import { NextResponse } from 'next/server';

import {
  AdminAuthError,
  adminErrorResponse,
  parseAdminPassword,
  recordAdminAudit,
  reauthenticateAdmin,
  requireActiveAdmin,
} from '@/lib/admin-auth';
import { deleteMediaOrphans, previewMediaOrphans } from '@/lib/media-orphans';

const DELETE_CONFIRMATION = 'XÓA FILE MỒ CÔI';

export async function GET(request: Request) {
  try {
    const context = await requireActiveAdmin(request);
    const preview = await previewMediaOrphans(context.serviceClient as never);
    return NextResponse.json(preview);
  } catch (error) {
    const result = adminErrorResponse(error);
    return NextResponse.json({ error: result.error, code: result.code }, { status: result.status });
  }
}

export async function DELETE(request: Request) {
  let context: Awaited<ReturnType<typeof requireActiveAdmin>> | null = null;
  try {
    context = await requireActiveAdmin(request);
    const body = await request.json();
    const password = parseAdminPassword(body);
    if (!body || body.confirmation !== DELETE_CONFIRMATION || typeof body.fingerprint !== 'string') {
      throw new AdminAuthError('Orphan deletion confirmation and fingerprint are required', 400, 'orphan_confirmation_required');
    }

    await reauthenticateAdmin(context, password);
    const result = await deleteMediaOrphans(context.serviceClient as never, body.fingerprint);
    await recordAdminAudit(context, 'media_orphans', 'succeeded', {
      files_deleted: result.files_deleted,
      bytes_deleted: result.bytes_deleted,
    });
    return NextResponse.json(result);
  } catch (error) {
    if (context) {
      const code = error && typeof error === 'object' && 'code' in error && typeof error.code === 'string'
        ? error.code
        : 'media_orphans_failed';
      await recordAdminAudit(context, 'media_orphans', 'failed', {}, code).catch(() => undefined);
    }
    const result = adminErrorResponse(error);
    return NextResponse.json({ error: result.error, code: result.code }, { status: result.status });
  }
}
