CREATE TABLE users (
  id              serial PRIMARY KEY,
  username        text NOT NULL UNIQUE,
  display_name    text NOT NULL,
  password_hash   text NOT NULL,
  color           text NOT NULL,
  avatar_url      text,
  birthday        date,
  is_admin        boolean NOT NULL DEFAULT false,
  active          boolean NOT NULL DEFAULT true,
  status_text     text,
  status_until    timestamptz,
  sync_visibility text NOT NULL DEFAULT 'private' CHECK (sync_visibility IN ('private', 'everyone')),
  created_at      timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE lists (
  id         serial PRIMARY KEY,
  owner_id   integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name       text NOT NULL,
  emoji      text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE list_members (
  list_id integer NOT NULL REFERENCES lists(id) ON DELETE CASCADE,
  user_id integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  PRIMARY KEY (list_id, user_id)
);
CREATE INDEX list_members_user ON list_members(user_id);

CREATE TABLE events (
  id          serial PRIMARY KEY,
  owner_id    integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  title       text NOT NULL,
  notes       text,
  location    text,
  starts_at   timestamptz NOT NULL,
  ends_at     timestamptz NOT NULL,
  all_day     boolean NOT NULL DEFAULT false,
  kind        text NOT NULL DEFAULT 'event' CHECK (kind IN ('event', 'plan', 'trip')),
  source      text NOT NULL DEFAULT 'manual' CHECK (source IN ('manual', 'device')),
  external_id text,
  visibility  text NOT NULL DEFAULT 'private' CHECK (visibility IN ('everyone', 'lists', 'private')),
  color       text,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  CHECK (ends_at >= starts_at),
  UNIQUE (owner_id, external_id)
);
CREATE INDEX events_time ON events(starts_at, ends_at);

CREATE TABLE event_lists (
  event_id integer NOT NULL REFERENCES events(id) ON DELETE CASCADE,
  list_id  integer NOT NULL REFERENCES lists(id) ON DELETE CASCADE,
  PRIMARY KEY (event_id, list_id)
);
CREATE INDEX event_lists_list ON event_lists(list_id);

CREATE TABLE event_attendees (
  event_id integer NOT NULL REFERENCES events(id) ON DELETE CASCADE,
  user_id  integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  rsvp     text NOT NULL DEFAULT 'pending' CHECK (rsvp IN ('pending', 'going', 'maybe', 'declined')),
  PRIMARY KEY (event_id, user_id)
);
CREATE INDEX event_attendees_user ON event_attendees(user_id);

CREATE TABLE poll_options (
  id         serial PRIMARY KEY,
  event_id   integer NOT NULL REFERENCES events(id) ON DELETE CASCADE,
  starts_at  timestamptz NOT NULL,
  ends_at    timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (ends_at >= starts_at)
);

CREATE TABLE poll_votes (
  option_id integer NOT NULL REFERENCES poll_options(id) ON DELETE CASCADE,
  user_id   integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  PRIMARY KEY (option_id, user_id)
);

CREATE TABLE comments (
  id         serial PRIMARY KEY,
  event_id   integer NOT NULL REFERENCES events(id) ON DELETE CASCADE,
  user_id    integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  body       text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX comments_event ON comments(event_id);

CREATE TABLE media (
  id         serial PRIMARY KEY,
  user_id    integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  day        date NOT NULL,
  event_id   integer REFERENCES events(id) ON DELETE CASCADE,
  kind       text NOT NULL CHECK (kind IN ('photo', 'video')),
  url        text NOT NULL,
  thumb_url  text,
  public_id  text NOT NULL,
  caption    text,
  width      integer,
  height     integer,
  duration   real,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX media_day ON media(day);
CREATE INDEX media_event ON media(event_id);

CREATE TABLE devices (
  token      text PRIMARY KEY,
  user_id    integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  platform   text NOT NULL CHECK (platform IN ('android', 'ios')),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX devices_user ON devices(user_id);
