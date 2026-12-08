require "sqlite3"

database_file = ENV["APP_ENV"] == "test" ? "test/weather_test.db" : "weather.db"

DB = SQLite3::Database.new(File.join(__dir__, database_file))

DB.execute("PRAGMA foreign_keys = ON")

DB.execute(<<~SQL)
	CREATE TABLE IF NOT EXISTS locations (
		id INTEGER PRIMARY KEY,
		slug TEXT NOT NULL UNIQUE,
		latitude REAL NOT NULL CHECK (latitude BETWEEN -90 AND 90),
		longitude REAL NOT NULL CHECK (longitude BETWEEN -180 AND 180),
	  timezone TEXT NOT NULL DEFAULT 'UTC'
	);
SQL

DB.execute(<<~SQL)
  CREATE TABLE IF NOT EXISTS retrievals (
    id INTEGER PRIMARY KEY,
    location_id INTEGER NOT NULL REFERENCES locations(id),
    retrieved_at TEXT NOT NULL,
    forecast_init TEXT,
    status TEXT NOT NULL CHECK (status IN ('complete', 'incomplete', 'empty', 'failed')),
    expected_count INTEGER,
    received_count INTEGER NOT NULL,
    valid_count INTEGER NOT NULL,
    invalid_count INTEGER NOT NULL
  );
SQL

DB.execute(<<~SQL)
	CREATE TABLE IF NOT EXISTS forecast_entries (
		id INTEGER PRIMARY KEY,
		retrieval_id INTEGER NOT NULL REFERENCES retrievals(id),
		sequence_number INTEGER NOT NULL,
		timepoint INTEGER,
		temp2m REAL,
		raw_data TEXT NOT NULL,
		status TEXT NOT NULL CHECK (status IN ('valid', 'invalid')),
		UNIQUE (retrieval_id, sequence_number)
	);
SQL