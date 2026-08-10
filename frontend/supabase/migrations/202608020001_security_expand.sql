-- AncestorTree production hardening (expand phase).
-- This migration is intentionally additive.  The lockdown migration that
-- follows is applied only after the application has been deployed and
-- smoke-tested against these views/RPCs.

BEGIN;

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

ALTER TABLE public.people ADD COLUMN IF NOT EXISTS avatar_path text;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS avatar_path text;
ALTER TABLE public.media ADD COLUMN IF NOT EXISTS storage_path text;
ALTER TABLE public.clan_documents ADD COLUMN IF NOT EXISTS file_path text;

-- Keep contribution history when an approved delete removes its target.  The
-- review RPC records the approval after the person mutation, so a cascading
-- FK would delete the contribution row before its status could be persisted.
DO $$
DECLARE target_fk text;
BEGIN
  SELECT c.conname
  INTO target_fk
  FROM pg_catalog.pg_constraint c
  WHERE c.conrelid = 'public.contributions'::regclass
    AND c.confrelid = 'public.people'::regclass
    AND c.contype = 'f'
  LIMIT 1;
  IF target_fk IS NOT NULL THEN
    EXECUTE format('ALTER TABLE public.contributions DROP CONSTRAINT %I', target_fk);
  END IF;
  ALTER TABLE public.contributions
    ADD CONSTRAINT contributions_target_person_fkey
    FOREIGN KEY (target_person) REFERENCES public.people(id) ON DELETE SET NULL;
END;
$$;

-- Privacy values are part of the authorization contract, not presentation
-- metadata.  Normalize legacy NULLs, then enforce the closed 0..2 domain.
UPDATE public.people SET privacy_level = 0 WHERE privacy_level IS NULL;
ALTER TABLE public.people ALTER COLUMN privacy_level SET DEFAULT 0;
ALTER TABLE public.people ALTER COLUMN privacy_level SET NOT NULL;
DO $migration$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_constraint constraint_row
    WHERE constraint_row.conrelid = 'public.people'::regclass
      AND constraint_row.conname = 'people_privacy_level_check'
  ) THEN
    ALTER TABLE public.people
      ADD CONSTRAINT people_privacy_level_check
      CHECK (privacy_level BETWEEN 0 AND 2);
  END IF;
END;
$migration$;
ALTER TABLE public.people
  VALIDATE CONSTRAINT people_privacy_level_check;

-- Preserve externally hosted URLs, but derive an object path for Supabase
-- URLs so the application can resolve signed URLs after lockdown.
UPDATE public.people
SET avatar_path = substring(avatar_url from '/storage/v1/object/public/[^/]+/(.*)$')
WHERE avatar_path IS NULL
  AND avatar_url IS NOT NULL
  AND avatar_url LIKE '%/storage/v1/object/public/%';

UPDATE public.profiles
SET avatar_path = substring(avatar_url from '/storage/v1/object/public/[^/]+/(.*)$')
WHERE avatar_path IS NULL
  AND avatar_url IS NOT NULL
  AND avatar_url LIKE '%/storage/v1/object/public/%';

UPDATE public.media
SET storage_path = substring(url from '/storage/v1/object/public/media/(.*)$')
WHERE storage_path IS NULL
  AND url IS NOT NULL
  AND url LIKE '%/storage/v1/object/public/media/%';

UPDATE public.clan_documents
SET file_path = substring(file_url from '/storage/v1/object/public/documents/(.*)$')
WHERE file_path IS NULL
  AND file_url IS NOT NULL
  AND file_url LIKE '%/storage/v1/object/public/documents/%';

-- Older admin uploads used the media bucket with a documents/ prefix. Keep
-- their object path so the storage lockdown can authorize them by document
-- visibility while the client signs them from the legacy media bucket.
UPDATE public.clan_documents
SET file_path = substring(file_url from '/storage/v1/object/public/media/(.*)$')
WHERE file_path IS NULL
  AND file_url IS NOT NULL
  AND file_url LIKE '%/storage/v1/object/public/media/%';

CREATE TABLE IF NOT EXISTS public.admin_audit_log (
  id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
  actor_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  action text NOT NULL,
  status text NOT NULL CHECK (status IN ('started', 'succeeded', 'failed')),
  counts jsonb NOT NULL DEFAULT '{}'::jsonb,
  error_code text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS admin_audit_log_actor_created_idx
  ON public.admin_audit_log (actor_user_id, created_at DESC);

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'backups', 'backups', false, 524288000,
  ARRAY['application/json', 'application/octet-stream', 'application/gzip']
)
ON CONFLICT (id) DO UPDATE SET
  name = EXCLUDED.name,
  public = false,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- The old recursive function is replaced with a relationship-aware traversal:
