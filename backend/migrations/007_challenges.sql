-- Challenges: a private goal (e.g. "gym 5 days a week") shared with invited friends.
-- Only the owner and people who accepted ever see it, its check-ins or its photos.
CREATE TABLE IF NOT EXISTS challenges (
  id            serial PRIMARY KEY,
  owner_id      int NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  title         text NOT NULL,
  emoji         text,
  place         text,
  goal_per_week int NOT NULL CHECK (goal_per_week BETWEEN 1 AND 7),
  start_day     date NOT NULL,
  end_day       date NOT NULL CHECK (end_day >= start_day),
  reward        text,
  created_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS challenge_members (
  challenge_id int NOT NULL REFERENCES challenges(id) ON DELETE CASCADE,
  user_id      int NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  status       text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted')),
  PRIMARY KEY (challenge_id, user_id)
);

CREATE TABLE IF NOT EXISTS challenge_checkins (
  challenge_id int NOT NULL REFERENCES challenges(id) ON DELETE CASCADE,
  user_id      int NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  day          date NOT NULL,
  minutes      int CHECK (minutes IS NULL OR minutes BETWEEN 1 AND 1440),
  created_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (challenge_id, user_id, day)
);

CREATE TABLE IF NOT EXISTS challenge_photos (
  id           serial PRIMARY KEY,
  challenge_id int NOT NULL REFERENCES challenges(id) ON DELETE CASCADE,
  user_id      int NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  url          text NOT NULL,
  thumb_url    text,
  public_id    text NOT NULL,
  caption      text,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS challenge_photos_challenge ON challenge_photos (challenge_id, created_at DESC);
