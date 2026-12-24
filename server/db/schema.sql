CREATE TABLE IF NOT EXISTS daily_boards (
  board_date DATE PRIMARY KEY,
  seed TEXT NOT NULL,
  grid_size SMALLINT NOT NULL DEFAULT 4,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS match_history (
  id BIGSERIAL PRIMARY KEY,
  room_code TEXT NOT NULL,
  mode TEXT NOT NULL,
  player_count SMALLINT NOT NULL,
  rounds_played SMALLINT NOT NULL,
  fold_permanent BOOLEAN NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS solo_scores (
  id BIGSERIAL PRIMARY KEY,
  board_date DATE,
  display_name TEXT NOT NULL,
  score INTEGER NOT NULL,
  word_count SMALLINT NOT NULL,
  fold_permanent BOOLEAN NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
