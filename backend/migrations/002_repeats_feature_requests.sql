ALTER TABLE events
  ADD COLUMN repeat_freq text CHECK (repeat_freq IN ('daily', 'weekly', 'monthly', 'yearly')),
  ADD COLUMN repeat_interval integer NOT NULL DEFAULT 1 CHECK (repeat_interval BETWEEN 1 AND 99),
  ADD COLUMN repeat_until date;

CREATE TABLE feature_requests (
  id         serial PRIMARY KEY,
  user_id    integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  title      text NOT NULL,
  details    text,
  status     text NOT NULL DEFAULT 'new' CHECK (status IN ('new', 'planned', 'doing', 'done', 'declined')),
  admin_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
