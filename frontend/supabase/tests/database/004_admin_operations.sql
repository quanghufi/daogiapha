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

SELECT plan(7);

SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000005';
SET LOCAL request.jwt.claim.role = 'authenticated';
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $sql$
    SELECT public.update_person_secure(
      '10000000-0000-0000-0000-000000000005',
      '{"occupation":"admin update"}'::jsonb
    )
  $sql$,
  'admin retains global person update permission'
);
SELECT lives_ok(
  $sql$
    SELECT public.admin_update_user_role(
      '20000000-0000-0000-0000-000000000001',
      'viewer'
    )
  $sql$,
  'admin can update a user role through the admin RPC'
);
SELECT lives_ok(
  $sql$
    SELECT public.admin_set_user_status(
      '20000000-0000-0000-0000-000000000006',
      true,
      false,
      NULL
    )
  $sql$,
  'admin can update verification and suspension status'
);
SELECT lives_ok(
  $sql$
    SELECT public.admin_set_user_mapping(
      '20000000-0000-0000-0000-000000000001',
      NULL,
      NULL
    )
  $sql$,
  'admin can update linked-person and editor-scope mapping'
);

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000004';
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $sql$
    SELECT public.update_person_secure(
      '10000000-0000-0000-0000-000000000005',
      '{"occupation":"global editor update"}'::jsonb
    )
  $sql$,
  'global editor retains global person update permission'
);
SELECT lives_ok(
  $sql$
    SELECT public.create_root_person(
      '{"handle":"test-global-root","display_name":"Global Editor Root","gender":1,"generation":1}'::jsonb
    )
  $sql$,
  'global editor can create an unanchored root person'
);
SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.admin_update_user_role(
      '20000000-0000-0000-0000-000000000001',
      'editor'
    )
  $sql$),
  'global editor cannot perform admin-only user operations'
);

SELECT * FROM finish();
ROLLBACK;
