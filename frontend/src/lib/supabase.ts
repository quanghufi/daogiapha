// Compatibility entrypoint for existing browser-side data modules.
// Server session and service-role clients live in the server-only modules and
// must never be imported through this file.
export { supabase } from '@/lib/supabase/browser';
