-- Sessions: a login token carries the version it was issued with. Changing or resetting a
-- password bumps it, which signs out every older token. Tokens from before this count as 0.
ALTER TABLE users ADD COLUMN token_version integer NOT NULL DEFAULT 0;

-- Photos outlive their event. Media without an event is normally visible to everyone, so one
-- whose event was deleted is flagged: only its uploader may see it (see mediaVisible()).
ALTER TABLE media ADD COLUMN uploader_only boolean NOT NULL DEFAULT false;
ALTER TABLE media DROP CONSTRAINT media_event_id_fkey;
ALTER TABLE media ADD CONSTRAINT media_event_id_fkey
  FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE SET NULL;

-- A trigger, so every way of deleting an event is covered (by hand, phone sync, cascades).
CREATE FUNCTION media_event_gone() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.uploader_only := true;
  RETURN NEW;
END $$;
CREATE TRIGGER media_event_gone BEFORE UPDATE OF event_id ON media
  FOR EACH ROW WHEN (OLD.event_id IS NOT NULL AND NEW.event_id IS NULL)
  EXECUTE FUNCTION media_event_gone();
