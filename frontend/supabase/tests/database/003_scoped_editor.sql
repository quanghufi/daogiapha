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

SELECT plan(28);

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

-- Domain-valid anchor graph used only inside this transaction:
--   * 301 is the unrelated female spouse of in-scope person 4.
--   * 306 is a daughter of root person 3; 302 is her unrelated male spouse.
--   * 307 is the adult child of the 302/306 branch and anchors child/spouse RPCs.
-- Thus 301 and 302 are non-blood-relative spouses of separate branches, while
-- 304 remains an unrelated outside female. The outer ROLLBACK removes all rows.
INSERT INTO public.people (
  id,
  handle,
  display_name,
  first_name,
  surname,
  gender,
  generation,
  chi,
  birth_year,
  is_living,
  is_patrilineal,
  privacy_level,
  created_at,
  updated_at
)
VALUES
  (
    '12000000-0000-0000-0000-000000000301',
    'test-scoped-temp-mother',
    'Scoped Temp Mother',
    'Temp Mother',
    'Test',
    2,
    3,
    1,
    1996,
    true,
    false,
    2,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  ),
  (
    '12000000-0000-0000-0000-000000000302',
    'test-scoped-branch-spouse',
    'Scoped Branch Spouse',
    'Branch Spouse',
    'Test',
    1,
    3,
    1,
    1986,
    true,
    true,
    2,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  ),
  (
    '12000000-0000-0000-0000-000000000304',
    'test-scoped-outside-spouse',
    'Scoped Outside Spouse',
    'Outside Spouse',
    'Test',
    2,
    1,
    2,
    1982,
    true,
    false,
    2,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  ),
  (
    '12000000-0000-0000-0000-000000000306',
    'test-scoped-branch-parent',
    'Scoped Branch Parent',
    'Branch Parent',
    'Test',
    2,
    3,
    1,
    1988,
    true,
    false,
    2,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  ),
  (
    '12000000-0000-0000-0000-000000000307',
    'test-scoped-link-child',
    'Scoped Link Child',
    'Link Child',
    'Test',
    1,
    4,
    1,
    2006,
    true,
    true,
    2,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  );

INSERT INTO public.families (
  id,
  handle,
  father_id,
  mother_id,
  sort_order,
  created_at,
  updated_at
)
VALUES
  (
    '42000000-0000-0000-0000-000000000301',
    'test-scoped-temp-family',
    '10000000-0000-0000-0000-000000000004',
    '12000000-0000-0000-0000-000000000301',
    99,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  ),
  (
    '42000000-0000-0000-0000-000000000306',
    'test-scoped-branch-origin-family',
    '10000000-0000-0000-0000-000000000003',
    NULL,
    98,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  ),
  (
    '42000000-0000-0000-0000-000000000302',
    'test-scoped-branch-couple-family',
    '12000000-0000-0000-0000-000000000302',
    '12000000-0000-0000-0000-000000000306',
    97,
    '2026-01-01 00:00:00+00',
    '2026-01-01 00:00:00+00'
  );

INSERT INTO public.children (id, family_id, person_id, sort_order, created_at)
VALUES
  (
    '52000000-0000-0000-0000-000000000306',
    '42000000-0000-0000-0000-000000000306',
    '12000000-0000-0000-0000-000000000306',
    1,
    '2026-01-01 00:00:00+00'
  ),
  (
    '52000000-0000-0000-0000-000000000307',
    '42000000-0000-0000-0000-000000000302',
    '12000000-0000-0000-0000-000000000307',
    1,
    '2026-01-01 00:00:00+00'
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

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.create_child_person(
      '{"handle":"test-scoped-unanchored-child","display_name":"Scoped Unanchored Child","gender":1,"generation":4}'::jsonb,
      NULL,
      NULL
    )
  $sql$),
  'scoped editor cannot create a child without a parent anchor'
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

SELECT lives_ok(
  $sql$
    SELECT public.create_child_person(
      '{"handle":"test-scoped-mother-only-child","display_name":"Scoped Mother-only Child","gender":2,"generation":5}'::jsonb,
      NULL,
      '12000000-0000-0000-0000-000000000301'
    )
  $sql$,
  'scoped editor can create an anchored child with only an in-scope mother'
);

RESET ROLE;
SELECT results_eq(
  $sql$
    SELECT
      person.handle::text,
      family.father_id,
      family.mother_id
    FROM public.people AS person
    JOIN public.children AS child ON child.person_id = person.id
    JOIN public.families AS family ON family.id = child.family_id
    WHERE person.handle = 'test-scoped-mother-only-child'
  $sql$,
  $sql$
    VALUES (
      'test-scoped-mother-only-child'::text,
      NULL::uuid,
      '12000000-0000-0000-0000-000000000301'::uuid
    )
  $sql$,
  'create_child_person persists the mother-only relationship'
);
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $sql$
    SELECT public.create_child_person(
      '{"handle":"test-scoped-two-parent-child","display_name":"Scoped Two-parent Child","gender":1,"generation":5}'::jsonb,
      '10000000-0000-0000-0000-000000000004',
      '12000000-0000-0000-0000-000000000301'
    )
  $sql$,
  'scoped editor can create a child when both parents are inside the subtree'
);