-- spouses are part of the editable subtree once linked to an in-scope person.
CREATE OR REPLACE FUNCTION public.is_person_in_subtree(root_id uuid, target_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  WITH RECURSIVE relationship_edges(source_id, target_id) AS (
    -- Spouses are mutually in scope once either side is in scope.
    SELECT family.father_id, family.mother_id
    FROM public.families AS family
    WHERE family.father_id IS NOT NULL
      AND family.mother_id IS NOT NULL
    UNION ALL
    SELECT family.mother_id, family.father_id
    FROM public.families AS family
    WHERE family.father_id IS NOT NULL
      AND family.mother_id IS NOT NULL
    UNION ALL
    -- A parent's subtree includes every child linked to that family.
    SELECT family.father_id, child.person_id
    FROM public.families AS family
    JOIN public.children AS child ON child.family_id = family.id
    WHERE family.father_id IS NOT NULL
    UNION ALL
    SELECT family.mother_id, child.person_id
    FROM public.families AS family
    JOIN public.children AS child ON child.family_id = family.id
    WHERE family.mother_id IS NOT NULL
  ),
  scope(id) AS (
    SELECT root_id
    UNION
    SELECT edge.target_id
    FROM scope AS current_scope
    JOIN relationship_edges AS edge ON edge.source_id = current_scope.id
  )
  SELECT EXISTS (
       SELECT 1
       FROM public.profiles active_profile
       WHERE active_profile.user_id = auth.uid()
         AND coalesce(active_profile.is_verified, false)
         AND NOT coalesce(active_profile.is_suspended, false)
     )
     AND root_id IS NOT NULL
     AND target_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM scope WHERE id = target_id);
$$;

CREATE OR REPLACE FUNCTION public.is_active_member()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.user_id = auth.uid()
      AND coalesce(p.is_verified, false)
      AND NOT coalesce(p.is_suspended, false)
  );
$$;

CREATE OR REPLACE FUNCTION public.is_current_user_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.user_id = auth.uid()
      AND p.role = 'admin'
      AND coalesce(p.is_verified, false)
      AND NOT coalesce(p.is_suspended, false)
  );
$$;

CREATE OR REPLACE FUNCTION public.is_current_user_editor()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.user_id = auth.uid()
      AND p.role IN ('admin', 'editor')
      AND coalesce(p.is_verified, false)
      AND NOT coalesce(p.is_suspended, false)
  );
$$;

CREATE OR REPLACE FUNCTION public.current_profile_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT p.id FROM public.profiles p WHERE p.user_id = auth.uid();
$$;

CREATE OR REPLACE FUNCTION public.can_edit_person(target_person_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.user_id = auth.uid()
      AND coalesce(p.is_verified, false)
      AND NOT coalesce(p.is_suspended, false)
      AND (
        p.role = 'admin'
        OR (p.role = 'editor' AND p.edit_root_person_id IS NULL)
        OR (p.role = 'editor' AND p.edit_root_person_id IS NOT NULL
            AND public.is_person_in_subtree(p.edit_root_person_id, target_person_id))
      )
  );
$$;

CREATE OR REPLACE FUNCTION public.can_view_sensitive_person(target_person_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.people person
    LEFT JOIN public.profiles actor ON actor.user_id = auth.uid()
    WHERE person.id = target_person_id
      AND coalesce(actor.is_verified, false)
      AND NOT coalesce(actor.is_suspended, false)
      AND (
        person.privacy_level <= 1
        OR actor.role = 'admin'
        OR (actor.role = 'editor' AND actor.edit_root_person_id IS NULL)
        OR (actor.role = 'editor' AND actor.edit_root_person_id IS NOT NULL
            AND public.is_person_in_subtree(actor.edit_root_person_id, person.id))
        OR actor.linked_person = person.id
      )
  );
$$;

CREATE OR REPLACE FUNCTION public.get_my_profile()
RETURNS SETOF public.profiles
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT p.* FROM public.profiles p WHERE p.user_id = auth.uid();
$$;

CREATE OR REPLACE FUNCTION public.update_own_profile(
  full_name text DEFAULT NULL,
  avatar_url text DEFAULT NULL,
  avatar_path text DEFAULT NULL
)
RETURNS public.profiles
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE result public.profiles;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'authentication required' USING ERRCODE = '42501';
  END IF;
  IF NOT public.is_active_member() THEN
    RAISE EXCEPTION 'active member required' USING ERRCODE = '42501';
  END IF;
  UPDATE public.profiles p
  SET full_name = COALESCE(update_own_profile.full_name, p.full_name),
      avatar_url = update_own_profile.avatar_url,
      avatar_path = update_own_profile.avatar_path,
      updated_at = now()
  WHERE p.user_id = auth.uid()
  RETURNING p.* INTO result;
  IF NOT FOUND THEN RAISE EXCEPTION 'profile not found' USING ERRCODE = 'P0001'; END IF;
  RETURN result;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_list_profiles()
RETURNS SETOF public.profiles
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
BEGIN
  IF NOT public.is_current_user_admin() THEN
    RAISE EXCEPTION 'admin role required' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY SELECT p.* FROM public.profiles p ORDER BY p.created_at DESC;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_update_user_role(user_id uuid, role text)
RETURNS public.profiles
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE result public.profiles;
BEGIN
  IF NOT public.is_current_user_admin() THEN RAISE EXCEPTION 'admin role required' USING ERRCODE = '42501'; END IF;
  IF role NOT IN ('admin', 'editor', 'viewer') THEN RAISE EXCEPTION 'invalid role'; END IF;
  UPDATE public.profiles p SET role = admin_update_user_role.role, updated_at = now()
  WHERE p.user_id = admin_update_user_role.user_id RETURNING p.* INTO result;
  IF NOT FOUND THEN RAISE EXCEPTION 'profile not found'; END IF;
  RETURN result;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_user_status(user_id uuid, verified boolean, suspended boolean, reason text)
