-- Gate 2B: storage privacy lockdown.
-- Apply only after the application understands object paths and signed URLs.
-- Legacy external URLs remain in file_url/avatar_url as an explicit fallback;
-- Supabase-hosted public URLs are normalized to *_path by the expand migration.

BEGIN;

UPDATE storage.buckets
SET public = false
WHERE id = 'media';

UPDATE storage.buckets
SET public = false
WHERE id = 'documents';

CREATE OR REPLACE FUNCTION public.can_view_person_asset(target_person_id uuid)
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
      AND (
        (auth.role() = 'anon' AND coalesce(person.privacy_level, 0) = 0)
        OR (
          coalesce(actor.is_verified, false)
          AND NOT coalesce(actor.is_suspended, false)
          AND (
            person.privacy_level <= 1
            OR actor.role = 'admin'
            OR (actor.role = 'editor' AND actor.edit_root_person_id IS NULL)
            OR (actor.role = 'editor' AND actor.edit_root_person_id IS NOT NULL
                AND public.is_person_in_subtree(actor.edit_root_person_id, person.id))
            OR actor.linked_person = person.id
          )
        )
      )
  );
$$;

CREATE OR REPLACE FUNCTION public.can_view_media_path(object_path text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  WITH media_person AS (
    SELECT m.person_id
    FROM public.media m
    WHERE m.storage_path = object_path
    LIMIT 1
  ),
  path_person AS (
    SELECT CASE
      WHEN object_path ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/'
      THEN substring(object_path FROM '^people/([^/]+)/')::uuid
      ELSE NULL
    END AS person_id
  )
  SELECT EXISTS (
    SELECT 1 FROM media_person m
    WHERE public.can_view_person_asset(m.person_id)
  ) OR EXISTS (
    SELECT 1 FROM path_person p
    WHERE p.person_id IS NOT NULL
      AND public.can_view_person_asset(p.person_id)
  ) OR (
    object_path ~ '^people/profile-[0-9a-fA-F-]{36}/'
    AND (
      object_path LIKE 'people/profile-' || auth.uid()::text || '/%'
      OR public.is_current_user_admin()
    )
  );
$$;

CREATE OR REPLACE FUNCTION public.can_manage_media_path(object_path text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT public.is_active_member()
    AND (
      public.is_current_user_admin()
      OR (
        object_path ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/'
        AND public.can_edit_person(
          CASE WHEN object_path ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/'
            THEN substring(object_path FROM '^people/([^/]+)/')::uuid
            ELSE NULL
          END
        )
      )
      OR object_path LIKE 'people/profile-' || auth.uid()::text || '/%'
    );
$$;

CREATE OR REPLACE FUNCTION public.can_view_document_path(object_path text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.clan_documents document
    WHERE document.file_path = object_path
      AND (
        document.is_active
        AND (auth.role() = 'anon' OR public.is_active_member())
        OR public.is_current_user_editor()
      )
  );
$$;

CREATE OR REPLACE FUNCTION public.can_manage_document_path(object_path text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT public.is_current_user_editor()
    AND object_path ~ '^documents/[^/]+$';
$$;

REVOKE ALL ON FUNCTION public.can_view_person_asset(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.can_view_media_path(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.can_manage_media_path(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.can_view_document_path(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.can_manage_document_path(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.can_view_person_asset(uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.can_view_media_path(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_media_path(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.can_view_document_path(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.can_manage_document_path(text) TO authenticated;

-- The metadata table must observe the same person privacy boundary as its
-- object bucket.  Replacing all legacy policies also removes the old public
-- read policy that bypassed level-2 masking.
DO $$
DECLARE policy_row record;
BEGIN
  FOR policy_row IN
    SELECT policyname FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'media'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.media', policy_row.policyname);
  END LOOP;
END;
$$;

CREATE POLICY "Media metadata follows person privacy" ON public.media
  FOR SELECT
  USING (public.can_view_person_asset(person_id));

CREATE POLICY "Editors manage media metadata" ON public.media
  FOR INSERT TO authenticated
  WITH CHECK (public.can_edit_person(person_id));

CREATE POLICY "Editors update media metadata" ON public.media
  FOR UPDATE TO authenticated
  USING (public.can_edit_person(person_id))
  WITH CHECK (public.can_edit_person(person_id));

CREATE POLICY "Editors delete media metadata" ON public.media
  FOR DELETE TO authenticated
  USING (public.can_edit_person(person_id));

-- Remove every legacy storage policy before recreating a closed allowlist.
DO $$
DECLARE policy_row record;
BEGIN
  FOR policy_row IN
    SELECT policyname FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON storage.objects', policy_row.policyname);
  END LOOP;
END;
$$;

CREATE POLICY "Genealogy media signed reads" ON storage.objects
  FOR SELECT TO anon, authenticated
  USING (
    bucket_id = 'media'
    AND (public.can_view_media_path(name) OR public.can_view_document_path(name))
  );

CREATE POLICY "Genealogy media capability uploads" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'media' AND public.can_manage_media_path(name));

CREATE POLICY "Genealogy media capability updates" ON storage.objects
  FOR UPDATE TO authenticated
  USING (bucket_id = 'media' AND public.can_manage_media_path(name))
  WITH CHECK (bucket_id = 'media' AND public.can_manage_media_path(name));

CREATE POLICY "Genealogy media capability deletes" ON storage.objects
  FOR DELETE TO authenticated
  USING (bucket_id = 'media' AND public.can_manage_media_path(name));

CREATE POLICY "Clan documents signed reads" ON storage.objects
  FOR SELECT TO anon, authenticated
  USING (bucket_id = 'documents' AND public.can_view_document_path(name));

CREATE POLICY "Clan documents capability uploads" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'documents' AND public.can_manage_document_path(name));

CREATE POLICY "Clan documents capability updates" ON storage.objects
  FOR UPDATE TO authenticated
  USING (bucket_id = 'documents' AND public.can_manage_document_path(name))
  WITH CHECK (bucket_id = 'documents' AND public.can_manage_document_path(name));

CREATE POLICY "Clan documents capability deletes" ON storage.objects
  FOR DELETE TO authenticated
  USING (bucket_id = 'documents' AND public.can_manage_document_path(name));

CREATE POLICY "Backup administrators only" ON storage.objects
  FOR ALL TO authenticated
  USING (bucket_id = 'backups' AND public.is_current_user_admin())
  WITH CHECK (bucket_id = 'backups' AND public.is_current_user_admin());

COMMIT;
