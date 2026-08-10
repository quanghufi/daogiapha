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

-- The historical content policies looked up profiles directly.  Once profile
-- table grants are revoked those policy expressions fail before authorization
-- can be evaluated.  Rebuild the content policy surface on trusted helpers.
DO $$
DECLARE policy_row record;
BEGIN
  FOR policy_row IN
    SELECT schemaname, tablename, policyname
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename IN (
        'events', 'achievements', 'fund_transactions', 'scholarships',
        'clan_articles', 'cau_duong_pools', 'cau_duong_assignments',
        'clan_documents', 'clan_settings', 'contributions'
      )
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I.%I',
      policy_row.policyname, policy_row.schemaname, policy_row.tablename);
  END LOOP;
END;
$$;

DO $$
DECLARE table_name text;
BEGIN
  FOREACH table_name IN ARRAY ARRAY[
    'events', 'achievements', 'fund_transactions', 'scholarships',
    'clan_articles', 'cau_duong_pools', 'cau_duong_assignments'
  ] LOOP
    IF to_regclass('public.' || table_name) IS NOT NULL THEN
      EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT USING (true)',
        'hardening_' || table_name || '_read', table_name);
      EXECUTE format('CREATE POLICY %I ON public.%I FOR INSERT TO authenticated WITH CHECK (public.is_current_user_editor())',
        'hardening_' || table_name || '_insert', table_name);
      EXECUTE format('CREATE POLICY %I ON public.%I FOR UPDATE TO authenticated USING (public.is_current_user_editor()) WITH CHECK (public.is_current_user_editor())',
        'hardening_' || table_name || '_update', table_name);
      IF table_name = 'events' THEN
        EXECUTE format('CREATE POLICY %I ON public.%I FOR DELETE TO authenticated USING (public.is_current_user_editor())',
          'hardening_' || table_name || '_delete', table_name);
      ELSE
        EXECUTE format('CREATE POLICY %I ON public.%I FOR DELETE TO authenticated USING (public.is_current_user_admin())',
          'hardening_' || table_name || '_delete', table_name);
      END IF;
    END IF;
  END LOOP;
END;
$$;

CREATE POLICY "Hardening documents read active" ON public.clan_documents
  FOR SELECT USING (is_active = true);
CREATE POLICY "Hardening documents read managed" ON public.clan_documents
  FOR SELECT TO authenticated USING (public.is_current_user_editor());
CREATE POLICY "Hardening documents insert" ON public.clan_documents
  FOR INSERT TO authenticated WITH CHECK (public.is_current_user_editor());
CREATE POLICY "Hardening documents update" ON public.clan_documents
  FOR UPDATE TO authenticated USING (public.is_current_user_editor())
  WITH CHECK (public.is_current_user_editor());
CREATE POLICY "Hardening documents delete" ON public.clan_documents
  FOR DELETE TO authenticated USING (public.is_current_user_admin());

CREATE POLICY "Hardening settings read" ON public.clan_settings
  FOR SELECT USING (true);
CREATE POLICY "Hardening settings insert" ON public.clan_settings
  FOR INSERT TO authenticated WITH CHECK (public.is_current_user_admin());
CREATE POLICY "Hardening settings update" ON public.clan_settings
  FOR UPDATE TO authenticated USING (public.is_current_user_admin())
  WITH CHECK (public.is_current_user_admin());

CREATE POLICY "Hardening contributions read" ON public.contributions
  FOR SELECT TO authenticated
  USING (author_id = public.current_profile_id() OR public.is_current_user_admin());
CREATE POLICY "Hardening contributions insert" ON public.contributions
  FOR INSERT TO authenticated
  WITH CHECK (author_id = public.current_profile_id() AND public.is_active_member());
CREATE POLICY "Hardening contributions update" ON public.contributions
  FOR UPDATE TO authenticated USING (public.is_current_user_admin())
  WITH CHECK (public.is_current_user_admin());

-- Contributions are an RPC-only write surface.  Leaving the historical
-- INSERT policy/grant in place would let REST clients forge change JSON,
-- hidden targets, or author identities without create_contribution's checks.
REVOKE INSERT, UPDATE, DELETE ON TABLE public.contributions FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.contributions FROM PUBLIC;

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
        AND public.can_edit_person(CASE WHEN name ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/' THEN substring(name from '^people/([^/]+)/')::uuid ELSE NULL END)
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
      OR (
        name ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/'
        AND public.can_edit_person(CASE WHEN name ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/' THEN substring(name from '^people/([^/]+)/')::uuid ELSE NULL END)
      )
      OR name LIKE 'people/profile-' || auth.uid()::text || '/%'
    )
  )
  WITH CHECK (
    bucket_id = 'media' AND public.is_active_member()
    AND (
      public.is_current_user_admin()
      OR (
        name ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/'
        AND public.can_edit_person(CASE WHEN name ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/' THEN substring(name from '^people/([^/]+)/')::uuid ELSE NULL END)
      )
      OR name LIKE 'people/profile-' || auth.uid()::text || '/%'
    )
  );

CREATE POLICY "Editors and admins can delete media" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'media' AND public.is_active_member()
    AND (
      public.is_current_user_admin()
      OR (
        name ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/'
        AND public.can_edit_person(CASE WHEN name ~ '^people/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/' THEN substring(name from '^people/([^/]+)/')::uuid ELSE NULL END)
      )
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
