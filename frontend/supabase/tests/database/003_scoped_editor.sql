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

SELECT plan(8);

SELECT ok(
  public.is_person_in_subtree(
    '10000000-0000-0000-0000-000000000003',
    '10000000-0000-0000-0000-000000000004'
  ),
  'seed fixture places the linked private person inside the scoped editor subtree'
);
SELECT ok(
  NOT public.is_person_in_subtree(
    '10000000-0000-0000-0000-000000000003',
    '10000000-0000-0000-0000-000000000005'
  ),
  'seed fixture places the outside person beyond the scoped editor subtree'
);

SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000003';
SET LOCAL request.jwt.claim.role = 'authenticated';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.security_rejected($sql$
    UPDATE public.people
    SET occupation = 'out-of-scope direct edit'
    WHERE id = '10000000-0000-0000-0000-000000000005'
  $sql$),
  'scoped editor cannot directly update a person outside the subtree'
);

SELECT ok(
  pg_temp.security_rejected($sql$
    INSERT INTO public.families (handle, father_id)
    VALUES (
      'test-outside-family',
      '10000000-0000-0000-0000-000000000005'
    )
  $sql$),
  'scoped editor cannot directly create a relationship outside the subtree'
);

SELECT lives_ok(
  $sql$
    SELECT public.update_person_secure(
      '10000000-0000-0000-0000-000000000004',
      '{"occupation":"allowed subtree edit"}'::jsonb
    )
  $sql$,
  'scoped editor can update a person inside the subtree through the secure RPC'
);

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.update_person_secure(
      '10000000-0000-0000-0000-000000000005',
      '{"occupation":"forbidden outside edit"}'::jsonb
    )
  $sql$),
  'secure update rejects a scoped editor outside the subtree'
);

SELECT lives_ok(
  $sql$
    SELECT public.create_child_person(
      '{"handle":"test-scoped-child","display_name":"Scoped Child","gender":1,"generation":4}'::jsonb,
      '10000000-0000-0000-0000-000000000004',
      NULL
    )
  $sql$,
  'scoped editor can create an anchored child with only one known parent'
);

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.create_root_person(
      '{"handle":"test-unanchored-root","display_name":"Unanchored Root","gender":1,"generation":1}'::jsonb
    )
  $sql$),
  'scoped editor cannot create an unanchored root person'
);

SELECT * FROM finish();
ROLLBACK;