RETURNS public.profiles
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE result public.profiles;
BEGIN
  IF NOT public.is_current_user_admin() THEN RAISE EXCEPTION 'admin role required' USING ERRCODE = '42501'; END IF;
  UPDATE public.profiles p
  SET is_verified = admin_set_user_status.verified,
      is_suspended = admin_set_user_status.suspended,
      verified_at = CASE WHEN admin_set_user_status.verified THEN coalesce(p.verified_at, now()) ELSE NULL END,
      verified_by = CASE WHEN admin_set_user_status.verified THEN auth.uid() ELSE NULL END,
      suspended_at = CASE WHEN admin_set_user_status.suspended THEN coalesce(p.suspended_at, now()) ELSE NULL END,
      suspended_reason = CASE WHEN admin_set_user_status.suspended THEN admin_set_user_status.reason ELSE NULL END,
      updated_at = now()
  WHERE p.user_id = admin_set_user_status.user_id RETURNING p.* INTO result;
  IF NOT FOUND THEN RAISE EXCEPTION 'profile not found'; END IF;
  RETURN result;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_user_mapping(user_id uuid, linked_person_id uuid, edit_root_id uuid)
RETURNS public.profiles
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE result public.profiles;
BEGIN
  IF NOT public.is_current_user_admin() THEN RAISE EXCEPTION 'admin role required' USING ERRCODE = '42501'; END IF;
  IF linked_person_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.people WHERE id = linked_person_id) THEN RAISE EXCEPTION 'linked person not found'; END IF;
  IF edit_root_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.people WHERE id = edit_root_id) THEN RAISE EXCEPTION 'edit root person not found'; END IF;
  UPDATE public.profiles p SET linked_person = admin_set_user_mapping.linked_person_id,
      edit_root_person_id = admin_set_user_mapping.edit_root_id, updated_at = now()
  WHERE p.user_id = admin_set_user_mapping.user_id RETURNING p.* INTO result;
  IF NOT FOUND THEN RAISE EXCEPTION 'profile not found'; END IF;
  RETURN result;
END;
$$;

CREATE OR REPLACE FUNCTION public.assert_person_payload(payload jsonb)
RETURNS void
LANGUAGE plpgsql
IMMUTABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE requested_privacy_level integer;
BEGIN
  IF payload IS NULL OR jsonb_typeof(payload) <> 'object' THEN RAISE EXCEPTION 'person payload must be an object'; END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_object_keys(payload) AS key
    WHERE key NOT IN ('handle','display_name','first_name','middle_name','surname','pen_name','taboo_name','gender','generation','chi',
      'birth_date','birth_year','birth_place','death_date','death_year','death_place','death_lunar','is_living',
      'is_patrilineal','phone','email','zalo','facebook','address','hometown','occupation','biography','notes',
      'avatar_url','avatar_path','privacy_level')
  ) THEN RAISE EXCEPTION 'person payload contains a forbidden field'; END IF;

  IF payload ? 'privacy_level' THEN
    IF jsonb_typeof(payload->'privacy_level') <> 'number' THEN
      RAISE EXCEPTION 'privacy_level must be an integer from 0 through 2';
    END IF;
    IF (payload->>'privacy_level') !~ '^[0-2]$' THEN
      RAISE EXCEPTION 'privacy_level must be an integer from 0 through 2';
    END IF;
    BEGIN
      requested_privacy_level := (payload->>'privacy_level')::integer;
    EXCEPTION
      WHEN invalid_text_representation OR numeric_value_out_of_range THEN
        RAISE EXCEPTION 'privacy_level must be an integer from 0 through 2';
    END;
    IF requested_privacy_level NOT BETWEEN 0 AND 2 THEN
      RAISE EXCEPTION 'privacy_level must be an integer from 0 through 2';
    END IF;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.insert_person_from_json(payload jsonb)
RETURNS public.people
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE result public.people;
BEGIN
  PERFORM public.assert_person_payload(payload);
  INSERT INTO public.people (
    handle, display_name, first_name, middle_name, surname, pen_name, taboo_name, gender, generation, chi,
    birth_date, birth_year, birth_place, death_date, death_year, death_place, death_lunar,
    is_living, is_patrilineal, phone, email, zalo, facebook, address, hometown, occupation,
    biography, notes, avatar_url, avatar_path, privacy_level
  ) VALUES (
    COALESCE(NULLIF(payload->>'handle',''), 'person-' || replace(uuid_generate_v4()::text, '-','')),
    COALESCE(NULLIF(payload->>'display_name',''), 'Chưa đặt tên'),
    NULLIF(payload->>'first_name',''), NULLIF(payload->>'middle_name',''), NULLIF(payload->>'surname',''),
    NULLIF(payload->>'pen_name',''), NULLIF(payload->>'taboo_name',''),
    NULLIF(payload->>'gender','')::smallint, COALESCE(NULLIF(payload->>'generation','')::integer, 1),
    NULLIF(payload->>'chi','')::integer, NULLIF(payload->>'birth_date','')::date,
    NULLIF(payload->>'birth_year','')::integer, NULLIF(payload->>'birth_place',''),
    NULLIF(payload->>'death_date','')::date, NULLIF(payload->>'death_year','')::integer,
    NULLIF(payload->>'death_place',''), NULLIF(payload->>'death_lunar',''),
    COALESCE((payload->>'is_living')::boolean, true), COALESCE((payload->>'is_patrilineal')::boolean, true),
    NULLIF(payload->>'phone',''), NULLIF(payload->>'email',''), NULLIF(payload->>'zalo',''),
    NULLIF(payload->>'facebook',''), NULLIF(payload->>'address',''), NULLIF(payload->>'hometown',''),
    NULLIF(payload->>'occupation',''), NULLIF(payload->>'biography',''), NULLIF(payload->>'notes',''),
    NULLIF(payload->>'avatar_url',''), NULLIF(payload->>'avatar_path',''),
    COALESCE(NULLIF(payload->>'privacy_level','')::smallint, 0)
  ) RETURNING * INTO result;
  RETURN result;
