import { Database } from "bun:sqlite";

export interface Migration {
  readonly id: number;
  readonly sql: string;
}

/** Numbered and append-only. Never edit a shipped migration; add a new one. */
export const MIGRATIONS: ReadonlyArray<Migration> = [
  {
    id: 1,
    sql: `
      CREATE TABLE accounts (
        id TEXT PRIMARY KEY,
        label TEXT NOT NULL,
        key_hint TEXT NOT NULL,
        fingerprint TEXT NOT NULL,
        enabled INTEGER NOT NULL DEFAULT 1,
        position INTEGER NOT NULL,
        revoked INTEGER NOT NULL DEFAULT 0,
        key_version INTEGER NOT NULL DEFAULT 1,
        plan_id TEXT,
        plan_renews_at INTEGER,
        plan_checked_at INTEGER,
        handle TEXT,
        last_success_at INTEGER,
        last_error_at INTEGER,
        last_error_kind TEXT,
        last_error_status INTEGER,
        created_at INTEGER NOT NULL
      );
      CREATE TABLE readings (
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        at INTEGER NOT NULL,
        five_used REAL, five_cap REAL, five_resets INTEGER,
        week_used REAL, week_cap REAL, week_resets INTEGER,
        monthly_remaining REAL,
        monthly_granted REAL,
        PRIMARY KEY (account_id, at)
      );
      CREATE TABLE spend (
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        span TEXT NOT NULL CHECK (span IN ('period', 'today')),
        at INTEGER NOT NULL,
        cost REAL NOT NULL, tokens_in INTEGER NOT NULL, tokens_out INTEGER NOT NULL, requests INTEGER NOT NULL,
        PRIMARY KEY (account_id, span)
      );
      CREATE TABLE log_files (path TEXT PRIMARY KEY, created INTEGER, offset INTEGER NOT NULL);
      CREATE TABLE turns (
        file TEXT NOT NULL,
        at INTEGER NOT NULL,
        model TEXT NOT NULL,
        project TEXT NOT NULL,
        cost REAL NOT NULL,
        tokens_in INTEGER NOT NULL,
        tokens_out INTEGER NOT NULL,
        cache_read INTEGER NOT NULL
      );
      CREATE INDEX turns_at ON turns(at);
      CREATE INDEX turns_file ON turns(file);
      CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
    `,
  },
  { id: 2, sql: "CREATE UNIQUE INDEX accounts_fingerprint ON accounts(fingerprint)" },
  {
    id: 3,
    sql: `
      CREATE TABLE days (
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        day TEXT NOT NULL,
        cost REAL NOT NULL,
        requests INTEGER NOT NULL,
        peak_five REAL NOT NULL,
        peak_week REAL NOT NULL,
        cap_hits INTEGER NOT NULL,
        PRIMARY KEY (account_id, day)
      );
      CREATE TABLE alert_state (
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        kind TEXT NOT NULL,
        window_key TEXT NOT NULL,
        fired_at INTEGER NOT NULL,
        PRIMARY KEY (account_id, kind)
      );
    `,
  },
];

const PRAGMAS = [
  "PRAGMA journal_mode = WAL",
  "PRAGMA synchronous = NORMAL",
  "PRAGMA busy_timeout = 5000",
  "PRAGMA foreign_keys = ON",
  "PRAGMA journal_size_limit = 33554432",
];

/** Refuses to open a database written by a newer build, rather than corrupt it. */
export class DatabaseTooNew extends Error {
  override readonly name = "DatabaseTooNew";
}

/** Opens (or creates) the database and runs pending migrations. Vitals' `openDatabase` pattern. */
export const openDatabase = (path: string, migrations: ReadonlyArray<Migration> = MIGRATIONS): Database => {
  const db = new Database(path, { create: true, strict: true });
  for (const pragma of PRAGMAS) db.run(pragma);
  db.run("CREATE TABLE IF NOT EXISTS migrations (id INTEGER PRIMARY KEY, applied_at INTEGER NOT NULL)");
  const applied = new Set(db.query<{ id: number }, []>("SELECT id FROM migrations").all().map((r) => r.id));
  const highest = Math.max(0, ...migrations.map((m) => m.id));
  if ([...applied].some((id) => id > highest)) {
    db.close();
    throw new DatabaseTooNew(`database at ${path} is from a newer Tally; update Tally`);
  }
  for (const migration of [...migrations].sort((a, b) => a.id - b.id)) {
    if (applied.has(migration.id)) continue;
    db.transaction(() => {
      db.run(migration.sql);
      db.run("INSERT INTO migrations (id, applied_at) VALUES (?, ?)", [migration.id, Date.now()]);
    })();
  }
  return db;
};
