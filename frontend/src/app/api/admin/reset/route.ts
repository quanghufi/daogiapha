import { NextResponse } from 'next/server';

import {
  AdminAuthError,
  adminErrorResponse,
  parseAdminPassword,
  recordAdminAudit,
  reauthenticateAdmin,
  requireActiveAdmin,
} from '@/lib/admin-auth';
import { resetAllData } from '@/lib/backup-service';

const RESET_CONFIRMATION = 'XÓA TOÀN BỘ DỮ LIỆU';

export async function POST(request: Request) {
  let context: Awaited<ReturnType<typeof requireActiveAdmin>> | null = null;
  try {
    context = await requireActiveAdmin(request);
    const body = await request.json();
    const password = parseAdminPassword(body);
    if (!body || body.confirmation !== RESET_CONFIRMATION) {
      throw new AdminAuthError('Reset confirmation is required', 400, 'reset_confirmation_required');
    }
    await reauthenticateAdmin(context, password);
    await recordAdminAudit(context, 'reset', 'started');
    // Keep the actor-bound session for the SECURITY DEFINER RPC; a service-role
    // JWT has no end-user auth.uid() and would fail the admin check.
    const result = await resetAllData(context.sessionClient as never);
    return NextResponse.json({ reset: result, media_preserved: true });
  } catch (error) {
    if (context) {
      const code = error && typeof error === 'object' && 'code' in error && typeof error.code === 'string'
        ? error.code
        : 'reset_failed';
      await recordAdminAudit(context, 'reset', 'failed', {}, code).catch(() => undefined);
    }
    const result = adminErrorResponse(error);
    return NextResponse.json({ error: result.error, code: result.code }, { status: result.status });
  }
}
