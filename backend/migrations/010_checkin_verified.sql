-- Whether a check-in passed the location check. Everything recorded before this is unverified.
ALTER TABLE challenge_checkins ADD COLUMN verified boolean NOT NULL DEFAULT false;
