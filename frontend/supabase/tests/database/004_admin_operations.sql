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

SELECT plan(24);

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
RESET ROLE;
SELECT is(
  (
    SELECT occupation
    FROM public.people
    WHERE id = '10000000-0000-0000-0000-000000000005'
  ),
  'admin update',
  'admin secure update persists the target occupation'
);
UPDATE public.people
SET occupation = 'Doctor'
WHERE id = '10000000-0000-0000-0000-000000000005';
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $sql$
    SELECT public.admin_update_user_role(
      '20000000-0000-0000-0000-000000000001',
      'editor'
    )
  $sql$,
  'admin can update a user role through the admin RPC'
);
RESET ROLE;
SELECT is(
  (
    SELECT role
    FROM public.profiles
    WHERE user_id = '20000000-0000-0000-0000-000000000001'
  ),
  'editor',
  'admin role RPC persists the requested role'
);
UPDATE public.profiles
SET role = 'viewer'
WHERE user_id = '20000000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $sql$
    SELECT public.admin_set_user_status(
      '20000000-0000-0000-0000-000000000006',
      true,
      true,
      'pgTAP admin status mutation'
    )
  $sql$,
  'admin can update verification and suspension status'
);
RESET ROLE;
SELECT results_eq(
  $sql$
    SELECT is_verified, is_suspended, suspended_reason
    FROM public.profiles
    WHERE user_id = '20000000-0000-0000-0000-000000000006'
  $sql$,
  $sql$VALUES (true, true, 'pgTAP admin status mutation'::text)$sql$,
  'admin status RPC persists verified, suspended, and reason fields'
);
UPDATE public.profiles
SET
  is_verified = false,
  is_suspended = false,
  verified_at = NULL,
  verified_by = NULL,
  suspended_at = NULL,
  suspended_reason = NULL
WHERE user_id = '20000000-0000-0000-0000-000000000006';
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $sql$
    SELECT public.admin_set_user_mapping(
      '20000000-0000-0000-0000-000000000001',
      '10000000-0000-0000-0000-000000000004',
      '10000000-0000-0000-0000-000000000003'
    )
  $sql$,
  'admin can update linked-person and editor-scope mapping'
);
RESET ROLE;
SELECT results_eq(
  $sql$
    SELECT linked_person, edit_root_person_id
    FROM public.profiles
    WHERE user_id = '20000000-0000-0000-0000-000000000001'
  $sql$,
  $sql$
    VALUES (
      '10000000-0000-0000-0000-000000000004'::uuid,
      '10000000-0000-0000-0000-000000000003'::uuid
    )
  $sql$,
  'admin mapping RPC persists linked person and editor scope'
);
UPDATE public.profiles
SET linked_person = NULL, edit_root_person_id = NULL
WHERE user_id = '20000000-0000-0000-0000-000000000001';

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
RESET ROLE;
SELECT is(
  (
    SELECT occupation
    FROM public.people
    WHERE id = '10000000-0000-0000-0000-000000000005'
  ),
  'global editor update',
  'global editor secure update persists the target occupation'
);
UPDATE public.people
SET occupation = 'Doctor'
WHERE id = '10000000-0000-0000-0000-000000000005';
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $sql$
    SELECT public.create_root_person(
      '{"handle":"test-global-root","display_name":"Global Editor Root","gender":1,"generation":1}'::jsonb
    )
  $sql$,
  'global editor can create an unanchored root person'
);
RESET ROLE;
SELECT results_eq(
  $sql$
    SELECT handle::text, display_name::text, generation
    FROM public.people
    WHERE handle = 'test-global-root'
  $sql$,
  $sql$VALUES ('test-global-root'::text, 'Global Editor Root'::text, 1)$sql$,
  'global editor root RPC persists the requested root person'
);
SET LOCAL ROLE authenticated;

SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.admin_update_user_role(
      '20000000-0000-0000-0000-000000000001',
      'editor'
    )
  $sql$),
  'global editor cannot perform admin-only user operations'
);

-- Contribution review executes create/update/delete and changes status only
-- after the trusted mutation succeeds. These rows are inserted as the test
-- owner so the contract exercises the reviewer RPC, not a direct client write
-- path (which is revoked in security_lockdown).
RESET ROLE;
INSERT INTO public.contributions (
  id, author_id, target_person, change_type, changes, reason, status
) VALUES (
  '60000000-0000-0000-0000-000000000001',
  '30000000-0000-0000-0000-000000000001',
  '10000000-0000-0000-0000-000000000001',
  'create',
  '{"handle":"review-created-root","display_name":"Review Created Root","gender":1,"generation":1}'::jsonb,
  'pgTAP create approval',
  'pending'
), (
  '60000000-0000-0000-0000-000000000002',
  '30000000-0000-0000-0000-000000000001',
  '10000000-0000-0000-0000-000000000005',
  'delete',
  '{}'::jsonb,
  'pgTAP delete approval',
  'pending'
), (
  '60000000-0000-0000-0000-000000000003',
  '30000000-0000-0000-0000-000000000001',
  '10000000-0000-0000-0000-000000000001',
  'update',
  '{"privacy_level":99,"occupation":"must rollback"}'::jsonb,
  'pgTAP fault injection',
  'pending'
);
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000005';
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $sql$ SELECT public.admin_review_contribution(
    '60000000-0000-0000-0000-000000000001', 'approved', 'create applied'
  ) $sql$,
  'admin approval applies a create contribution atomically'
);
RESET ROLE;
SELECT is(
  (SELECT status FROM public.contributions WHERE id = '60000000-0000-0000-0000-000000000001'),
  'approved',
  'create contribution status is persisted after its mutation'
);
SELECT ok(
  EXISTS (SELECT 1 FROM public.people WHERE handle = 'review-created-root'),
  'approved create contribution inserts the requested root person'
);
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $sql$ SELECT public.admin_review_contribution(
    '60000000-0000-0000-0000-000000000002', 'approved', 'delete applied'
  ) $sql$,
  'admin approval applies a delete contribution atomically'
);
RESET ROLE;
SELECT is(
  (SELECT status FROM public.contributions WHERE id = '60000000-0000-0000-0000-000000000002'),
  'approved',
  'delete contribution status survives target deletion'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM public.people WHERE id = '10000000-0000-0000-0000-000000000005'),
  'approved delete contribution removes the requested person'
);
SELECT ok(
  (SELECT target_person IS NULL FROM public.contributions WHERE id = '60000000-0000-0000-0000-000000000002'),
  'delete contribution keeps history with a null target after cascade prevention'
);
SET LOCAL request.jwt.claim.sub = '20000000-0000-0000-0000-000000000005';
SET LOCAL ROLE authenticated;
SELECT ok(
  pg_temp.security_rejected($sql$
    SELECT public.admin_review_contribution(
      '60000000-0000-0000-0000-000000000001', 'approved', 'duplicate review'
    )
  $sql$),
  'a reviewed contribution cannot be approved twice'
);

SELECT throws_ok(
  $sql$ SELECT public.admin_review_contribution(
    '60000000-0000-0000-0000-000000000003', 'approved', 'fault injection'
  ) $sql$,
  'P0001',
  'privacy_level must be an integer from 0 through 2',
  'failed contribution mutation raises and rolls back the review'
);
RESET ROLE;
SELECT is(
  (SELECT status FROM public.contributions WHERE id = '60000000-0000-0000-0000-000000000003'),
  'pending',
  'failed contribution review leaves status pending'
);
SELECT isnt(
  (SELECT occupation FROM public.people WHERE id = '10000000-0000-0000-0000-000000000001'),
  'must rollback',
  'failed contribution review leaves the person unchanged'
);

SELECT * FROM finish();
ROLLBACK;