END;
$$;

CREATE OR REPLACE FUNCTION public.create_root_person(person_data jsonb)
RETURNS public.people
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE result public.people;
BEGIN
  IF NOT (public.is_current_user_admin() OR EXISTS (
    SELECT 1 FROM public.profiles p WHERE p.user_id = auth.uid() AND p.role = 'editor'
      AND p.edit_root_person_id IS NULL AND p.is_verified AND NOT p.is_suspended
  )) THEN RAISE EXCEPTION 'global editor or admin role required' USING ERRCODE = '42501'; END IF;
  SELECT public.insert_person_from_json(person_data) INTO result;
  RETURN result;
END;
$$;

CREATE OR REPLACE FUNCTION public.create_child_person(person_data jsonb, father_id uuid, mother_id uuid)
RETURNS public.people
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE result public.people; v_family_id uuid; family_handle text; father_gender smallint; mother_gender smallint;
BEGIN
  IF create_child_person.father_id IS NULL AND create_child_person.mother_id IS NULL THEN
    RAISE EXCEPTION 'at least one parent anchor is required';
  END IF;
  IF create_child_person.father_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.people p WHERE p.id = create_child_person.father_id) THEN
    RAISE EXCEPTION 'father not found';
  END IF;
  IF create_child_person.mother_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.people p WHERE p.id = create_child_person.mother_id) THEN
    RAISE EXCEPTION 'mother not found';
  END IF;
  SELECT p.gender INTO father_gender FROM public.people p WHERE p.id = create_child_person.father_id;
  SELECT p.gender INTO mother_gender FROM public.people p WHERE p.id = create_child_person.mother_id;
  IF create_child_person.father_id IS NOT NULL AND father_gender IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'father must be male';
  END IF;
  IF create_child_person.mother_id IS NOT NULL AND mother_gender IS DISTINCT FROM 2 THEN
    RAISE EXCEPTION 'mother must be female';
  END IF;
  IF (create_child_person.father_id IS NOT NULL
      AND NOT public.can_edit_person(create_child_person.father_id))
     OR (create_child_person.mother_id IS NOT NULL
         AND NOT public.can_edit_person(create_child_person.mother_id)) THEN
    RAISE EXCEPTION 'parent is outside the editable subtree' USING ERRCODE = '42501';
  END IF;
  SELECT public.insert_person_from_json(person_data) INTO result;
  SELECT f.id INTO v_family_id FROM public.families f
  WHERE f.father_id IS NOT DISTINCT FROM create_child_person.father_id
    AND f.mother_id IS NOT DISTINCT FROM create_child_person.mother_id
  ORDER BY f.created_at LIMIT 1;
  IF v_family_id IS NULL THEN
    family_handle := 'family-' || replace(uuid_generate_v4()::text, '-','');
    INSERT INTO public.families(handle, father_id, mother_id)
    VALUES (family_handle, create_child_person.father_id, create_child_person.mother_id)
    RETURNING id INTO v_family_id;
  END IF;
  INSERT INTO public.children(family_id, person_id, sort_order)
  VALUES (
    v_family_id,
    result.id,
    coalesce((
      SELECT max(c.sort_order) + 1
      FROM public.children c
      WHERE c.family_id = v_family_id
    ), 0)
  );
  RETURN result;
END;
$$;

CREATE OR REPLACE FUNCTION public.create_spouse_person(person_data jsonb, anchor_person_id uuid)
RETURNS public.people
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE result public.people; anchor_gender smallint; spouse_gender smallint; family_id uuid;
BEGIN
  IF NOT public.can_edit_person(anchor_person_id) THEN RAISE EXCEPTION 'anchor is outside the editable subtree' USING ERRCODE = '42501'; END IF;
  SELECT gender INTO anchor_gender FROM public.people WHERE id = anchor_person_id;
  IF anchor_gender IS NULL THEN RAISE EXCEPTION 'anchor not found'; END IF;
  SELECT public.insert_person_from_json(person_data) INTO result;
  spouse_gender := result.gender;
  IF spouse_gender IS NULL OR spouse_gender = anchor_gender THEN
    RAISE EXCEPTION 'spouse genders must differ';
  END IF;
  IF anchor_gender = 1 THEN
    INSERT INTO public.families(handle, father_id, mother_id) VALUES ('family-'||replace(uuid_generate_v4()::text,'-',''), anchor_person_id, result.id) RETURNING id INTO family_id;
  ELSE
    INSERT INTO public.families(handle, father_id, mother_id) VALUES ('family-'||replace(uuid_generate_v4()::text,'-',''), result.id, anchor_person_id) RETURNING id INTO family_id;
  END IF;
  RETURN result;
END;
$$;

