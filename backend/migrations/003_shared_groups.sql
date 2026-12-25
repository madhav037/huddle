-- Groups become shared by default, with invites that must be accepted.
-- Every group that already exists stays private (secret) with all members accepted.
ALTER TABLE lists ADD COLUMN secret boolean NOT NULL DEFAULT false;
UPDATE lists SET secret = true;
ALTER TABLE list_members ADD COLUMN status text NOT NULL DEFAULT 'accepted' CHECK (status IN ('pending', 'accepted'));
