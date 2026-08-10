import 'server-only';

import { randomUUID } from 'node:crypto';
import { createClient, type SupabaseClient, type User } from '@supabase/supabase-js';
import { z } from 'zod';

import { createServerSessionClient } from '@/lib/supabase/server-session';
import { createServiceRoleClient } from '@/lib/supabase/service-role';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const adminPasswordPayloadSchema = z.object({
  password: z.string().min(1).max(1024),
}).passthrough();

export class AdminAuthError extends Error {
  readonly status: number;
  readonly code: string;

  constructor(message: string, status = 403, code = 'admin_auth_failed') {
    super(message);
    this.name = 'AdminAuthError';
    this.status = status;
    this.code = code;
  }
}

export interface ActiveAdminProfile {
  id: string;
  user_id: string;
  email: string | null;
  role: 'admin';
  is_verified: boolean;
  is_suspended: boolean;
}

export interface AdminContext {
  user: User;
  profile: ActiveAdminProfile;
  sessionClient: SupabaseClient;
  serviceClient: SupabaseClient;
}

export function isSameOriginRequest(request: Request): boolean {
  let requestOrigin: string;
  try {
    requestOrigin = new URL(request.url).origin;
  } catch {
    return false;
  }

  const origin = request.headers.get('origin');
  if (origin) return origin === requestOrigin;

  const referer = request.headers.get('referer');
  if (!referer) return false;
  try {
    return new URL(referer).origin === requestOrigin;
  } catch {
    return false;
  }
}

export async function assertNoRequestBody(request: Request): Promise<void> {
  const body = await request.text();
  if (body.trim()) throw new AdminAuthError('This endpoint does not accept a request body', 400, 'body_not_allowed');
}

export function parseAdminPassword(payload: unknown): string {
  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) {
    throw new AdminAuthError('Request body must be an object', 400, 'invalid_body');
  }
  const parsed = adminPasswordPayloadSchema.safeParse(payload);
  if (!parsed.success) {
    throw new AdminAuthError('Admin password is required', 400, 'password_required');
  }
  const body = parsed.data as Record<string, unknown>;
  if ('email' in body) {
    throw new AdminAuthError('Email must come from the authenticated session', 400, 'email_not_allowed');
  }
  return parsed.data.password;
}

export async function requireActiveAdmin(request: Request): Promise<AdminContext> {
  if (!isSameOriginRequest(request)) {
    throw new AdminAuthError('Same-origin request required', 403, 'same_origin_required');
  }

  const sessionClient = await createServerSessionClient();
  const { data: userData, error: userError } = await sessionClient.auth.getUser();
  if (userError || !userData.user) throw new AdminAuthError('Authentication required', 401, 'authentication_required');

  let serviceClient: SupabaseClient;
  try {
    serviceClient = createServiceRoleClient();
  } catch {
    throw new AdminAuthError('Server authentication is not configured', 500, 'server_auth_not_configured');
  }

  const { data: profile, error: profileError } = await serviceClient
    .from('profiles')
    .select('id,user_id,email,role,is_verified,is_suspended')
    .eq('user_id', userData.user.id)
    .maybeSingle();

  if (profileError || !profile) throw new AdminAuthError('Admin profile not found', 403, 'admin_profile_not_found');
  if (profile.role !== 'admin' || profile.is_verified !== true || profile.is_suspended === true) {
    throw new AdminAuthError('Active admin role required', 403, 'admin_role_required');
  }

  return {
    user: userData.user,
    profile: profile as ActiveAdminProfile,
    sessionClient,
    serviceClient,
  };
}

/** Re-authenticate against the email already verified by the session. */
export async function reauthenticateAdmin(context: AdminContext, password: string): Promise<void> {
  const email = context.user.email;
  if (!email) throw new AdminAuthError('Authenticated session has no email', 401, 'session_email_missing');
  if (!password) throw new AdminAuthError('Admin password is required', 400, 'password_required');

  const authClient = createClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL ?? '',
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? '',
    { auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false } },
  );
  const { data, error } = await authClient.auth.signInWithPassword({ email, password });
  if (error || !data.user || data.user.id !== context.user.id) {
    throw new AdminAuthError('Admin password is not valid', 401, 'reauthentication_failed');
  }
}

export function adminErrorResponse(error: unknown): { error: string; code: string; status: number } {
  if (error instanceof AdminAuthError) return { error: error.message, code: error.code, status: error.status };
  return { error: 'Admin operation failed', code: 'admin_operation_failed', status: 500 };
}

export async function recordAdminAudit(
  context: AdminContext,
  action: 'backup' | 'restore' | 'reset' | 'media_orphans',
  status: 'started' | 'succeeded' | 'failed',
  counts: Record<string, number> = {},
  errorCode?: string,
): Promise<void> {
  // Deliberately persist only aggregate counts and a short error code. Never put
  // passwords, signed URLs, object content, or request payloads in the audit log.
  await context.serviceClient.from('admin_audit_log').insert({
    actor_user_id: context.user.id,
    action,
    status,
    counts,
    error_code: errorCode ?? null,
  });
}

export function scopedBackupPath(adminId: string, filename?: string): string {
  if (!UUID_RE.test(adminId)) throw new AdminAuthError('Invalid admin id', 400, 'invalid_admin_id');
  const safeName = (filename ?? `${new Date().toISOString().replace(/[:.]/g, '-')}-${randomUUID()}.json`)
    .replace(/[^A-Za-z0-9._-]/g, '-');
  return `${adminId}/${safeName}`;
}

export function validateAdminObjectPath(objectPath: string, adminId: string): boolean {
  return UUID_RE.test(adminId)
    && typeof objectPath === 'string'
    && objectPath.startsWith(`${adminId}/`)
    && objectPath.length > adminId.length + 1
    && !objectPath.includes('..')
    && !objectPath.includes('\\')
    && objectPath.split('/').every(segment => segment.length > 0 && /^[A-Za-z0-9._-]+$/.test(segment));
}
