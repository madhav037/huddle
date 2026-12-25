-- Admin notifications: one-off messages (now or scheduled) and automatic rules.
CREATE TABLE rules (
  id         serial PRIMARY KEY,
  kind       text NOT NULL CHECK (kind IN ('no_events', 'no_posts')),
  days       integer NOT NULL CHECK (days BETWEEN 1 AND 365),
  title      text NOT NULL,
  body       text NOT NULL,
  style      text NOT NULL DEFAULT 'push' CHECK (style IN ('push', 'popup')),
  user_ids   integer[], -- null = everyone active
  active     boolean NOT NULL DEFAULT true,
  created_by integer REFERENCES users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- When a rule last fired for a person; the rule waits `days` before firing for them again.
CREATE TABLE rule_sends (
  rule_id integer NOT NULL REFERENCES rules(id) ON DELETE CASCADE,
  user_id integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  sent_at timestamptz NOT NULL,
  PRIMARY KEY (rule_id, user_id)
);

CREATE TABLE messages (
  id         serial PRIMARY KEY,
  title      text NOT NULL,
  body       text NOT NULL,
  style      text NOT NULL DEFAULT 'push' CHECK (style IN ('push', 'popup')),
  user_ids   integer[], -- null = everyone active except the sender
  send_at    timestamptz NOT NULL DEFAULT now(),
  sent_at    timestamptz,
  rule_id    integer REFERENCES rules(id) ON DELETE SET NULL,
  created_by integer REFERENCES users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX messages_due ON messages(send_at) WHERE sent_at IS NULL;

CREATE TABLE message_seen (
  message_id integer NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
  user_id    integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  seen_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (message_id, user_id)
);
