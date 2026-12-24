-- Shared example library. One row in `cells` is one meaning of a word, set in one
-- followed object, at one level band, with its sentences. Phones read; only the server writes.
-- D1 bills by rows read and written, so a cell and its sentences are a single row.

CREATE TABLE IF NOT EXISTS senses (
  word TEXT NOT NULL,        -- headword, lowercased, single spaces
  rank INTEGER NOT NULL,     -- 1 is the most common meaning
  headword TEXT NOT NULL,    -- as printed on the card
  pos TEXT NOT NULL,
  zh TEXT NOT NULL,
  en TEXT NOT NULL,
  PRIMARY KEY (word, rank)
) WITHOUT ROWID;

-- A public thing learners follow: a sport, team, band, game.
CREATE TABLE IF NOT EXISTS objects (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL,
  about TEXT NOT NULL,
  wikidata TEXT UNIQUE,
  avoid TEXT NOT NULL DEFAULT '[]',  -- JSON list of names sentences must not mention
  created_at TEXT NOT NULL
);

-- What learners typed, stored only as a SHA-256 of the normalized text.
-- object_id NULL: about the learner's own life, never stored or shared. -1: unsuitable topic.
CREATE TABLE IF NOT EXISTS aliases (
  key TEXT PRIMARY KEY,
  object_id INTEGER,
  created_at TEXT NOT NULL
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS cells (
  word TEXT NOT NULL,
  rank INTEGER NOT NULL,
  object_id INTEGER NOT NULL,          -- 0: no object, ordinary life
  band INTEGER NOT NULL,               -- 1 A1-A2, 2 B1-B2, 3 C1-C2
  fit TEXT NOT NULL,                   -- natural, stretched, none
  reason TEXT NOT NULL DEFAULT '',
  related TEXT NOT NULL DEFAULT '[]',  -- JSON list of {term, zh, en}
  examples TEXT NOT NULL DEFAULT '[]', -- JSON list of {n, en, zh, score}, only sentences that passed every check
  retired TEXT NOT NULL DEFAULT '[]',  -- JSON list of n, sentences learners reported
  written INTEGER NOT NULL,            -- sentences the model wrote
  kept INTEGER NOT NULL,               -- sentences that passed every check
  dropped TEXT NOT NULL DEFAULT '{}',  -- JSON count of dropped sentences by reason
  prompt INTEGER NOT NULL,             -- version in prompts.json
  created_at TEXT NOT NULL,
  PRIMARY KEY (word, rank, object_id, band)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS devices (
  digest TEXT PRIMARY KEY,             -- SHA-256 of the device token
  label TEXT NOT NULL,
  daily_cells INTEGER NOT NULL DEFAULT 300,
  active INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS reports (
  word TEXT NOT NULL,
  rank INTEGER NOT NULL,
  object_id INTEGER NOT NULL,
  band INTEGER NOT NULL,
  n INTEGER NOT NULL,
  device TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (word, rank, object_id, band, n, device)
) WITHOUT ROWID;

-- Daily totals per device and object. No words, sentences or learner text.
CREATE TABLE IF NOT EXISTS usage (
  day TEXT NOT NULL,
  device TEXT NOT NULL,
  object_id INTEGER NOT NULL,          -- 0: no interest. -2: a private interest
  band INTEGER NOT NULL,
  requests INTEGER NOT NULL,
  senses INTEGER NOT NULL,             -- meanings asked for
  served INTEGER NOT NULL,             -- answered from the library with no model call
  generated INTEGER NOT NULL,          -- cells written to the library
  private INTEGER NOT NULL,            -- cells written for one device only
  pending INTEGER NOT NULL,
  calls INTEGER NOT NULL,              -- model calls
  tokens_hit INTEGER NOT NULL,
  tokens_miss INTEGER NOT NULL,
  tokens_out INTEGER NOT NULL,
  ms INTEGER NOT NULL,
  PRIMARY KEY (day, device, object_id, band)
) WITHOUT ROWID;

-- The study note for one meaning: when to use it, a common mistake, two easily confused
-- expressions. Written once and shared by everyone.
CREATE TABLE IF NOT EXISTS lessons (
  word TEXT NOT NULL,
  rank INTEGER NOT NULL,
  usage TEXT NOT NULL,
  caution TEXT NOT NULL,
  comparisons TEXT NOT NULL,       -- JSON [{term, zh, en}]
  prompt INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (word, rank)
) WITHOUT ROWID;

-- A sentence from a built-in card: which meaning the word has in it, and its Chinese
-- translation. The key is the SHA-256 of the word and the sentence; the English is not stored.
CREATE TABLE IF NOT EXISTS lines (
  key TEXT PRIMARY KEY,
  rank INTEGER NOT NULL,
  zh TEXT NOT NULL,
  created_at TEXT NOT NULL
) WITHOUT ROWID;

-- A dictionary sense, a dictionary example or a sentence printed on a built-in card, translated
-- once for everyone. The key is the SHA-256 of the unit; neither the English nor the word is stored.
CREATE TABLE IF NOT EXISTS translations (
  key TEXT PRIMARY KEY,
  zh TEXT NOT NULL,
  created_at TEXT NOT NULL
) WITHOUT ROWID;
