BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

CREATE OR REPLACE FUNCTION pg_temp.visible_person_sensitive(target_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
  snapshot JSONB;
BEGIN
  -- Keep projection assertions on the hardened view. A missing view must never
  -- make the test read sensitive columns from the base table.
  IF to_regclass('public.people_visible') IS NULL THEN
    RETURN jsonb_build_object(
      'phone', '__people_visible_missing__',
      'email', '__people_visible_missing__',
      'zalo', '__people_visible_missing__',
      'facebook', '__people_visible_missing__',
      'address', '__people_visible_missing__',
      'notes', '__people_visible_missing__'
    );
  END IF;

  EXECUTE (
    'SELECT jsonb_build_object('
      || '''phone'', phone, '
      || '''email'', email, '
      || '''zalo'', zalo, '
      || '''facebook'', facebook, '
      || '''address'', address, '
      || '''notes'', notes) '
      || 'FROM public.people_visible WHERE id = $1'
  )
  INTO snapshot
  USING target_id;

  RETURN snapshot;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.visible_person_life_fields(target_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
  snapshot JSONB;
BEGIN
  IF to_regclass('public.people_visible') IS NULL THEN
    RETURN jsonb_build_object(
      'birth_date', '__people_visible_missing__',
      'birth_year', '__people_visible_missing__',
      'birth_place', '__people_visible_missing__',
      'death_date', '__people_visible_missing__',
      'death_year', '__people_visible_missing__',
      'death_place', '__people_visible_missing__',
      'death_lunar', '__people_visible_missing__'
    );
  END IF;

  EXECUTE (
    'SELECT jsonb_build_object('
      || '''birth_date'', birth_date, '
      || '''birth_year'', birth_year, '
      || '''birth_place'', birth_place, '
      || '''death_date'', death_date, '
      || '''death_year'', death_year, '
      || '''death_place'', death_place, '
      || '''death_lunar'', death_lunar) '
      || 'FROM public.people_visible WHERE id = $1'
  )
  INTO snapshot
  USING target_id;

  RETURN snapshot;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.person_is_visible(target_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
  visible BOOLEAN;
BEGIN
  IF to_regclass('public.people_visible') IS NULL THEN
    RETURN NULL;
  END IF;

  EXECUTE 'SELECT EXISTS (SELECT 1 FROM public.people_visible WHERE id = $1)'
  INTO visible
  USING target_id;

  RETURN visible;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.basic_person_fields_present(target_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
  fields_present BOOLEAN;
BEGIN
  IF to_regclass('public.people_visible') IS NULL THEN
    RETURN false;
  END IF;

  EXECUTE (
    'SELECT EXISTS ('
      || 'SELECT 1 FROM public.people_visible AS person '
      || 'WHERE id = $1 '
      || 'AND display_name IS NOT NULL '
      || 'AND gender IS NOT NULL '
      || 'AND generation IS NOT NULL '
      || 'AND chi IS NOT NULL '
      || 'AND birth_year IS NOT NULL '
      || 'AND is_living IS NOT NULL '
      || 'AND hometown IS NOT NULL '
      || 'AND occupation IS NOT NULL '
      || 'AND biography IS NOT NULL '
      || 'AND to_jsonb(person) ?& '
      || 'ARRAY[''first_name'', ''surname'', ''birth_date'', ''birth_year'', '
      || '''birth_place'', ''death_date'', ''death_year'', ''death_place'', '
      || '''death_lunar'', ''hometown'', ''occupation'', ''biography'']'
      || ')'
  )
  INTO fields_present
  USING target_id;

  RETURN fields_present;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.relationship_projection_matches(
  expected_family_ids UUID[],
  expected_child_ids UUID[]
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
  projection_matches BOOLEAN;
BEGIN
  IF to_regclass('public.families_visible') IS NULL
     OR to_regclass('public.children_visible') IS NULL THEN
    RETURN false;
  END IF;

  EXECUTE (
    'SELECT '
      || 'COALESCE(('
      || 'SELECT array_agg(id ORDER BY id) FROM public.families_visible'
      || '), ARRAY[]::UUID[]) = $1 '
      || 'AND COALESCE(('
      || 'SELECT array_agg(id ORDER BY id) FROM public.children_visible'
      || '), ARRAY[]::UUID[]) = $2'
  )
  INTO projection_matches
  USING expected_family_ids, expected_child_ids;

  RETURN projection_matches;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.guest_privacy_contract()
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
  level_zero_sensitive JSONB;
  level_zero_life JSONB;
  level_two_sensitive JSONB;
BEGIN
  level_zero_sensitive := pg_temp.visible_person_sensitive(
    '10000000-0000-0000-0000-000000000001'
  );
  level_zero_life := pg_temp.visible_person_life_fields(
    '10000000-0000-0000-0000-000000000001'
  );
  level_two_sensitive := pg_temp.visible_person_sensitive(
    '10000000-0000-0000-0000-000000000004'
  );

  RETURN COALESCE(
    pg_temp.person_is_visible('10000000-0000-0000-0000-000000000001')
    AND pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000001')
    AND pg_temp.relationship_projection_matches(
      ARRAY['40000000-0000-0000-0000-000000000001'::UUID],
      ARRAY[]::UUID[]
    )
    AND NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000003')
    AND NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004')
    AND (level_zero_life->>'birth_date') = '1940-01-15'
    AND (level_zero_life->>'birth_year') = '1940'
    AND (level_zero_life->>'birth_place') = 'Test Village'
    AND (level_zero_life->>'death_date') = '2020-08-20'
    AND (level_zero_life->>'death_year') = '2020'
    AND (level_zero_life->>'death_place') = 'Test City'
    AND (level_zero_life->>'death_lunar') = '02/07'
    AND (level_zero_sensitive->>'phone') IS NULL
    AND (level_zero_sensitive->>'email') IS NULL
    AND (level_zero_sensitive->>'zalo') IS NULL
    AND (level_zero_sensitive->>'facebook') IS NULL
    AND (level_zero_sensitive->>'address') IS NULL
    AND (level_zero_sensitive->>'notes') IS NULL
    AND (level_two_sensitive->>'phone') IS NULL
    AND (level_two_sensitive->>'email') IS NULL
    AND (level_two_sensitive->>'zalo') IS NULL
    AND (level_two_sensitive->>'facebook') IS NULL
    AND (level_two_sensitive->>'address') IS NULL
    AND (level_two_sensitive->>'notes') IS NULL,
    false
  );
EXCEPTION
  WHEN undefined_column OR undefined_table THEN
    RETURN false;
END;
$$;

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

SELECT plan(149);

SET LOCAL request.jwt.claim.sub = '';
SET LOCAL request.jwt.claim.role = 'anon';
SET LOCAL ROLE anon;

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT phone, email, zalo, facebook, address, notes
    FROM public.people
    WHERE id = '10000000-0000-0000-0000-000000000004'
  $sql$),
  'anonymous guest cannot read sensitive columns from the base people table'
);
SELECT ok(
  pg_temp.person_is_visible('10000000-0000-0000-0000-000000000001'),
  'anonymous guest can see a privacy-level-0 person'
);
SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000001'),
  'anonymous guest sees complete basic fields for a privacy-level-0 person'
);
SELECT ok(
  pg_temp.relationship_projection_matches(
    ARRAY['40000000-0000-0000-0000-000000000001'::UUID],
    ARRAY[]::UUID[]
  ),
  'anonymous guest sees only the public family row and no level-1 or level-2 child rows'
);
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000001')->>'birth_date'), '1940-01-15', 'anonymous level-0 birth date is projected');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000001')->>'birth_year'), '1940', 'anonymous level-0 birth year is projected');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000001')->>'birth_place'), 'Test Village', 'anonymous level-0 birth place is projected');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000001')->>'death_date'), '2020-08-20', 'anonymous level-0 death date is projected');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000001')->>'death_year'), '2020', 'anonymous level-0 death year is projected');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000001')->>'death_place'), 'Test City', 'anonymous level-0 death place is projected');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000001')->>'death_lunar'), '02/07', 'anonymous level-0 lunar death date is projected');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'phone'), NULL::TEXT, 'anonymous level-0 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'email'), NULL::TEXT, 'anonymous level-0 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'zalo'), NULL::TEXT, 'anonymous level-0 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'facebook'), NULL::TEXT, 'anonymous level-0 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'address'), NULL::TEXT, 'anonymous level-0 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'notes'), NULL::TEXT, 'anonymous level-0 notes are masked');
SELECT ok(
  NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000003'),
  'anonymous guest cannot see a privacy-level-1 person'
);
SELECT ok(
  NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'),
  'anonymous guest cannot see a privacy-level-2 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'phone'), NULL::TEXT, 'anonymous level-2 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'email'), NULL::TEXT, 'anonymous level-2 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'zalo'), NULL::TEXT, 'anonymous level-2 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'facebook'), NULL::TEXT, 'anonymous level-2 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'address'), NULL::TEXT, 'anonymous level-2 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'notes'), NULL::TEXT, 'anonymous level-2 notes are masked');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000001';
SET LOCAL request.jwt.claim.role = 'authenticated';
SET LOCAL ROLE authenticated;

SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'phone'), '0900000001', 'verified viewer sees level-0 phone');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'email'), 'public-root@example.test', 'verified viewer sees level-0 email');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'zalo'), 'public-root-zalo', 'verified viewer sees level-0 zalo');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'facebook'), 'https://example.test/public-root', 'verified viewer sees level-0 facebook');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'address'), '1 Test Lane', 'verified viewer sees level-0 address');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'notes'), 'public notes', 'verified viewer sees level-0 notes');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000003')->>'phone'), '0900000003', 'verified viewer sees level-1 phone');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000003')->>'email'), 'scoped-root@example.test', 'verified viewer sees level-1 email');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000003')->>'zalo'), 'scoped-root-zalo', 'verified viewer sees level-1 zalo');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000003')->>'facebook'), 'https://example.test/scoped-root', 'verified viewer sees level-1 facebook');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000003')->>'address'), '3 Test Lane', 'verified viewer sees level-1 address');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000003')->>'notes'), 'member notes', 'verified viewer sees level-1 notes');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000003')->>'birth_date'), '1970-03-10', 'verified viewer sees level-1 birth date');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000003')->>'birth_year'), '1970', 'verified viewer sees level-1 birth year');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000003')->>'birth_place'), 'Test Village', 'verified viewer sees level-1 birth place');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000003')->>'death_date'), NULL::TEXT, 'verified viewer sees nullable level-1 death date');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000003')->>'death_year'), NULL::TEXT, 'verified viewer sees nullable level-1 death year');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000003')->>'death_place'), NULL::TEXT, 'verified viewer sees nullable level-1 death place');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000003')->>'death_lunar'), NULL::TEXT, 'verified viewer sees nullable level-1 lunar death date');
SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT phone, email, zalo, facebook, address, notes
    FROM public.people
    WHERE id = '10000000-0000-0000-0000-000000000004'
  $sql$),
  'verified viewer cannot read sensitive columns from the base people table'
);
SELECT ok(
  pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'),
  'verified viewer can see basic fields for a privacy-level-2 person'
);
SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000004'),
  'verified viewer sees complete basic fields for a privacy-level-2 person'
);
SELECT ok(
  pg_temp.relationship_projection_matches(
    ARRAY[
      '40000000-0000-0000-0000-000000000001'::UUID,
      '40000000-0000-0000-0000-000000000002'::UUID
    ],
    ARRAY[
      '50000000-0000-0000-0000-000000000001'::UUID,
      '50000000-0000-0000-0000-000000000002'::UUID
    ]
  ),
  'verified viewer sees exactly the expected family and child relationship rows'
);
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000004')->>'birth_date'), '1995-04-12', 'verified viewer sees level-2 birth date');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000004')->>'birth_year'), '1995', 'verified viewer sees level-2 birth year');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000004')->>'birth_place'), 'Test Village', 'verified viewer sees level-2 birth place');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000004')->>'death_date'), '2025-01-09', 'verified viewer sees level-2 death date');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000004')->>'death_year'), '2025', 'verified viewer sees level-2 death year');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000004')->>'death_place'), 'Test City', 'verified viewer sees level-2 death place');
SELECT is((pg_temp.visible_person_life_fields('10000000-0000-0000-0000-000000000004')->>'death_lunar'), '10/12', 'verified viewer sees level-2 lunar death date');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'phone'), NULL::TEXT, 'viewer level-2 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'email'), NULL::TEXT, 'viewer level-2 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'zalo'), NULL::TEXT, 'viewer level-2 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'facebook'), NULL::TEXT, 'viewer level-2 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'address'), NULL::TEXT, 'viewer level-2 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'notes'), NULL::TEXT, 'viewer level-2 notes are masked');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000002';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'),
  'linked viewer can see their privacy-level-2 person'
);
SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000004'),
  'linked viewer sees complete basic fields for their privacy-level-2 person'
);
SELECT ok(
  pg_temp.relationship_projection_matches(
    ARRAY[
      '40000000-0000-0000-0000-000000000001'::UUID,
      '40000000-0000-0000-0000-000000000002'::UUID
    ],
    ARRAY[
      '50000000-0000-0000-0000-000000000001'::UUID,
      '50000000-0000-0000-0000-000000000002'::UUID
    ]
  ),
  'linked viewer sees exactly the permitted family and child relationship rows'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'phone'), '0900000004', 'linked viewer sees their phone');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'email'), 'linked-private@example.test', 'linked viewer sees their email');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'zalo'), 'linked-private-zalo', 'linked viewer sees their zalo');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'facebook'), 'https://example.test/linked-private', 'linked viewer sees their facebook');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'address'), '4 Test Lane', 'linked viewer sees their address');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'notes'), 'private linked notes', 'linked viewer sees their notes');
SELECT ok(
  pg_temp.person_is_visible('10000000-0000-0000-0000-000000000005'),
  'linked viewer can see basic fields for another privacy-level-2 person'
);
SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000005'),
  'linked viewer sees complete basic fields for another privacy-level-2 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'phone'), NULL::TEXT, 'linked viewer outside level-2 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'email'), NULL::TEXT, 'linked viewer outside level-2 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'zalo'), NULL::TEXT, 'linked viewer outside level-2 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'facebook'), NULL::TEXT, 'linked viewer outside level-2 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'address'), NULL::TEXT, 'linked viewer outside level-2 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'notes'), NULL::TEXT, 'linked viewer outside level-2 notes are masked');
SELECT ok(
  pg_temp.security_rejected($sql$
    UPDATE public.people
    SET notes = 'linked viewer direct edit must be rejected'
    WHERE id = '10000000-0000-0000-0000-000000000004'
  $sql$),
  'linked viewer cannot directly edit their person row'
);

RESET ROLE;
UPDATE public.people
SET notes = 'private linked notes'
WHERE id = '10000000-0000-0000-0000-000000000004';

SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000003';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'),
  'scoped editor can see an in-subtree privacy-level-2 person'
);
SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000004'),
  'scoped editor sees complete basic fields for an in-subtree privacy-level-2 person'
);
SELECT ok(
  pg_temp.relationship_projection_matches(
    ARRAY[
      '40000000-0000-0000-0000-000000000001'::UUID,
      '40000000-0000-0000-0000-000000000002'::UUID
    ],
    ARRAY[
      '50000000-0000-0000-0000-000000000001'::UUID,
      '50000000-0000-0000-0000-000000000002'::UUID
    ]
  ),
  'scoped editor sees exactly the permitted family and child relationship rows'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'phone'), '0900000004', 'scoped editor sees in-subtree level-2 phone');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'email'), 'linked-private@example.test', 'scoped editor sees in-subtree level-2 email');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'zalo'), 'linked-private-zalo', 'scoped editor sees in-subtree level-2 zalo');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'facebook'), 'https://example.test/linked-private', 'scoped editor sees in-subtree level-2 facebook');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'address'), '4 Test Lane', 'scoped editor sees in-subtree level-2 address');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'notes'), 'private linked notes', 'scoped editor sees in-subtree level-2 notes');

SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000005'),
  'scoped editor sees complete basic fields for an outside privacy-level-2 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'phone'), NULL::TEXT, 'scoped editor outside level-2 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'email'), NULL::TEXT, 'scoped editor outside level-2 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'zalo'), NULL::TEXT, 'scoped editor outside level-2 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'facebook'), NULL::TEXT, 'scoped editor outside level-2 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'address'), NULL::TEXT, 'scoped editor outside level-2 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'notes'), NULL::TEXT, 'scoped editor outside level-2 notes are masked');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000004';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000005'),
  'global editor sees complete basic fields for a privacy-level-2 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'phone'), '0900000005', 'global editor sees level-2 phone');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'email'), 'outside-private@example.test', 'global editor sees level-2 email');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'zalo'), 'outside-private-zalo', 'global editor sees level-2 zalo');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'facebook'), 'https://example.test/outside-private', 'global editor sees level-2 facebook');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'address'), '5 Test Lane', 'global editor sees level-2 address');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'notes'), 'outside private notes', 'global editor sees level-2 notes');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000005';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000005'),
  'admin sees complete basic fields for a privacy-level-2 person'
);
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'phone'), '0900000005', 'admin sees level-2 phone');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'email'), 'outside-private@example.test', 'admin sees level-2 email');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'zalo'), 'outside-private-zalo', 'admin sees level-2 zalo');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'facebook'), 'https://example.test/outside-private', 'admin sees level-2 facebook');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'address'), '5 Test Lane', 'admin sees level-2 address');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000005')->>'notes'), 'outside private notes', 'admin sees level-2 notes');

RESET ROLE;

-- As postgres, temporarily deactivate otherwise privileged fixtures. Each
-- keeps its scoped/global/admin authority shape so inactive status is the only
-- reason it falls back to guest privacy. The outer transaction rolls this back.
UPDATE public.profiles
SET role = 'editor',
    linked_person = NULL,
    edit_root_person_id = '10000000-0000-0000-0000-000000000003',
    is_verified = false,
    is_suspended = false
WHERE user_id = '20000000-0000-0000-0000-000000000003';

UPDATE public.profiles
SET role = 'editor',
    linked_person = NULL,
    edit_root_person_id = NULL,
    is_verified = false,
    is_suspended = false
WHERE user_id = '20000000-0000-0000-0000-000000000004';

UPDATE public.profiles
SET role = 'admin',
    linked_person = NULL,
    edit_root_person_id = NULL,
    is_verified = true,
    is_suspended = true
WHERE user_id = '20000000-0000-0000-0000-000000000005';

-- Also self-link both inactive viewer fixtures to person 4. Inactive status
-- must override the link; this setup is covered by the same outer rollback.
UPDATE public.profiles
SET linked_person = '10000000-0000-0000-0000-000000000004'
WHERE user_id IN (
  '20000000-0000-0000-0000-000000000006',
  '20000000-0000-0000-0000-000000000007'
);

SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000003';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.guest_privacy_contract(),
  'unverified scoped editor is reduced to the guest privacy contract'
);
SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.update_person_secure(
      '10000000-0000-0000-0000-000000000004',
      '{"occupation":"inactive scoped mutation must be rejected"}'::jsonb
    )
  $sql$),
  'unverified scoped editor cannot mutate an in-scope person through the secure RPC'
);

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000004';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.guest_privacy_contract(),
  'unverified global editor is reduced to the guest privacy contract'
);
SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.update_person_secure(
      '10000000-0000-0000-0000-000000000005',
      '{"occupation":"inactive global mutation must be rejected"}'::jsonb
    )
  $sql$),
  'unverified global editor cannot mutate a person through the secure RPC'
);

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000005';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.guest_privacy_contract(),
  'suspended admin is reduced to the guest privacy contract'
);
SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.admin_update_user_role(
      '20000000-0000-0000-0000-000000000001',
      'editor'
    )
  $sql$),
  'suspended admin cannot invoke the admin role mutation RPC'
);

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000006';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT phone, email, zalo, facebook, address, notes
    FROM public.people
    WHERE id = '10000000-0000-0000-0000-000000000004'
  $sql$),
  'unverified user cannot read sensitive columns from the base people table'
);
SELECT ok(NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000003'), 'unverified user cannot see privacy-level-1 people');
SELECT ok(NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'), 'unverified user cannot see privacy-level-2 people');
SELECT ok(pg_temp.person_is_visible('10000000-0000-0000-0000-000000000001'), 'unverified user retains guest visibility');
SELECT ok(pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000001'), 'unverified user sees complete guest-level basic fields');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'phone'), NULL::TEXT, 'unverified level-0 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'email'), NULL::TEXT, 'unverified level-0 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'zalo'), NULL::TEXT, 'unverified level-0 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'facebook'), NULL::TEXT, 'unverified level-0 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'address'), NULL::TEXT, 'unverified level-0 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'notes'), NULL::TEXT, 'unverified level-0 notes are masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'phone'), NULL::TEXT, 'unverified level-2 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'email'), NULL::TEXT, 'unverified level-2 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'zalo'), NULL::TEXT, 'unverified level-2 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'facebook'), NULL::TEXT, 'unverified level-2 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'address'), NULL::TEXT, 'unverified level-2 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'notes'), NULL::TEXT, 'unverified level-2 notes are masked');

RESET ROLE;
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000007';
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT phone, email, zalo, facebook, address, notes
    FROM public.people
    WHERE id = '10000000-0000-0000-0000-000000000004'
  $sql$),
  'suspended user cannot read sensitive columns from the base people table'
);
SELECT ok(NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000003'), 'suspended user cannot see privacy-level-1 people');
SELECT ok(NOT pg_temp.person_is_visible('10000000-0000-0000-0000-000000000004'), 'suspended user cannot see privacy-level-2 people');
SELECT ok(pg_temp.person_is_visible('10000000-0000-0000-0000-000000000001'), 'suspended user retains guest visibility');
SELECT ok(pg_temp.basic_person_fields_present('10000000-0000-0000-0000-000000000001'), 'suspended user sees complete guest-level basic fields');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'phone'), NULL::TEXT, 'suspended level-0 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'email'), NULL::TEXT, 'suspended level-0 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'zalo'), NULL::TEXT, 'suspended level-0 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'facebook'), NULL::TEXT, 'suspended level-0 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'address'), NULL::TEXT, 'suspended level-0 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000001')->>'notes'), NULL::TEXT, 'suspended level-0 notes are masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'phone'), NULL::TEXT, 'suspended level-2 phone is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'email'), NULL::TEXT, 'suspended level-2 email is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'zalo'), NULL::TEXT, 'suspended level-2 zalo is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'facebook'), NULL::TEXT, 'suspended level-2 facebook is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'address'), NULL::TEXT, 'suspended level-2 address is masked');
SELECT is((pg_temp.visible_person_sensitive('10000000-0000-0000-0000-000000000004')->>'notes'), NULL::TEXT, 'suspended level-2 notes are masked');

SELECT * FROM finish();
ROLLBACK;
