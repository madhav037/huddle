-- Location-checked challenges: each participant saves their own spot (e.g. their gym) and can only
-- check in near it. Positions sent with a check-in are compared and thrown away, never stored.
ALTER TABLE challenges ADD COLUMN location_check boolean NOT NULL DEFAULT false;

CREATE TABLE challenge_spots (
  challenge_id int NOT NULL REFERENCES challenges(id) ON DELETE CASCADE,
  user_id      int NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name         text NOT NULL,
  lat          double precision NOT NULL CHECK (lat BETWEEN -90 AND 90),
  lng          double precision NOT NULL CHECK (lng BETWEEN -180 AND 180),
  active_from  date NOT NULL,
  PRIMARY KEY (challenge_id, user_id)
);
