import { createBrowserClient } from '@supabase/ssr';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';

const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL || '';
const supabaseAnonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY || '';

// Keep browser requests bounded during a Supabase cold start. The caller's
// AbortSignal is still respected when a component unmounts or cancels work.
const fetchWithTimeout: typeof fetch = async (input, init) => {
  const controller = new AbortController();
  const existingSignal = init?.signal;
  const timer = setTimeout(() => controller.abort(), 25_000);

  if (existingSignal) {
    existingSignal.addEventListener('abort', () => controller.abort(), { once: true });
  }

  try {
    const method = (init?.method || 'GET').toUpperCase();
    const fetchInit = { ...init, signal: controller.signal };
    if (method === 'GET') (fetchInit as Record<string, unknown>).cache = 'no-store';
    return await fetch(input, fetchInit);
  } catch (error) {
    if (error instanceof DOMException && error.name === 'AbortError') {
      if (existingSignal?.aborted) throw error;
      throw new Error('Yêu cầu hết thời gian chờ. Supabase đang khởi động — vui lòng thử lại sau vài giây.');
    }
    throw error;
  } finally {
    clearTimeout(timer);
  }
};

const noopLock = async <T>(_name: string, _timeout: number, fn: () => Promise<T>): Promise<T> => fn();

function createSupabaseBrowserClient(): SupabaseClient {
  if (supabaseUrl && supabaseAnonKey) {
    return createBrowserClient(supabaseUrl, supabaseAnonKey, {
      global: { fetch: fetchWithTimeout },
      auth: { lock: process.env.NODE_ENV === 'development' ? noopLock : undefined },
      cookieOptions: {
        path: '/',
        maxAge: 3600,
        sameSite: 'lax',
        secure: process.env.NODE_ENV === 'production',
      },
    });
  }
  // Keep static builds and unauthenticated error pages renderable without
  // pretending that a missing Supabase configuration is a working connection.
  return createClient('https://placeholder.supabase.co', 'placeholder-key');
}

export const supabase = createSupabaseBrowserClient();
