-- Manual template, NOT an auto-applied migration.
-- Add verified ACL rows at the marked point before running this transaction.
-- Firebase roles/projectIds must never be copied from client-supplied payloads.
-- Trusted sync must normalize the legacy admin role to general_manager.
-- This migration is intentionally not deployed automatically: an empty ACL
-- denies photo reads, including reads by the old single-account policy.
BEGIN;

CREATE TABLE IF NOT EXISTS public.report_photo_members (
  firebase_uid text NOT NULL CHECK (length(firebase_uid) > 0),
  role text NOT NULL CHECK (role IN ('project_supervisor', 'projects_dept_manager', 'general_manager')),
  -- Managers use '*' to cover all projects. Supervisors need an exact project.
  project_id text NOT NULL CHECK (length(project_id) > 0),
  PRIMARY KEY (firebase_uid, role, project_id),
  CHECK (role <> 'project_supervisor' OR project_id <> '*')
);

CREATE TABLE IF NOT EXISTS public.report_photo_objects (
  bucket_id text NOT NULL,
  object_name text NOT NULL,
  project_id text NOT NULL CHECK (length(project_id) > 0 AND project_id <> '*'),
  PRIMARY KEY (bucket_id, object_name)
);

ALTER TABLE public.report_photo_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.report_photo_objects ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.report_photo_members FROM anon, authenticated;
REVOKE ALL ON public.report_photo_objects FROM anon, authenticated;
GRANT ALL ON public.report_photo_members TO service_role;
GRANT ALL ON public.report_photo_objects TO service_role;

CREATE OR REPLACE FUNCTION public.can_read_report_photo(p_bucket text, p_name text)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT
    p_bucket = 'project_manger_backt'
    AND p_name LIKE 'admin/assets/%'
    AND (auth.jwt() ->> 'iss') = 'https://securetoken.google.com/project-manager-9280b'
    AND COALESCE(auth.jwt() ->> 'sub', '') <> ''
    AND EXISTS (
      SELECT 1
      FROM public.report_photo_objects AS photo
      JOIN public.report_photo_members AS member
        ON member.firebase_uid = (auth.jwt() ->> 'sub')
      WHERE photo.bucket_id = p_bucket
        AND photo.object_name = p_name
        AND (
          (member.role IN ('projects_dept_manager', 'general_manager') AND member.project_id = '*')
          OR (member.role = 'project_supervisor' AND member.project_id = photo.project_id)
        )
    );
$$;
REVOKE ALL ON FUNCTION public.can_read_report_photo(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.can_read_report_photo(text, text) TO authenticated;

-- REQUIRED: insert verified Firebase UID -> role/project memberships AND
-- exact Storage object names -> Firestore project IDs here before applying.
-- Obtain those mappings from a trusted administrator, not client requests.
-- No default identities are seeded; do not run this template unchanged.

-- Replace the observed single-account SELECT policy; do not change INSERT.
DROP POLICY IF EXISTS "Give access to a folder 1b89vda_0" ON storage.objects;
CREATE POLICY report_photos_authorized_read ON storage.objects
  FOR SELECT TO authenticated
  USING (public.can_read_report_photo(bucket_id, name));

COMMIT;
