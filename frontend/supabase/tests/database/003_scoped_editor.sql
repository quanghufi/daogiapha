BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

CREATE OR REPLACE FUNCTION pg_temp.security_rejected(command TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
  caught_sqlstate TEXT;
  caught_message TEXT;
BEGIN
  EXECUTE command;
  RETURN false;
EXCEPTION
  WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS
      caught_sqlstate = RETURNED_SQLSTATE,
      caught_message = MESSAGE_TEXT;

    -- P0001 also covers input validation. Match authorization phrases rather
    -- than loose tokens such as "role", so unrelated validation stays visible.
    RETURN caught_sqlstate = '42501'
      OR (
        caught_sqlstate = 'P0001'
        AND caught_message ~* '(not[[:space:]]+authori[sz]ed|unauthori[sz]ed|authori[sz]ation[[:space:]]+required|authentication[[:space:]]+required|not[[:space:]]+authenticated|permission[[:space:]]+denied|insufficient[[:space:]]+permission|access[[:space:]]+(denied|forbidden)|forbidden|role[[:space:]]+required|requires?[[:space:]].*role|outside[[:space:]].*(scope|subtree)|out[[:space:]]+of[[:space:]]+scope|not[[:space:]]+in[[:space:]].*subtree|active[[:space:]].*member[[:space:]]+required|not[[:space:]]+an?[[:space:]]+active[[:space:]]+member|(account|member|user)[[:space:]]+is[[:space:]]+(unverified|not[[:space:]]+verified|suspended|inactive)|(unverified|suspended|inactive)[[:space:]]+(account|member|user)|(must[[:space:]]+be|is[[:space:]]+not)[[:space:]]+verified|verification[[:space:]]+required)'
      );
END;
$$;

SELECT plan(10);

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

RESET ROLE;
SELECT is(
  (
    SELECT occupation
    FROM public.people
    WHERE id = '10000000-0000-0000-0000-000000000004'
  ),
  'allowed subtree edit',
  'secure update persists the scoped editor change inside the subtree'
);
UPDATE public.people
SET occupation = 'Teacher'
WHERE id = '10000000-0000-0000-0000-000000000004';
SET LOCAL ROLE authenticated;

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

RESET ROLE;
SELECT results_eq(
  $sql$
    SELECT
      person.handle::text,
      person.display_name::text,
      family.father_id,
      family.mother_id
    FROM public.people AS person
    JOIN public.children AS child ON child.person_id = person.id
    JOIN public.families AS family ON family.id = child.family_id
    WHERE person.handle = 'test-scoped-child'
  $sql$,
  $sql$
    VALUES (
      'test-scoped-child'::text,
      'Scoped Child'::text,
      '10000000-0000-0000-0000-000000000004'::uuid,
      NULL::uuid
    )
  $sql$,
  'create_child_person persists the child and its single-parent relationship'
);
SET LOCAL ROLE authenticated;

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
