-- Ensure the private documents bucket exists before document uploads are used.

BEGIN;

INSERT INTO storage.buckets (id, name, public)
VALUES ('documents', 'documents', false)
ON CONFLICT (id) DO UPDATE
SET public = false;

COMMIT;
