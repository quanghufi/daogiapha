-- View SECURITY DEFINER execution requires these privacy helpers to be
-- callable by the anonymous API role. No mutation/admin RPC is re-exposed.

BEGIN;

GRANT EXECUTE ON FUNCTION public.is_active_member() TO anon;
GRANT EXECUTE ON FUNCTION public.is_current_user_admin() TO anon;
GRANT EXECUTE ON FUNCTION public.can_view_sensitive_person(uuid) TO anon;

COMMIT;
