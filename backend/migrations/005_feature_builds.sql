-- Approved requests are built by Claude in GitHub Actions, then shipped with the next release.
ALTER TABLE feature_requests DROP CONSTRAINT IF EXISTS feature_requests_status_check;
ALTER TABLE feature_requests ADD CONSTRAINT feature_requests_status_check
  CHECK (status IN ('new', 'approved', 'building', 'ready', 'planned', 'doing', 'done', 'declined'));
ALTER TABLE feature_requests ADD COLUMN IF NOT EXISTS pr_url text;
ALTER TABLE feature_requests ADD COLUMN IF NOT EXISTS released_in text;
-- How the admin wants it built: release (build + release right away), wait (build, admin releases), local (laptop).
ALTER TABLE feature_requests ADD COLUMN IF NOT EXISTS build_mode text CHECK (build_mode IN ('release', 'wait', 'local'));
-- Optional voice note (Cloudinary audio) and its automatic transcript.
ALTER TABLE feature_requests ADD COLUMN IF NOT EXISTS voice_url text;
ALTER TABLE feature_requests ADD COLUMN IF NOT EXISTS transcript text;
