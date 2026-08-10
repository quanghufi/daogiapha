/**
 * @project AncestorTree
 * @file src/proxy.ts
 * @description Auth middleware for protected routes — Next.js 16 convention
 * @version 1.6.0
 * @updated 2026-03-03
 */

import { NextResponse } from 'next/server';
import type { NextRequest } from 'next/server';
import { createServerClient as createSSRClient } from '@supabase/ssr';

const publicPaths = ['/login', '/register', '/forgot-password', '/reset-password', '/pending-verification', '/account-suspended', '/api/debug'];
const authPagePaths = ['/login', '/register', '/forgot-password', '/reset-password'];
const statusPagePaths = ['/pending-verification', '/account-suspended'];
const protectedPathPrefixes = ['/admin', '/settings', '/people/new'];
const protectedPathMatchers = [/^\/people\/[^/]+\/edit(?:\/|$)/];
const adminOnlyPathPrefixes = ['/admin/users', '/admin/settings', '/admin/contributions'];

function isProtectedPath(pathname: string): boolean {
  if (protectedPathPrefixes.some(path => pathname === path || pathname.startsWith(path + '/'))) {
    return true;
  }
  return protectedPathMatchers.some(pattern => pattern.test(pathname));
}

export async function proxy(request: NextRequest) {
  const { pathname } = request.nextUrl;

  let response = NextResponse.next({
    request: { headers: request.headers },
  });

  const requiresAuth = isProtectedPath(pathname);
  const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const supabaseAnonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;

  // Missing configuration must never turn into an accidental allow. Public
  // pages can still render a useful setup/login screen, while protected paths
  // fail closed before a Supabase client is constructed.
  if (!supabaseUrl || !supabaseAnonKey) {
    if (requiresAuth) return NextResponse.redirect(new URL('/login', request.url));
    return response;
  }

  const supabase = createSSRClient(
    supabaseUrl,
    supabaseAnonKey,
    {
      cookies: {
        getAll() {
          return request.cookies.getAll();
        },
        setAll(cookiesToSet) {
          cookiesToSet.forEach(({ name, value }) =>
            request.cookies.set(name, value)
          );
          response = NextResponse.next({
            request: { headers: request.headers },
          });
          cookiesToSet.forEach(({ name, value, options }) =>
            response.cookies.set(name, value, options)
          );
        },
      },
    }
  );

  // Auth check with 5s timeout
  let user: { id: string } | null = null;
  try {
    const timeoutFlag = Symbol('timeout');
    const result = await Promise.race([
      supabase.auth.getUser().then(r => r.data.user),
      new Promise<typeof timeoutFlag>(resolve => setTimeout(() => resolve(timeoutFlag), 5000)),
    ]);
    if (result !== timeoutFlag) {
      user = result as { id: string } | null;
    }
  } catch {
    user = null;
  }

  // Public paths
  if (publicPaths.some(path => pathname === path || pathname.startsWith(path + '/'))) {
    if (user && authPagePaths.some(p => pathname === p || pathname.startsWith(p + '/'))) {
      return NextResponse.redirect(new URL('/', request.url));
    }
    return response;
  }

  // Unauthenticated redirect
  if (!user && requiresAuth) {
    return NextResponse.redirect(new URL('/login', request.url));
  }

  // Verification & suspension check (for authenticated users on protected pages)
  if (user && requiresAuth && !statusPagePaths.some(p => pathname === p) && !pathname.startsWith('/api/')) {
    try {
      const { data: profileRows, error: profileError } = await supabase.rpc('get_my_profile');
      if (profileError) throw profileError;
      const statusProfile = profileRows?.[0] as {
        is_verified: boolean;
        is_suspended: boolean;
        role: string;
      } | undefined;
      if (!statusProfile) throw new Error('profile not found');

      if (statusProfile) {
        // Unverified users → redirect to pending page
        if (!statusProfile.is_verified) {
          return NextResponse.redirect(new URL('/pending-verification', request.url));
        }
        // Suspended users → redirect to suspended page
        if (statusProfile.is_suspended) {
          return NextResponse.redirect(new URL('/account-suspended', request.url));
        }
        // Admin role check (reuse profile from above)
        if (pathname.startsWith('/admin')) {
          const adminOnly = adminOnlyPathPrefixes.some((prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`));
          const allowed = adminOnly
            ? statusProfile.role === 'admin'
            : statusProfile.role === 'admin' || statusProfile.role === 'editor';
          if (!allowed) {
            return NextResponse.redirect(new URL('/', request.url));
          }
        }
      }
    } catch {
      // A profile lookup failure must not grant access to protected pages.
      return NextResponse.redirect(new URL('/login', request.url));
    }
  }

  return response;
}

export const config = {
  matcher: [
    '/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg|jpeg|gif|webp)$).*)',
  ],
};