CREATE OR REPLACE FUNCTION public.link_existing_child(family_id uuid, child_id uuid, sort_order integer)
RETURNS public.children
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE result public.children; f public.families; parent_id uuid;
BEGIN
  SELECT * INTO f FROM public.families WHERE id = family_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'family not found'; END IF;
  IF f.father_id IS NULL AND f.mother_id IS NULL THEN RAISE EXCEPTION 'family has no editable anchor'; END IF;
  IF f.father_id IS NOT NULL AND NOT public.can_edit_person(f.father_id) THEN RAISE EXCEPTION 'family is outside the editable subtree' USING ERRCODE = '42501'; END IF;
  IF f.mother_id IS NOT NULL AND NOT public.can_edit_person(f.mother_id) THEN RAISE EXCEPTION 'family is outside the editable subtree' USING ERRCODE = '42501'; END IF;
  IF NOT public.can_edit_person(child_id) THEN RAISE EXCEPTION 'child is outside the editable subtree' USING ERRCODE = '42501'; END IF;
  INSERT INTO public.children(family_id, person_id, sort_order) VALUES (family_id, child_id, coalesce(sort_order, 0)) RETURNING * INTO result;
  RETURN result;
END;
$$;

CREATE OR REPLACE FUNCTION public.link_existing_spouse(anchor_id uuid, spouse_id uuid)
RETURNS public.families
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE result public.families; anchor_gender smallint; spouse_gender smallint;
BEGIN
  IF NOT public.can_edit_person(anchor_id) OR NOT public.can_edit_person(spouse_id) THEN
    RAISE EXCEPTION 'spouse is outside the editable subtree' USING ERRCODE = '42501';
  END IF;
  SELECT gender INTO anchor_gender FROM public.people WHERE id = anchor_id;
  SELECT gender INTO spouse_gender FROM public.people WHERE id = spouse_id;
  IF anchor_gender IS NULL OR spouse_gender IS NULL THEN RAISE EXCEPTION 'spouse not found'; END IF;
  IF anchor_gender = spouse_gender THEN RAISE EXCEPTION 'spouse genders must differ'; END IF;
  IF anchor_gender = 1 THEN
    INSERT INTO public.families(handle, father_id, mother_id) VALUES ('family-'||replace(uuid_generate_v4()::text,'-',''), anchor_id, spouse_id) RETURNING * INTO result;
  ELSE
    INSERT INTO public.families(handle, father_id, mother_id) VALUES ('family-'||replace(uuid_generate_v4()::text,'-',''), spouse_id, anchor_id) RETURNING * INTO result;
  END IF;
  RETURN result;
END;
$$;

CREATE OR REPLACE FUNCTION public.update_person_secure(person_id uuid, patch jsonb)
RETURNS public.people
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE result public.people; incoming public.people;
BEGIN
  IF NOT public.can_edit_person(person_id) THEN RAISE EXCEPTION 'person is outside the editable subtree' USING ERRCODE = '42501'; END IF;
  PERFORM public.assert_person_payload(patch);
  SELECT * INTO incoming FROM jsonb_populate_record(NULL::public.people, patch);
  UPDATE public.people p SET
    display_name = CASE WHEN patch ? 'display_name' THEN incoming.display_name ELSE p.display_name END,
    first_name = CASE WHEN patch ? 'first_name' THEN incoming.first_name ELSE p.first_name END,
    middle_name = CASE WHEN patch ? 'middle_name' THEN incoming.middle_name ELSE p.middle_name END,
    surname = CASE WHEN patch ? 'surname' THEN incoming.surname ELSE p.surname END,
    pen_name = CASE WHEN patch ? 'pen_name' THEN incoming.pen_name ELSE p.pen_name END,
    taboo_name = CASE WHEN patch ? 'taboo_name' THEN incoming.taboo_name ELSE p.taboo_name END,
    gender = CASE WHEN patch ? 'gender' THEN incoming.gender ELSE p.gender END,
    generation = CASE WHEN patch ? 'generation' THEN incoming.generation ELSE p.generation END,
    chi = CASE WHEN patch ? 'chi' THEN incoming.chi ELSE p.chi END,
    birth_date = CASE WHEN patch ? 'birth_date' THEN incoming.birth_date ELSE p.birth_date END,
    birth_year = CASE WHEN patch ? 'birth_year' THEN incoming.birth_year ELSE p.birth_year END,
    birth_place = CASE WHEN patch ? 'birth_place' THEN incoming.birth_place ELSE p.birth_place END,
    death_date = CASE WHEN patch ? 'death_date' THEN incoming.death_date ELSE p.death_date END,
    death_year = CASE WHEN patch ? 'death_year' THEN incoming.death_year ELSE p.death_year END,
    death_place = CASE WHEN patch ? 'death_place' THEN incoming.death_place ELSE p.death_place END,
    death_lunar = CASE WHEN patch ? 'death_lunar' THEN incoming.death_lunar ELSE p.death_lunar END,
    is_living = CASE WHEN patch ? 'is_living' THEN incoming.is_living ELSE p.is_living END,
    is_patrilineal = CASE WHEN patch ? 'is_patrilineal' THEN incoming.is_patrilineal ELSE p.is_patrilineal END,
    phone = CASE WHEN patch ? 'phone' THEN incoming.phone ELSE p.phone END,
    email = CASE WHEN patch ? 'email' THEN incoming.email ELSE p.email END,
    zalo = CASE WHEN patch ? 'zalo' THEN incoming.zalo ELSE p.zalo END,
    facebook = CASE WHEN patch ? 'facebook' THEN incoming.facebook ELSE p.facebook END,
    address = CASE WHEN patch ? 'address' THEN incoming.address ELSE p.address END,
    hometown = CASE WHEN patch ? 'hometown' THEN incoming.hometown ELSE p.hometown END,
    occupation = CASE WHEN patch ? 'occupation' THEN incoming.occupation ELSE p.occupation END,
    biography = CASE WHEN patch ? 'biography' THEN incoming.biography ELSE p.biography END,
    notes = CASE WHEN patch ? 'notes' THEN incoming.notes ELSE p.notes END,
    avatar_url = CASE WHEN patch ? 'avatar_url' THEN incoming.avatar_url ELSE p.avatar_url END,
    avatar_path = CASE WHEN patch ? 'avatar_path' THEN incoming.avatar_path ELSE p.avatar_path END,
    privacy_level = CASE WHEN patch ? 'privacy_level' THEN incoming.privacy_level ELSE p.privacy_level END,
    updated_at = now()
  WHERE p.id = person_id RETURNING p.* INTO result;
  IF NOT FOUND THEN RAISE EXCEPTION 'person not found'; END IF;
  RETURN result;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_review_contribution(contribution_id uuid, status text, review_notes text)