RESET ROLE;
SELECT results_eq(
  $sql$
    SELECT
      person.handle::text,
      family.father_id,
      family.mother_id
    FROM public.people AS person
    JOIN public.children AS child ON child.person_id = person.id
    JOIN public.families AS family ON family.id = child.family_id
    WHERE person.handle = 'test-scoped-two-parent-child'
  $sql$,
  $sql$
    VALUES (
      'test-scoped-two-parent-child'::text,
      '10000000-0000-0000-0000-000000000004'::uuid,
      '12000000-0000-0000-0000-000000000301'::uuid
    )
  $sql$,
  'create_child_person persists both in-scope parent anchors'
);
SET LOCAL ROLE authenticated;

-- Scope-denial probes use gender-compatible, unrelated people and fresh
-- relationship pairs so rejection cannot be attributed to duplicate, cycle,
-- or gender-domain validation instead of authorization.
SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.create_child_person(
      '{"handle":"test-scoped-mixed-anchor-child","display_name":"Scoped Mixed-anchor Child","gender":1,"generation":5}'::jsonb,
      '10000000-0000-0000-0000-000000000004',
      '12000000-0000-0000-0000-000000000304'
    )
  $sql$),
  'scoped editor cannot create a child with one in-scope and one outside parent'
);

SELECT lives_ok(
  $sql$
    SELECT public.create_spouse_person(
      '{"handle":"test-scoped-spouse","display_name":"Scoped Spouse","gender":2,"generation":4}'::jsonb,
      '12000000-0000-0000-0000-000000000307'
    )
  $sql$,
  'scoped editor can create a spouse through an unrelated in-scope descendant anchor'
);

RESET ROLE;
SELECT results_eq(
  $sql$
    SELECT
      spouse.handle::text,
      family.father_id,
      (family.mother_id = spouse.id) AS spouse_linked
    FROM public.people AS spouse
    JOIN public.families AS family ON family.mother_id = spouse.id
    WHERE spouse.handle = 'test-scoped-spouse'
      AND family.father_id = '12000000-0000-0000-0000-000000000307'
  $sql$,
  $sql$
    VALUES (
      'test-scoped-spouse'::text,
      '12000000-0000-0000-0000-000000000307'::uuid,
      true
    )
  $sql$,
  'create_spouse_person persists the in-scope spouse relationship'
);
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.create_spouse_person(
      '{"handle":"test-scoped-outside-anchor-spouse","display_name":"Scoped Outside-anchor Spouse","gender":2,"generation":1}'::jsonb,
      '10000000-0000-0000-0000-000000000005'
    )
  $sql$),
  'scoped editor cannot create a spouse through an outside anchor'
);

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.link_existing_spouse(
      '12000000-0000-0000-0000-000000000301',
      '10000000-0000-0000-0000-000000000005'
    )
  $sql$),
  'scoped editor cannot link an outside spouse to an in-scope anchor'
);

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.link_existing_spouse(
      '10000000-0000-0000-0000-000000000005',
      '12000000-0000-0000-0000-000000000301'
    )
  $sql$),
  'scoped editor cannot link an in-scope spouse through an outside anchor'
);

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.link_existing_spouse(
      '10000000-0000-0000-0000-000000000005',
      '12000000-0000-0000-0000-000000000304'
    )
  $sql$),
  'scoped editor cannot link two outside people as spouses'
);

SELECT lives_ok(
  $sql$
    SELECT public.link_existing_spouse(
      '12000000-0000-0000-0000-000000000302',
      '12000000-0000-0000-0000-000000000301'
    )
  $sql$,
  'scoped editor can link two existing people on separate in-scope branches as spouses'
);

RESET ROLE;
SELECT results_eq(
  $sql$
    SELECT father_id, mother_id
    FROM public.families
    WHERE father_id = '12000000-0000-0000-0000-000000000302'
      AND mother_id = '12000000-0000-0000-0000-000000000301'
  $sql$,
  $sql$
    VALUES (
      '12000000-0000-0000-0000-000000000302'::uuid,
      '12000000-0000-0000-0000-000000000301'::uuid
    )
  $sql$,
  'link_existing_spouse persists the in-scope spouse relationship'
);
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.link_existing_child(
      '40000000-0000-0000-0000-000000000001',
      '12000000-0000-0000-0000-000000000304',
      9
    )
  $sql$),
  'scoped editor cannot link a standalone outside child to an outside family'
);

SELECT lives_ok(
  $sql$
    SELECT public.link_existing_child(
      '40000000-0000-0000-0000-000000000002',
      '12000000-0000-0000-0000-000000000307',
      7
    )
  $sql$,
  'scoped editor can link an existing in-scope child to an in-scope family'
);

RESET ROLE;
SELECT results_eq(
  $sql$
    SELECT family_id, person_id, sort_order
    FROM public.children
    WHERE family_id = '40000000-0000-0000-0000-000000000002'
      AND person_id = '12000000-0000-0000-0000-000000000307'
  $sql$,
  $sql$
    VALUES (
      '40000000-0000-0000-0000-000000000002'::uuid,
      '12000000-0000-0000-0000-000000000307'::uuid,
      7
    )
  $sql$,
  'link_existing_child persists the in-scope family and child anchor'
);
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.link_existing_child(
      '40000000-0000-0000-0000-000000000002',
      '10000000-0000-0000-0000-000000000005',
      8
    )
  $sql$),
  'scoped editor cannot link an outside child to an in-scope family'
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
