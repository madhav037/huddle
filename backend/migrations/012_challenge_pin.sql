-- One pinned place for the whole challenge. Without it, a location-checked challenge uses each person's own spot.
ALTER TABLE challenges
  ADD COLUMN place_lat double precision CHECK (place_lat BETWEEN -90 AND 90),
  ADD COLUMN place_lng double precision CHECK (place_lng BETWEEN -180 AND 180),
  ADD CONSTRAINT challenge_pin_whole CHECK ((place_lat IS NULL) = (place_lng IS NULL));
