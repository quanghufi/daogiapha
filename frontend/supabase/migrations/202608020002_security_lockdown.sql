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

-- Storage privacy follows the same capability contract.  Public bucket URLs
-- stop working after this point; callers must request a signed URL.
UPDATE storage.buckets SET public = false WHERE id = 'media';

DO $$
DECLARE policy_row record;
BEGIN
  FOR policy_row IN
    SELECT policyname FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname IN (
        'Anyone can view media', 'Editors and admins can upload media',
        'Editors and admins can delete media', 'Editors and admins can update media',
        'Public media read', 'Private media read', 'Private media write',
        'Private media delete', 'Private media update', 'Backup administrators only'
      )
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON storage.objects', policy_row.policyname);
  END LOOP;
END;
$$;

CREATE POLICY "Private media read" ON storage.objects
  FOR SELECT TO anon, authenticated
  USING (
    (bucket_id = 'media' AND EXISTS (
      SELECT 1 FROM public.media m
      JOIN public.people p ON p.id = m.person_id
      WHERE m.storage_path = name
        AND (
          p.privacy_level = 0
          OR (public.is_active_member() AND p.privacy_level <= 1)
          OR (public.is_active_member() AND public.can_view_sensitive_person(p.id))
        )
    ))
    OR (bucket_id = 'documents' AND EXISTS (
      SELECT 1 FROM public.clan_documents d WHERE d.file_path = name AND d.is_active = true
    ))
  );

CREATE POLICY "Private media write" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'media'
    AND public.is_active_member()
    AND EXISTS (
      SELECT 1 FROM public.media m
      WHERE m.storage_path = name AND public.can_edit_person(m.person_id)
    )
  );

CREATE POLICY "Private media update" ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'media' AND public.is_active_member()
    AND EXISTS (SELECT 1 FROM public.media m WHERE m.storage_path = name AND public.can_edit_person(m.person_id))
  )
  WITH CHECK (
    bucket_id = 'media' AND public.is_active_member()
    AND EXISTS (SELECT 1 FROM public.media m WHERE m.storage_path = name AND public.can_edit_person(m.person_id))
  );

CREATE POLICY "Private media delete" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'media' AND public.is_current_user_admin()
  );

CREATE POLICY "Backup administrators only" ON storage.objects
  FOR ALL TO authenticated
  USING (bucket_id = 'backups' AND public.is_current_user_admin())
  WITH CHECK (bucket_id = 'backups' AND public.is_current_user_admin());

-- Storage paths are not content.  Keep a compact audit trail for future RPC
-- operations, never passwords, signed URLs, or backup payloads.
REVOKE ALL ON TABLE public.admin_audit_log FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON TABLE public.admin_audit_log TO service_role;

COMMIT;
