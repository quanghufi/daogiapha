-- Canonical guest access migration.
-- Historical source order:
--   1. guest-viewer-access-migration.sql
--   2. clan-settings-public-read-migration.sql
--   3. update-storage-bucket.sql

-- ============================================================================
-- Guest viewer access hotfix
-- Allow anonymous users to read active clan documents (viewer pages)
-- Run after sprint8-migration.sql
-- ============================================================================

-- Replace authenticated-only read policy with public read for active documents
DROP POLICY IF EXISTS "Authenticated users can read active documents" ON clan_documents;
DROP POLICY IF EXISTS "Anyone can read active documents" ON clan_documents;

CREATE POLICY "Anyone can read active documents" ON clan_documents
    FOR SELECT USING (is_active = true);

-- ============================================================================
-- Guest clan settings access hotfix
-- Allow anonymous users to read public clan metadata like name and motto
-- Run after sprint8-migration.sql
-- ============================================================================

DROP POLICY IF EXISTS "Anyone authenticated can read settings" ON clan_settings;
DROP POLICY IF EXISTS "Anyone can read clan settings" ON clan_settings;

CREATE POLICY "Anyone can read clan settings" ON clan_settings
    FOR SELECT USING (true);

-- ═══════════════════════════════════════════════════════════════════════════
-- Update 'media' bucket: allow PDF uploads + increase size limit to 100MB
-- Run this in Supabase SQL Editor (Dashboard → SQL Editor → New Query)
-- ═══════════════════════════════════════════════════════════════════════════

UPDATE storage.buckets
SET
  file_size_limit = 104857600,  -- 100 MB
  allowed_mime_types = ARRAY[
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/gif',
    'application/pdf'
  ]
WHERE id = 'media';
