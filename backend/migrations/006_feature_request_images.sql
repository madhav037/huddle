-- Optional screenshot on a feature request, so it can double as a bug report.
ALTER TABLE feature_requests ADD COLUMN IF NOT EXISTS image_url text;
