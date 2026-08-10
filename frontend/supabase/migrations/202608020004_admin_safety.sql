-- Gate 3: transactional backup restore/reset boundary.
-- This migration does not run on production automatically. Apply through the
-- documented expand -> deploy -> lockdown runbook only after a preflight.

BEGIN;

CREATE OR REPLACE FUNCTION public.admin_restore_backup(backup jsonb, replace_tables text[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_table text;
  v_rows jsonb;
  v_counts jsonb := '{}'::jsonb;
  v_error_code text;
  v_error_message text;
  v_allowed constant text[] := ARRAY[
    'people','families','children','contributions','events','media',
    'achievements','fund_transactions','scholarships','clan_articles',
    'cau_duong_pools','cau_duong_assignments','clan_documents','clan_settings'
  ];
BEGIN
  IF NOT public.is_current_user_admin() THEN
    RAISE EXCEPTION 'admin role required' USING ERRCODE = '42501';
  END IF;
  IF backup IS NULL OR jsonb_typeof(backup) <> 'object' OR backup->>'version' <> '2.0' THEN
    RAISE EXCEPTION 'backup must be a normalized v2 object' USING ERRCODE = '22023';
  END IF;
  IF replace_tables IS NULL OR cardinality(replace_tables) = 0 THEN
    RAISE EXCEPTION 'backup contains no restorable tables' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM jsonb_object_keys(backup) AS top_level(key)
    WHERE top_level.key NOT IN ('version','exported_at','included_tables','counts','tables','checksum_sha256')
  ) THEN
    RAISE EXCEPTION 'backup contains a forbidden top-level field' USING ERRCODE = '22023';
  END IF;
  IF 'profiles' = ANY(replace_tables) THEN
    RAISE EXCEPTION 'profiles are not restorable from a backup' USING ERRCODE = '42501';
  END IF;
  IF ('people' = ANY(replace_tables) OR 'families' = ANY(replace_tables) OR 'children' = ANY(replace_tables))
     AND NOT ('people' = ANY(replace_tables) AND 'families' = ANY(replace_tables) AND 'children' = ANY(replace_tables)) THEN
    RAISE EXCEPTION 'people, families and children must be restored as one set' USING ERRCODE = '22023';
  END IF;
  FOREACH v_table IN ARRAY replace_tables LOOP
    IF NOT (v_table = ANY(v_allowed)) THEN
      RAISE EXCEPTION 'table is not restorable: %', v_table USING ERRCODE = '42501';
    END IF;
    IF jsonb_typeof(backup->'tables'->v_table) <> 'array' THEN
      RAISE EXCEPTION 'backup rows are missing for table: %', v_table USING ERRCODE = '22023';
    END IF;
    IF EXISTS (
      SELECT 1
      FROM jsonb_array_elements(backup->'tables'->v_table) AS row_data(value)
      CROSS JOIN LATERAL jsonb_object_keys(row_data.value) AS row_key(key)
      WHERE NOT EXISTS (
        SELECT 1
        FROM information_schema.columns column_info
        WHERE column_info.table_schema = 'public'
          AND column_info.table_name = v_table
          AND column_info.column_name = row_key.key
      )
    ) THEN
      RAISE EXCEPTION 'backup row contains a forbidden field for table: %', v_table USING ERRCODE = '22023';
    END IF;
  END LOOP;

  -- Serialize destructive admin operations. PostgreSQL rolls the entire
  -- function call back if any statement below raises an exception.
  PERFORM pg_advisory_xact_lock(hashtextextended('ancestor-tree-admin-data', 0));

  -- Remove dependent rows first. Media is deliberately never deleted; when
  -- people are replaced, detach metadata so the FK cascade cannot remove it.
  IF 'children' = ANY(replace_tables) THEN DELETE FROM public.children; END IF;
  IF 'contributions' = ANY(replace_tables) THEN DELETE FROM public.contributions; END IF;
  IF 'families' = ANY(replace_tables) THEN DELETE FROM public.families; END IF;
  IF 'events' = ANY(replace_tables) THEN DELETE FROM public.events; END IF;
  IF 'achievements' = ANY(replace_tables) THEN DELETE FROM public.achievements; END IF;
  IF 'scholarships' = ANY(replace_tables) THEN DELETE FROM public.scholarships; END IF;
  IF 'cau_duong_assignments' = ANY(replace_tables) THEN DELETE FROM public.cau_duong_assignments; END IF;
  IF 'cau_duong_pools' = ANY(replace_tables) THEN DELETE FROM public.cau_duong_pools; END IF;
  IF 'fund_transactions' = ANY(replace_tables) THEN DELETE FROM public.fund_transactions; END IF;
  IF 'clan_articles' = ANY(replace_tables) THEN DELETE FROM public.clan_articles; END IF;
  IF 'clan_documents' = ANY(replace_tables) THEN DELETE FROM public.clan_documents; END IF;
  IF 'clan_settings' = ANY(replace_tables) THEN DELETE FROM public.clan_settings; END IF;
  IF 'people' = ANY(replace_tables) THEN
    UPDATE public.media SET person_id = NULL WHERE person_id IS NOT NULL;
    DELETE FROM public.people;
  END IF;

  IF 'people' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'people', '[]'::jsonb);
    INSERT INTO public.people
    SELECT * FROM jsonb_populate_recordset(NULL::public.people, v_rows);
    v_counts := jsonb_set(v_counts, '{people}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;
  IF 'families' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'families', '[]'::jsonb);
    INSERT INTO public.families SELECT * FROM jsonb_populate_recordset(NULL::public.families, v_rows);
    v_counts := jsonb_set(v_counts, '{families}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;
  IF 'children' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'children', '[]'::jsonb);
    INSERT INTO public.children SELECT * FROM jsonb_populate_recordset(NULL::public.children, v_rows);
    v_counts := jsonb_set(v_counts, '{children}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;
  IF 'contributions' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'contributions', '[]'::jsonb);
    INSERT INTO public.contributions SELECT * FROM jsonb_populate_recordset(NULL::public.contributions, v_rows);
    v_counts := jsonb_set(v_counts, '{contributions}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;
  IF 'events' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'events', '[]'::jsonb);
    INSERT INTO public.events SELECT * FROM jsonb_populate_recordset(NULL::public.events, v_rows);
    v_counts := jsonb_set(v_counts, '{events}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;
  IF 'media' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'media', '[]'::jsonb);
    -- Preserve Storage objects, but restore the metadata and person link for
    -- rows that already exist.  DO NOTHING would leave every detached media
    -- row orphaned after a people+media restore.
    INSERT INTO public.media (
      id, person_id, type, url, storage_path, caption, is_primary, sort_order, created_at
    )
    SELECT restored.id, restored.person_id, restored.type, restored.url,
      restored.storage_path, restored.caption, restored.is_primary,
      restored.sort_order, restored.created_at
    FROM jsonb_populate_recordset(NULL::public.media, v_rows) AS restored
    ON CONFLICT (id) DO UPDATE SET
      person_id = EXCLUDED.person_id,
      type = EXCLUDED.type,
      url = EXCLUDED.url,
      storage_path = EXCLUDED.storage_path,
      caption = EXCLUDED.caption,
      is_primary = EXCLUDED.is_primary,
      sort_order = EXCLUDED.sort_order,
      created_at = EXCLUDED.created_at;
    v_counts := jsonb_set(v_counts, '{media}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;
  IF 'achievements' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'achievements', '[]'::jsonb);
    INSERT INTO public.achievements SELECT * FROM jsonb_populate_recordset(NULL::public.achievements, v_rows);
    v_counts := jsonb_set(v_counts, '{achievements}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;
  IF 'fund_transactions' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'fund_transactions', '[]'::jsonb);
    INSERT INTO public.fund_transactions SELECT * FROM jsonb_populate_recordset(NULL::public.fund_transactions, v_rows);
    v_counts := jsonb_set(v_counts, '{fund_transactions}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;
  IF 'scholarships' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'scholarships', '[]'::jsonb);
    INSERT INTO public.scholarships SELECT * FROM jsonb_populate_recordset(NULL::public.scholarships, v_rows);
    v_counts := jsonb_set(v_counts, '{scholarships}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;
  IF 'clan_articles' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'clan_articles', '[]'::jsonb);
    INSERT INTO public.clan_articles SELECT * FROM jsonb_populate_recordset(NULL::public.clan_articles, v_rows);
    v_counts := jsonb_set(v_counts, '{clan_articles}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;
  IF 'cau_duong_pools' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'cau_duong_pools', '[]'::jsonb);
    INSERT INTO public.cau_duong_pools SELECT * FROM jsonb_populate_recordset(NULL::public.cau_duong_pools, v_rows);
    v_counts := jsonb_set(v_counts, '{cau_duong_pools}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;
  IF 'cau_duong_assignments' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'cau_duong_assignments', '[]'::jsonb);
    INSERT INTO public.cau_duong_assignments SELECT * FROM jsonb_populate_recordset(NULL::public.cau_duong_assignments, v_rows);
    v_counts := jsonb_set(v_counts, '{cau_duong_assignments}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;
  IF 'clan_documents' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'clan_documents', '[]'::jsonb);
    INSERT INTO public.clan_documents SELECT * FROM jsonb_populate_recordset(NULL::public.clan_documents, v_rows);
    v_counts := jsonb_set(v_counts, '{clan_documents}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;
  IF 'clan_settings' = ANY(replace_tables) THEN
    v_rows := COALESCE(backup->'tables'->'clan_settings', '[]'::jsonb);
    INSERT INTO public.clan_settings SELECT * FROM jsonb_populate_recordset(NULL::public.clan_settings, v_rows)
      ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, description = EXCLUDED.description, updated_at = EXCLUDED.updated_at;
    v_counts := jsonb_set(v_counts, '{clan_settings}', to_jsonb(jsonb_array_length(v_rows)), true);
  END IF;

  INSERT INTO public.admin_audit_log(actor_user_id, action, status, counts)
  VALUES (auth.uid(), 'restore', 'succeeded', v_counts);
  RETURN jsonb_build_object('status', 'succeeded', 'counts', v_counts, 'media_preserved', true);
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS v_error_code = RETURNED_SQLSTATE, v_error_message = MESSAGE_TEXT;
  -- The exception is rethrown so the transaction rolls back. The API route
  -- records a redacted failure audit row after the failed RPC call.
  RAISE USING ERRCODE = v_error_code, MESSAGE = v_error_message;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_reset_all_data()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_counts jsonb := '{}'::jsonb;
  v_deleted integer;
  v_error_code text;
  v_error_message text;
BEGIN
  IF NOT public.is_current_user_admin() THEN
    RAISE EXCEPTION 'admin role required' USING ERRCODE = '42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('ancestor-tree-admin-data', 0));

  -- Detach media metadata before people are deleted. This intentionally keeps
  -- both metadata and objects; reset never removes media files.
  UPDATE public.media SET person_id = NULL WHERE person_id IS NOT NULL;
  DELETE FROM public.children;
  DELETE FROM public.contributions;
  DELETE FROM public.families;
  DELETE FROM public.events;
  DELETE FROM public.achievements;
  DELETE FROM public.scholarships;
  DELETE FROM public.cau_duong_assignments;
  DELETE FROM public.cau_duong_pools;
  DELETE FROM public.fund_transactions;
  DELETE FROM public.clan_articles;
  DELETE FROM public.clan_documents;
  DELETE FROM public.clan_settings;
  DELETE FROM public.people;

  -- Remove audit rows that would otherwise RESTRICT deletion of non-admin
  -- auth users. Admin audit history remains available.
  DELETE FROM public.admin_audit_log audit
  USING auth.users doomed
  WHERE audit.actor_user_id = doomed.id
    AND doomed.id <> auth.uid()
    AND NOT EXISTS (
      SELECT 1 FROM public.profiles admin_profile
      WHERE admin_profile.user_id = doomed.id AND admin_profile.role = 'admin'
    );
  DELETE FROM auth.users doomed
  WHERE doomed.id <> auth.uid()
    AND NOT EXISTS (
      SELECT 1 FROM public.profiles admin_profile
      WHERE admin_profile.user_id = doomed.id AND admin_profile.role = 'admin'
    );

  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  v_counts := jsonb_set(v_counts, '{auth_users_deleted}', to_jsonb(v_deleted), true);
  INSERT INTO public.admin_audit_log(actor_user_id, action, status, counts)
  VALUES (auth.uid(), 'reset', 'succeeded', v_counts);
  RETURN jsonb_build_object('status', 'succeeded', 'counts', v_counts, 'media_preserved', true);
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS v_error_code = RETURNED_SQLSTATE, v_error_message = MESSAGE_TEXT;
  RAISE USING ERRCODE = v_error_code, MESSAGE = v_error_message;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_restore_backup(jsonb, text[]) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.admin_reset_all_data() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_restore_backup(jsonb, text[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_reset_all_data() TO authenticated;

COMMIT;
