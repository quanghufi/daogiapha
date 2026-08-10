-- Remove legacy direct RPC exposure from SECURITY DEFINER functions.
-- Anonymous storage policies retain only the helpers they must evaluate.

BEGIN;

DO $$
DECLARE function_signature text;
BEGIN
  FOR function_signature IN
    SELECT p.oid::regprocedure::text
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.prosecdef = true
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', function_signature);
  END LOOP;
END;
$$;

GRANT EXECUTE ON FUNCTION public.can_view_media_path(text) TO anon;
GRANT EXECUTE ON FUNCTION public.can_view_document_path(text) TO anon;
GRANT EXECUTE ON FUNCTION public.can_view_person_asset(uuid) TO anon;

COMMIT;
