-- Bets: two sides, a dare for the losers, photo/video proof before it counts as done. Never money.
-- Public to the crew unless secret; a secret bet is seen only by the people in bet_people.
CREATE TABLE bets (
  id              serial PRIMARY KEY,
  creator_id      int NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  challenge_id    int REFERENCES challenges(id) ON DELETE SET NULL,
  challenge_title text, -- its own copy, so a finished bet survives the challenge
  title           text NOT NULL,
  emoji           text,
  dare            text NOT NULL,
  deadline        timestamptz,
  decider         text NOT NULL CHECK (decider IN ('auto', 'agree', 'judge')),
  judge_since     timestamptz,
  secret          boolean NOT NULL DEFAULT false,
  status          text NOT NULL DEFAULT 'waiting'
                    CHECK (status IN ('waiting', 'live', 'deciding', 'disputed', 'owed', 'even', 'done', 'off')),
  winner          text CHECK (winner IN ('a', 'b', 'even')),
  score_a         numeric,
  score_b         numeric,
  decided_at      timestamptz,
  done_at         timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  CHECK (decider = 'auto' OR deadline IS NOT NULL)
);
CREATE INDEX bets_challenge ON bets (challenge_id);

CREATE TABLE bet_people (
  bet_id      int NOT NULL REFERENCES bets(id) ON DELETE CASCADE,
  user_id     int NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role        text NOT NULL CHECK (role IN ('a', 'b', 'judge')),
  status      text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted')),
  answer      text CHECK (answer IN ('a', 'b', 'even')),
  answered_at timestamptz,
  reminded_at timestamptz,
  let_off     boolean NOT NULL DEFAULT false,
  PRIMARY KEY (bet_id, user_id)
);

CREATE TABLE bet_proofs (
  id          serial PRIMARY KEY,
  bet_id      int NOT NULL REFERENCES bets(id) ON DELETE CASCADE,
  user_id     int NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  url         text NOT NULL,
  thumb_url   text,
  public_id   text NOT NULL,
  kind        text NOT NULL CHECK (kind IN ('image', 'video')),
  caption     text,
  status      text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'rejected')),
  reviewer_id int REFERENCES users(id) ON DELETE SET NULL,
  note        text,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX bet_proofs_bet ON bet_proofs (bet_id);
