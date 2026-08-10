-- Canonical guest access migration consolidating the historical guest-read and
-- media-bucket hotfixes.

-- ============================================================================
-- Guest viewer access hotfix
-- Allow anonymous users to read active clan documents (viewer pages)
-- Applied after earlier canonical migrations by filename order.
-- ============================================================================

-- Replace authenticated-only read policy with public read for active documents
DROP POLICY IF EXISTS "Authenticated users can read active documents" ON clan_documents;
DROP POLICY IF EXISTS "Anyone can read active documents" ON clan_documents;

CREATE POLICY "Anyone can read active documents" ON clan_documents
    FOR SELECT USING (is_active = true);

-- ============================================================================
-- Guest clan settings access hotfix
-- Allow anonymous users to read public clan metadata like name and motto
-- Applied after earlier canonical migrations by filename order.
-- ============================================================================

DROP POLICY IF EXISTS "Anyone authenticated can read settings" ON clan_settings;
DROP POLICY IF EXISTS "Anyone can read clan settings" ON clan_settings;

CREATE POLICY "Anyone can read clan settings" ON clan_settings
    FOR SELECT USING (true);

-- ═══════════════════════════════════════════════════════════════════════════
-- Update 'media' bucket: allow PDF uploads + increase size limit to 100MB
-- Applied as part of this canonical migration.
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