RETURNS public.contributions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE result public.contributions; c public.contributions;
BEGIN
  IF NOT public.is_current_user_admin() THEN RAISE EXCEPTION 'admin role required' USING ERRCODE = '42501'; END IF;
  IF status NOT IN ('approved','rejected') THEN RAISE EXCEPTION 'invalid contribution status'; END IF;
  SELECT * INTO c FROM public.contributions WHERE id = contribution_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'contribution not found'; END IF;
  IF c.status IS DISTINCT FROM 'pending' THEN
    RAISE EXCEPTION 'contribution has already been reviewed' USING ERRCODE = '42501';
  END IF;
  IF status = 'approved' THEN
    IF c.change_type IS NULL OR c.change_type NOT IN ('create', 'update', 'delete') THEN
      RAISE EXCEPTION 'invalid contribution type';
    END IF;
    -- Approval and the contribution status transition are one transaction.
    -- A create suggestion is intentionally a root person: relationships are
    -- separate, capability-checked operations and cannot be smuggled through
    -- the untrusted contribution JSON. Delete is admin-only by construction.
    IF c.change_type = 'create' THEN
      PERFORM public.create_root_person(c.changes);
    ELSIF c.change_type = 'update' THEN
      PERFORM public.update_person_secure(c.target_person, c.changes);
    ELSIF c.change_type = 'delete' THEN
      IF NOT EXISTS (SELECT 1 FROM public.people WHERE id = c.target_person) THEN
        RAISE EXCEPTION 'contribution target person not found';
      END IF;
      PERFORM public.admin_delete_person(c.target_person);
    END IF;
  END IF;
  UPDATE public.contributions x SET status = admin_review_contribution.status,
    reviewed_by = (SELECT id FROM public.profiles WHERE user_id = auth.uid()), reviewed_at = now(), review_notes = admin_review_contribution.review_notes
  WHERE x.id = contribution_id RETURNING x.* INTO result;
  RETURN result;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_restore_backup(backup jsonb, replace_tables text[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
BEGIN
  IF NOT public.is_current_user_admin() THEN RAISE EXCEPTION 'admin role required' USING ERRCODE = '42501'; END IF;
  RAISE EXCEPTION 'admin safety migration pending; apply 202608020004_admin_safety.sql' USING ERRCODE = '55000';
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_reset_all_data()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
BEGIN
  IF NOT public.is_current_user_admin() THEN RAISE EXCEPTION 'admin role required' USING ERRCODE = '42501'; END IF;
  RAISE EXCEPTION 'admin safety migration pending; apply 202608020004_admin_safety.sql' USING ERRCODE = '55000';
END;
$$;

CREATE OR REPLACE FUNCTION public.create_family_secure(family_data jsonb)
RETURNS public.families
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE result public.families; father_id uuid; mother_id uuid;
BEGIN
  father_id := NULLIF(family_data->>'father_id','')::uuid;
  mother_id := NULLIF(family_data->>'mother_id','')::uuid;
  IF father_id IS NULL AND mother_id IS NULL THEN RAISE EXCEPTION 'family requires an editable anchor'; END IF;
  IF father_id IS NOT NULL AND NOT public.can_edit_person(father_id) THEN RAISE EXCEPTION 'family is outside the editable subtree' USING ERRCODE = '42501'; END IF;
  IF mother_id IS NOT NULL AND NOT public.can_edit_person(mother_id) THEN RAISE EXCEPTION 'family is outside the editable subtree' USING ERRCODE = '42501'; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_object_keys(family_data) AS key
             WHERE key NOT IN ('handle','father_id','mother_id','marriage_date','marriage_place','divorce_date','notes','sort_order'))
  THEN RAISE EXCEPTION 'family payload contains a forbidden field'; END IF;
  INSERT INTO public.families(handle, father_id, mother_id, marriage_date, marriage_place, divorce_date, notes, sort_order)
  VALUES (
    COALESCE(NULLIF(family_data->>'handle',''), 'family-'||replace(uuid_generate_v4()::text,'-','')),
    father_id, mother_id, NULLIF(family_data->>'marriage_date','')::date,
    NULLIF(family_data->>'marriage_place',''), NULLIF(family_data->>'divorce_date','')::date,
    NULLIF(family_data->>'notes',''), COALESCE(NULLIF(family_data->>'sort_order','')::integer, 0)
  ) RETURNING * INTO result;
  RETURN result;
END;
$$;

CREATE OR REPLACE FUNCTION public.unlink_child_secure(family_id uuid, child_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE f public.families;
BEGIN
  SELECT * INTO f FROM public.families WHERE id = family_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'family not found'; END IF;
  IF f.father_id IS NOT NULL AND NOT public.can_edit_person(f.father_id) THEN RAISE EXCEPTION 'family is outside the editable subtree' USING ERRCODE = '42501'; END IF;
  IF f.mother_id IS NOT NULL AND NOT public.can_edit_person(f.mother_id) THEN RAISE EXCEPTION 'family is outside the editable subtree' USING ERRCODE = '42501'; END IF;
  IF NOT public.can_edit_person(child_id) THEN RAISE EXCEPTION 'child is outside the editable subtree' USING ERRCODE = '42501'; END IF;
  DELETE FROM public.children WHERE family_id = unlink_child_secure.family_id AND person_id = unlink_child_secure.child_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_delete_person(person_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
BEGIN
  IF NOT public.is_current_user_admin() THEN RAISE EXCEPTION 'admin role required' USING ERRCODE = '42501'; END IF;
  DELETE FROM public.people WHERE id = admin_delete_person.person_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.cascade_generation_secure(person_id uuid, delta integer)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE changed integer;
BEGIN
  IF delta = 0 THEN RETURN 0; END IF;
  IF NOT public.can_edit_person(person_id) THEN RAISE EXCEPTION 'person is outside the editable subtree' USING ERRCODE = '42501'; END IF;
  WITH RECURSIVE descendants(id) AS (
    SELECT person_id
    UNION
    SELECT c.person_id
    FROM descendants d
    JOIN public.families f ON f.father_id = d.id OR f.mother_id = d.id
    JOIN public.children c ON c.family_id = f.id
  )
  UPDATE public.people p
  SET generation = greatest(1, p.generation + cascade_generation_secure.delta), updated_at = now()
  WHERE p.id IN (SELECT id FROM descendants WHERE id <> cascade_generation_secure.person_id);
  GET DIAGNOSTICS changed = ROW_COUNT;
  RETURN changed;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_delete_user(target_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
BEGIN
  IF NOT public.is_current_user_admin() THEN RAISE EXCEPTION 'admin role required' USING ERRCODE = '42501'; END IF;
  IF target_user_id = auth.uid() THEN RAISE EXCEPTION 'cannot delete the current admin'; END IF;
  DELETE FROM public.profiles WHERE user_id = target_user_id;
  DELETE FROM auth.users WHERE id = target_user_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
BEGIN
  INSERT INTO public.profiles (user_id, email, full_name, role, is_verified, is_suspended)
  VALUES (NEW.id, NEW.email, COALESCE(NEW.raw_user_meta_data->>'full_name', NEW.email), 'viewer', false, false)
  ON CONFLICT (user_id) DO NOTHING;
  RETURN NEW;
END;
$$;

-- Privacy projections.  Sensitive fields are deliberately nullable in the
-- view: callers must use `can_view_sensitive_person` rather than infer a role
-- from a client-side profile object.
DROP VIEW IF EXISTS public.children_visible CASCADE;
DROP VIEW IF EXISTS public.families_visible CASCADE;
DROP VIEW IF EXISTS public.profiles_visible CASCADE;
DROP VIEW IF EXISTS public.people_visible CASCADE;

CREATE OR REPLACE VIEW public.people_visible
WITH (security_barrier = true)
AS
SELECT p.id, p.handle, p.display_name, p.first_name, p.middle_name, p.surname,
  p.pen_name, p.taboo_name,
  p.gender, p.generation, p.chi, p.birth_date, p.birth_year, p.birth_place,
  p.death_date, p.death_year, p.death_place, p.death_lunar, p.is_living,
  p.is_patrilineal,
  CASE WHEN public.can_view_sensitive_person(p.id) THEN p.phone END AS phone,
  CASE WHEN public.can_view_sensitive_person(p.id) THEN p.email END AS email,
  CASE WHEN public.can_view_sensitive_person(p.id) THEN p.zalo END AS zalo,
  CASE WHEN public.can_view_sensitive_person(p.id) THEN p.facebook END AS facebook,
  CASE WHEN public.can_view_sensitive_person(p.id) THEN p.address END AS address,
  p.hometown, p.occupation, p.biography,
  CASE WHEN public.can_view_sensitive_person(p.id) THEN p.notes END AS notes,
  CASE WHEN public.can_view_sensitive_person(p.id) THEN p.avatar_url END AS avatar_url,
  CASE WHEN public.can_view_sensitive_person(p.id) THEN p.avatar_path END AS avatar_path,
  p.privacy_level, p.created_at, p.updated_at
FROM public.people p
WHERE p.privacy_level = 0
   OR public.is_active_member();

CREATE OR REPLACE VIEW public.profiles_visible
WITH (security_barrier = true)
AS SELECT p.* FROM public.profiles p
WHERE p.user_id = auth.uid() OR public.is_current_user_admin();

CREATE OR REPLACE VIEW public.families_visible
WITH (security_barrier = true)
AS SELECT
  f.id,
  f.handle,
  CASE WHEN EXISTS (SELECT 1 FROM public.people_visible p WHERE p.id = f.father_id) THEN f.father_id END AS father_id,
  CASE WHEN EXISTS (SELECT 1 FROM public.people_visible p WHERE p.id = f.mother_id) THEN f.mother_id END AS mother_id,
  f.marriage_date,
  f.marriage_place,
  f.divorce_date,
  f.notes,
  f.sort_order,
  f.created_at,
  f.updated_at
FROM public.families f
WHERE EXISTS (SELECT 1 FROM public.people_visible p WHERE p.id = f.father_id)
   OR EXISTS (SELECT 1 FROM public.people_visible p WHERE p.id = f.mother_id)
   OR EXISTS (SELECT 1 FROM public.children c JOIN public.people_visible p ON p.id = c.person_id WHERE c.family_id = f.id);

CREATE OR REPLACE VIEW public.children_visible
WITH (security_barrier = true)
AS SELECT c.* FROM public.children c
WHERE EXISTS (SELECT 1 FROM public.families_visible f WHERE f.id = c.family_id)
  AND EXISTS (SELECT 1 FROM public.people_visible p WHERE p.id = c.person_id);

-- These functions depend on the privacy projection views above.  Keep them
-- after the view definitions so PostgreSQL can resolve the relations while
-- creating the SQL/PLpgSQL functions on a fresh database.
CREATE OR REPLACE FUNCTION public.get_person_capabilities(person_id uuid)
RETURNS TABLE(can_view_sensitive boolean, can_suggest boolean, can_edit boolean, can_delete boolean)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT
    public.can_view_sensitive_person(person_id),
    public.is_active_member() AND EXISTS (SELECT 1 FROM public.people_visible visible WHERE visible.id = person_id),
    public.can_edit_person(person_id),
    public.is_current_user_admin();
$$;

CREATE OR REPLACE FUNCTION public.create_contribution(target_id uuid, change_type text, changes jsonb, reason text)
RETURNS public.contributions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE result public.contributions; author_profile public.profiles;
BEGIN
  SELECT * INTO author_profile FROM public.profiles WHERE user_id = auth.uid();
  IF NOT FOUND OR NOT coalesce(author_profile.is_verified, false) OR coalesce(author_profile.is_suspended, false) THEN
    RAISE EXCEPTION 'active member required' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.people_visible visible WHERE visible.id = target_id) THEN
    RAISE EXCEPTION 'target person is not visible' USING ERRCODE = '42501';
  END IF;
  IF change_type NOT IN ('create','update','delete') THEN RAISE EXCEPTION 'invalid contribution type'; END IF;
  -- Contributions are untrusted input too.  Reuse the same allowlist and
  -- privacy-domain validation as the secure person mutation RPC.
  PERFORM public.assert_person_payload(coalesce(changes, '{}'::jsonb));
  INSERT INTO public.contributions(author_id, target_person, change_type, changes, reason)
  VALUES (author_profile.id, target_id, change_type, coalesce(changes, '{}'::jsonb), reason)
  RETURNING * INTO result;
  RETURN result;
END;
$$;

REVOKE ALL ON FUNCTION public.is_active_member() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_person_in_subtree(uuid,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.assert_person_payload(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.insert_person_from_json(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_current_user_admin() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_current_user_editor() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.current_profile_id() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.can_edit_person(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.can_view_sensitive_person(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_my_profile() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.update_own_profile(text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_person_capabilities(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_list_profiles() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_update_user_role(uuid,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_set_user_status(uuid,boolean,boolean,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_set_user_mapping(uuid,uuid,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_root_person(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_child_person(jsonb,uuid,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_spouse_person(jsonb,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.link_existing_child(uuid,uuid,integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.link_existing_spouse(uuid,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.update_person_secure(uuid,jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_contribution(uuid,text,jsonb,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_review_contribution(uuid,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_restore_backup(jsonb,text[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_reset_all_data() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_family_secure(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.unlink_child_secure(uuid,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_delete_person(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.cascade_generation_secure(uuid,integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_delete_user(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.is_active_member() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_person_in_subtree(uuid,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_current_user_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_current_user_editor() TO authenticated;
GRANT EXECUTE ON FUNCTION public.current_profile_id() TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_edit_person(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_view_sensitive_person(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_active_member() TO anon;
GRANT EXECUTE ON FUNCTION public.is_current_user_admin() TO anon;
GRANT EXECUTE ON FUNCTION public.can_view_sensitive_person(uuid) TO anon;
GRANT EXECUTE ON FUNCTION public.get_my_profile() TO authenticated;
GRANT EXECUTE ON FUNCTION public.update_own_profile(text,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_person_capabilities(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_profiles() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_user_role(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_user_status(uuid,boolean,boolean,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_user_mapping(uuid,uuid,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_root_person(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_child_person(jsonb,uuid,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_spouse_person(jsonb,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.link_existing_child(uuid,uuid,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.link_existing_spouse(uuid,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.update_person_secure(uuid,jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_contribution(uuid,text,jsonb,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_review_contribution(uuid,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_restore_backup(jsonb,text[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_reset_all_data() TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_family_secure(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.unlink_child_secure(uuid,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_delete_person(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cascade_generation_secure(uuid,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_delete_user(uuid) TO authenticated;

GRANT SELECT ON public.people_visible, public.profiles_visible,
  public.families_visible, public.children_visible TO anon, authenticated;

COMMIT;
