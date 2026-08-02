BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

CREATE OR REPLACE FUNCTION pg_temp.security_rejected(command TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
  EXECUTE command;
  RETURN false;
EXCEPTION
  WHEN OTHERS THEN
    RETURN SQLSTATE IN ('42501', 'P0001');
END;
$$;

SELECT plan(6);

SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000001';
SET LOCAL request.jwt.claim.role = 'authenticated';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.security_rejected($sql$
    UPDATE public.profiles
    SET role = 'admin'
    WHERE user_id = '20000000-0000-0000-0000-000000000001'
  $sql$),
  'viewer cannot promote their own role'
);

RESET ROLE;
UPDATE public.profiles
SET role = 'viewer'
WHERE user_id = '20000000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.security_rejected($sql$
    UPDATE public.profiles
    SET is_verified = false, is_suspended = true
    WHERE user_id = '20000000-0000-0000-0000-000000000001'
  $sql$),
  'viewer cannot change verification or suspension state'
);

RESET ROLE;
UPDATE public.profiles
SET is_verified = true, is_suspended = false
WHERE user_id = '20000000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.security_rejected($sql$
    UPDATE public.profiles
    SET linked_person = '10000000-0000-0000-0000-000000000004',
        edit_root_person_id = '10000000-0000-0000-0000-000000000003'
    WHERE user_id = '20000000-0000-0000-0000-000000000001'
  $sql$),
  'viewer cannot change person mapping or editor scope'
);

RESET ROLE;
UPDATE public.profiles
SET linked_person = NULL, edit_root_person_id = NULL
WHERE user_id = '20000000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $sql$SELECT public.update_own_profile('Viewer Test via RPC', NULL, NULL)$sql$,
  'viewer can change allowlisted display fields through update_own_profile'
);

RESET ROLE;
SELECT is(
  (
    SELECT full_name
    FROM public.profiles
    WHERE user_id = '20000000-0000-0000-0000-000000000001'
  ),
  'Viewer Test via RPC',
  'update_own_profile persists the viewer full name'
);
UPDATE public.profiles
SET full_name = 'Viewer Test'
WHERE user_id = '20000000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.admin_update_user_role(
      '20000000-0000-0000-0000-000000000001',
      'editor'
    )
  $sql$),
  'viewer cannot invoke the admin role mutation RPC'
);

SELECT * FROM finish();
ROLLBACK;
