-- AncestorTree production hardening (lockdown phase).
-- Apply only after the application is deployed with the expand-phase views and
-- RPCs.  No production data is deleted by this migration.

BEGIN;

-- Remove every legacy policy from the four security-boundary tables.  With no
-- table grants below, REST clients can only use the projection views and RPCs.
DO $$
DECLARE policy_row record;
BEGIN
  FOR policy_row IN
    SELECT schemaname, tablename, policyname
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename IN ('people', 'profiles', 'families', 'children')
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I.%I',
      policy_row.policyname, policy_row.schemaname, policy_row.tablename);
  END LOOP;
END;
$$;

REVOKE ALL ON TABLE public.people, public.profiles, public.families, public.children
  FROM anon, authenticated;
REVOKE ALL ON TABLE public.people, public.profiles, public.families, public.children
  FROM PUBLIC;

-- Keep RLS enabled as a second safety net for accidental grants.  Security
-- definer RPCs and owner-owned projection views remain usable.
ALTER TABLE public.people ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.families ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.children ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON public.people_visible, public.profiles_visible,
  public.families_visible, public.children_visible TO anon, authenticated;

-- The media bucket remains on its legacy public policy in this migration.
-- Gate 2B will switch it to private only when path-aware uploads and signed-URL
-- reads are deployed atomically, so lockdown does not break current avatars or
-- the upload-then-metadata application flow.

-- Legacy media policies used direct SELECTs from profiles.  That lookup is no
-- longer legal after the profile table lockdown, so replace it with the
-- trusted capability helpers.  The bucket remains public until Gate 2B.
DO $$
DECLARE policy_row record;
BEGIN
  FOR policy_row IN
    SELECT policyname FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'media'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.media', policy_row.policyname);
  END LOOP;

  FOR policy_row IN
    SELECT policyname FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname IN (
        'Anyone can view media', 'Editors and admins can upload media',
        'Editors and admins can delete media', 'Editors and admins can update media'
      )
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON storage.objects', policy_row.policyname);
  END LOOP;
END;
$$;

CREATE POLICY "Media can be read" ON public.media
  FOR SELECT USING (true);

CREATE POLICY "Editors and admins can insert media" ON public.media
  FOR INSERT TO authenticated
  WITH CHECK (
    public.is_active_member()
    AND (public.is_current_user_admin() OR public.can_edit_person(person_id))
  );

CREATE POLICY "Editors and admins can update media" ON public.media
  FOR UPDATE TO authenticated
  USING (
    public.is_active_member()
    AND (public.is_current_user_admin() OR public.can_edit_person(person_id))
  )
  WITH CHECK (
    public.is_active_member()
    AND (public.is_current_user_admin() OR public.can_edit_person(person_id))
  );

CREATE POLICY "Admins can delete media" ON public.media
  FOR DELETE TO authenticated
  USING (public.is_current_user_admin() OR public.can_edit_person(person_id));

-- Uploads happen before media metadata is inserted.  Authorize the object path
-- itself for people/<uuid>/... and profile-<auth.uid>/... paths; Gate 2B will
-- replace this compatibility policy with signed-path resolution.
CREATE POLICY "Anyone can view media" ON storage.objects
  FOR SELECT USING (bucket_id = 'media');

CREATE POLICY "Editors and admins can upload media" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'media' AND public.is_active_member()
    AND (
      public.is_current_user_admin()
      OR (
        name ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/'
        AND public.can_edit_person(substring(name from '^people/([^/]+)/')::uuid)
      )
      OR name LIKE 'people/profile-' || auth.uid()::text || '/%'
    )
  );

CREATE POLICY "Editors and admins can update media" ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'media' AND public.is_active_member()
    AND (
      public.is_current_user_admin()
      OR (name ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/' AND public.can_edit_person(substring(name from '^people/([^/]+)/')::uuid))
      OR name LIKE 'people/profile-' || auth.uid()::text || '/%'
    )
  )
  WITH CHECK (
    bucket_id = 'media' AND public.is_active_member()
    AND (
      public.is_current_user_admin()
      OR (name ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/' AND public.can_edit_person(substring(name from '^people/([^/]+)/')::uuid))
      OR name LIKE 'people/profile-' || auth.uid()::text || '/%'
    )
  );

CREATE POLICY "Editors and admins can delete media" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'media' AND public.is_active_member()
    AND (
      public.is_current_user_admin()
      OR (name ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/' AND public.can_edit_person(substring(name from '^people/([^/]+)/')::uuid))
      OR name LIKE 'people/profile-' || auth.uid()::text || '/%'
    )
  );

DO $$
DECLARE policy_row record;
BEGIN
  FOR policy_row IN
    SELECT policyname FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'Backup administrators only'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON storage.objects', policy_row.policyname);
  END LOOP;
END;
$$;

CREATE POLICY "Backup administrators only" ON storage.objects
  FOR ALL TO authenticated
  USING (bucket_id = 'backups' AND public.is_current_user_admin())
  WITH CHECK (bucket_id = 'backups' AND public.is_current_user_admin());

-- Storage paths are not content.  Keep a compact audit trail for future RPC
-- operations, never passwords, signed URLs, or backup payloads.
REVOKE ALL ON TABLE public.admin_audit_log FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON TABLE public.admin_audit_log TO service_role;

COMMIT;
