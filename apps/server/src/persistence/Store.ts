import type { Database } from "bun:sqlite";

import { SettingsPatch, type DailyRollup, type Problem, type Settings, type Spend } from "@tally/contracts";
import { localDay, type DayTotals, type Sample, type Turn } from "@tally/core";
import * as Schema from "effect/Schema";

import type { Usage } from "../commandcode/decode.ts";

/** An account as stored. The key lives in the OS secret store, never here. */
export interface AccountRow {
  readonly id: string;
  readonly label: string;
  readonly keyHint: string;
  readonly fingerprint: string;
  readonly enabled: boolean;
  readonly position: number;
  readonly revoked: boolean;
  readonly keyVersion: number;
  readonly planId: string | null;
  readonly planRenewsAt: number | null;
  readonly planCheckedAt: number | null;
  readonly handle: string | null;
  readonly lastSuccessAt: number | null;
  readonly lastError: { readonly at: number; readonly problem: Problem } | null;
}

export interface Reading extends Usage {
  readonly at: number;
}

interface RawAccount {
  id: string;
  label: string;
  key_hint: string;
  fingerprint: string;
  enabled: number;
  position: number;
  revoked: number;
  key_version: number;
  plan_id: string | null;
  plan_renews_at: number | null;
  plan_checked_at: number | null;
  handle: string | null;
  last_success_at: number | null;
  last_error_at: number | null;
  last_error_kind: Problem["kind"] | null;
  last_error_status: number | null;
}

interface RawReading {
  at: number;
  five_used: number | null;
  five_cap: number | null;
  five_resets: number | null;
  week_used: number | null;
  week_cap: number | null;
  week_resets: number | null;
  monthly_remaining: number | null;
  monthly_granted: number | null;
}

const toAccount = (r: RawAccount): AccountRow => ({
  id: r.id,
  label: r.label,
  keyHint: r.key_hint,
  fingerprint: r.fingerprint,
  enabled: r.enabled === 1,
  position: r.position,
  revoked: r.revoked === 1,
  keyVersion: r.key_version,
  planId: r.plan_id,
  planRenewsAt: r.plan_renews_at,
  planCheckedAt: r.plan_checked_at,
  handle: r.handle,
  lastSuccessAt: r.last_success_at,
  lastError:
    r.last_error_at === null || r.last_error_kind === null
      ? null
      : { at: r.last_error_at, problem: { kind: r.last_error_kind, status: r.last_error_status } },
});

const toReading = (r: RawReading & { monthly_remaining: number }): Reading => ({
  at: r.at,
  fiveHour: r.five_cap === null ? null : { used: r.five_used ?? 0, cap: r.five_cap, resetsAt: r.five_resets },
  weekly: r.week_cap === null ? null : { used: r.week_used ?? 0, cap: r.week_cap, resetsAt: r.week_resets },
  monthlyRemaining: r.monthly_remaining,
  monthlyGranted: r.monthly_granted,
});

/** Plan sentinel stored for free-tier accounts, so "checked, no subscription" differs from "never checked". */
export const FREE_PLAN_ID = "__free__";

export const DEFAULT_SETTINGS: Settings = {
  refreshMinutes: 5,
  logLevel: "info",
  labelStyle: "focused",
  alertMode: "off",
  alertAt: 80,
  alertRevoked: false,
};

const decodeSettings = Schema.decodeUnknownSync(SettingsPatch);

/** Typed queries over `tally.sqlite`. Synchronous: bun:sqlite is fast and the engine is single-threaded. */
export class Store {
  readonly db: Database;
  constructor(db: Database) {
    this.db = db;
  }

  // MARK: Accounts

  accounts(): Array<AccountRow> {
    return this.db.query<RawAccount, []>("SELECT * FROM accounts ORDER BY position, created_at").all().map(toAccount);
  }

  account(id: string): AccountRow | null {
    const row = this.db.query<RawAccount, [string]>("SELECT * FROM accounts WHERE id = ?").get(id);
    return row === null ? null : toAccount(row);
  }

  insertAccount(a: { id: string; label: string; keyHint: string; fingerprint: string; enabled: boolean }, now: number): void {
    const position = this.db.query<{ n: number }, []>("SELECT COALESCE(MAX(position) + 1, 0) AS n FROM accounts").get()?.n ?? 0;
    this.db.run(
      "INSERT INTO accounts (id, label, key_hint, fingerprint, enabled, position, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
      [a.id, a.label, a.keyHint, a.fingerprint, a.enabled ? 1 : 0, position, now],
    );
  }

  rename(id: string, label: string): void {
    this.db.run("UPDATE accounts SET label = ? WHERE id = ?", [label, id]);
  }

  setEnabled(id: string, enabled: boolean): void {
    this.db.run("UPDATE accounts SET enabled = ? WHERE id = ?", [enabled ? 1 : 0, id]);
  }

  /** A new key: bump the version so in-flight reads of the old key are dropped, and forget its data. */
  replaceKey(id: string, keyHint: string, fingerprint: string): void {
    this.db.transaction(() => {
      this.db.run(
        `UPDATE accounts SET key_hint = ?, fingerprint = ?, key_version = key_version + 1, revoked = 0,
           plan_id = NULL, plan_renews_at = NULL, plan_checked_at = NULL, handle = NULL,
           last_error_at = NULL, last_error_kind = NULL, last_error_status = NULL WHERE id = ?`,
        [keyHint, fingerprint, id],
      );
      this.db.run("DELETE FROM readings WHERE account_id = ?", [id]);
      this.db.run("DELETE FROM spend WHERE account_id = ?", [id]);
    })();
  }

  reorder(ids: ReadonlyArray<string>): void {
    this.db.transaction(() => ids.forEach((id, i) => this.db.run("UPDATE accounts SET position = ? WHERE id = ?", [i, id])))();
  }

  removeAccount(id: string): void {
    this.db.run("DELETE FROM accounts WHERE id = ?", [id]);
  }

  markSuccess(id: string, at: number): void {
    this.db.run(
      "UPDATE accounts SET revoked = 0, last_success_at = ?, last_error_at = NULL, last_error_kind = NULL, last_error_status = NULL WHERE id = ?",
      [at, id],
    );
  }

  markError(id: string, at: number, problem: Problem): void {
    this.db.run(
      // Only a good read clears `revoked`: an offline or server error says nothing about the key.
      "UPDATE accounts SET revoked = MAX(revoked, ?), last_error_at = ?, last_error_kind = ?, last_error_status = ? WHERE id = ?",
      [problem.kind === "revoked" ? 1 : 0, at, problem.kind, problem.status, id],
    );
  }

  /** `planId` null means checked and free. */
  setPlan(id: string, planId: string | null, renewsAt: number | null, checkedAt: number): void {
    this.db.run("UPDATE accounts SET plan_id = ?, plan_renews_at = ?, plan_checked_at = ? WHERE id = ?", [
      planId ?? FREE_PLAN_ID,
      renewsAt,
      checkedAt,
      id,
    ]);
  }

  /** Forces the next refresh to re-read the subscription (Re-check). */
  expirePlan(id: string): void {
    this.db.run("UPDATE accounts SET plan_checked_at = NULL WHERE id = ?", [id]);
  }

  setHandle(id: string, handle: string): void {
    this.db.run("UPDATE accounts SET handle = ? WHERE id = ?", [handle, id]);
  }

  // MARK: Readings

  addReading(id: string, r: Reading): void {
    this.db.run(
      `INSERT OR REPLACE INTO readings (account_id, at, five_used, five_cap, five_resets, week_used, week_cap, week_resets,
         monthly_remaining, monthly_granted) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        id,
        r.at,
        r.fiveHour?.used ?? null,
        r.fiveHour?.cap ?? null,
        r.fiveHour?.resetsAt ?? null,
        r.weekly?.used ?? null,
        r.weekly?.cap ?? null,
        r.weekly?.resetsAt ?? null,
        r.monthlyRemaining,
        r.monthlyGranted,
      ],
    );
  }

  latestReading(id: string): Reading | null {
    const row = this.db.query<RawReading, [string]>(
      "SELECT * FROM readings WHERE account_id = ? AND monthly_remaining IS NOT NULL ORDER BY at DESC LIMIT 1",
    ).get(id);
    return row === null || row.monthly_remaining === null ? null : toReading({ ...row, monthly_remaining: row.monthly_remaining });
  }

  /** 5 hour samples since `since`, oldest first. */
  samples(id: string, since: number): Array<Sample> {
    return this.db
      .query<{ at: number; five_used: number; five_cap: number; five_resets: number | null }, [string, number]>(
        "SELECT at, five_used, five_cap, five_resets FROM readings WHERE account_id = ? AND at >= ? AND five_cap IS NOT NULL ORDER BY at",
      )
      .all(id, since)
      .map((r) => ({ at: r.at, used: r.five_used, cap: r.five_cap, resetsAt: r.five_resets }));
  }

  /** Weekly samples since `since`, oldest first, in the same shape as the 5 hour ones. */
  weeklySamples(id: string, since: number): Array<Sample> {
    return this.db
      .query<{ at: number; week_used: number; week_cap: number; week_resets: number | null }, [string, number]>(
        "SELECT at, week_used, week_cap, week_resets FROM readings WHERE account_id = ? AND at >= ? AND week_cap IS NOT NULL ORDER BY at",
      )
      .all(id, since)
      .map((r) => ({ at: r.at, used: r.week_used, cap: r.week_cap, resetsAt: r.week_resets }));
  }

  /** A v0.5 history sample: 5 hour numbers only, no monthly reading. */
  addSample(id: string, s: Sample): void {
    this.db.run(
      "INSERT OR IGNORE INTO readings (account_id, at, five_used, five_cap, five_resets, monthly_remaining) VALUES (?, ?, ?, ?, ?, NULL)",
      [id, s.at, s.used, s.cap, s.resetsAt],
    );
  }

  countReadings(): number {
    return this.db.query<{ n: number }, []>("SELECT COUNT(*) AS n FROM readings").get()?.n ?? 0;
  }

  // MARK: Spend

  setSpend(id: string, span: "period" | "today", at: number, spend: Spend | null): void {
    if (spend === null) {
      this.db.run("DELETE FROM spend WHERE account_id = ? AND span = ?", [id, span]);
      return;
    }
    this.db.run(
      "INSERT OR REPLACE INTO spend (account_id, span, at, cost, tokens_in, tokens_out, requests) VALUES (?, ?, ?, ?, ?, ?, ?)",
      [id, span, at, spend.cost, spend.tokensIn, spend.tokensOut, spend.requests],
    );
  }

  /** Today's spend only counts if it was read today. */
  spend(id: string, span: "period" | "today", todayStart: number): Spend | null {
    const row = this.db
      .query<{ at: number; cost: number; tokens_in: number; tokens_out: number; requests: number }, [string, string]>(
        "SELECT * FROM spend WHERE account_id = ? AND span = ?",
      )
      .get(id, span);
    if (row === null || (span === "today" && row.at < todayStart)) return null;
    return { cost: row.cost, tokensIn: row.tokens_in, tokensOut: row.tokens_out, requests: row.requests };
  }

  // MARK: cmd logs

  logFile(path: string): { created: number | null; offset: number } | null {
    return this.db.query<{ created: number | null; offset: number }, [string]>("SELECT created, offset FROM log_files WHERE path = ?").get(path);
  }

  /** A shorter or re-created file starts over: its old turns go too. */
  resetLogFile(path: string): void {
    this.db.transaction(() => {
      this.db.run("DELETE FROM turns WHERE file = ?", [path]);
      this.db.run("DELETE FROM log_files WHERE path = ?", [path]);
    })();
  }

  appendTurns(path: string, created: number | null, offset: number, turns: ReadonlyArray<Turn>): void {
    this.db.transaction(() => {
      for (const t of turns) {
        this.db.run(
          "INSERT INTO turns (file, at, model, project, cost, tokens_in, tokens_out, cache_read) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
          [path, t.at, t.model, t.project, t.cost, t.tokensIn, t.tokensOut, t.cacheRead],
        );
      }
      this.db.run("INSERT OR REPLACE INTO log_files (path, created, offset) VALUES (?, ?, ?)", [path, created, offset]);
    })();
  }

  turnsSince(since: number): Array<Turn> {
    return this.db
      .query<{ at: number; model: string; project: string; cost: number; tokens_in: number; tokens_out: number; cache_read: number }, [number]>(
        "SELECT at, model, project, cost, tokens_in, tokens_out, cache_read FROM turns WHERE at >= ? ORDER BY at",
      )
      .all(since)
      .map((r) => ({ at: r.at, model: r.model, project: r.project, cost: r.cost, tokensIn: r.tokens_in, tokensOut: r.tokens_out, cacheRead: r.cache_read }));
  }

  lastTurnAt(): number | null {
    return this.db.query<{ at: number | null }, []>("SELECT MAX(at) AS at FROM turns").get()?.at ?? null;
  }

  countTurns(): number {
    return this.db.query<{ n: number }, []>("SELECT COUNT(*) AS n FROM turns").get()?.n ?? 0;
  }

  // MARK: Settings

  setting(key: string): string | null {
    return this.db.query<{ value: string }, [string]>("SELECT value FROM settings WHERE key = ?").get(key)?.value ?? null;
  }

  setSetting(key: string, value: string): void {
    this.db.run("INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)", [key, value]);
  }

  /** Saved settings over the defaults. `onInvalid` hears each saved value that no longer decodes. */
  settings(onInvalid?: (key: string, value: unknown) => void): Settings {
    const raw = this.setting("settings");
    if (raw === null) return DEFAULT_SETTINGS;
    let saved: unknown;
    try {
      saved = JSON.parse(raw);
    } catch {
      return DEFAULT_SETTINGS;
    }
    if (typeof saved !== "object" || saved === null) return DEFAULT_SETTINGS;
    // Key by key, so a value an older build saved (a renamed label style) resets only that key.
    const settings: Settings = { ...DEFAULT_SETTINGS };
    for (const [key, value] of Object.entries(saved)) {
      try {
        Object.assign(settings, decodeSettings({ [key]: value }));
      } catch {
        onInvalid?.(key, value);
      }
    }
    return settings;
  }

  saveSettings(settings: Settings): void {
    this.setSetting("settings", JSON.stringify(settings));
  }

  // MARK: Retention

  /** Readings older than 2 days and turns older than 90 days. Runs hourly. */
  prune(now: number): void {
    this.db.run("DELETE FROM readings WHERE at < ?", [now - 2 * 86_400_000]);
    this.db.run("DELETE FROM turns WHERE at < ?", [now - 90 * 86_400_000]);
    this.db.run("DELETE FROM days WHERE day < ?", [localDay(now - 400 * 86_400_000)]);
  }

  // MARK: Days

  day(id: string, day: string): DayTotals | null {
    const row = this.db
      .query<{ day: string; cost: number; requests: number; peak_five: number; peak_week: number; cap_hits: number }, [string, string]>(
        "SELECT day, cost, requests, peak_five, peak_week, cap_hits FROM days WHERE account_id = ? AND day = ?",
      )
      .get(id, day);
    return row === null ? null : { day: row.day, cost: row.cost, requests: row.requests, peakFive: row.peak_five, peakWeek: row.peak_week, capHits: row.cap_hits };
  }

  saveDay(id: string, d: DayTotals): void {
    this.db.run(
      "INSERT OR REPLACE INTO days (account_id, day, cost, requests, peak_five, peak_week, cap_hits) VALUES (?, ?, ?, ?, ?, ?, ?)",
      [id, d.day, d.cost, d.requests, d.peakFive, d.peakWeek, d.capHits],
    );
  }

  /** Rollups from `sinceDay` (`YYYY-MM-DD`) on, oldest first; one account or all. */
  days(sinceDay: string, id: string | null = null): Array<DailyRollup> {
    const rows = this.db
      .query<{ account_id: string; day: string; cost: number; requests: number; peak_five: number; peak_week: number; cap_hits: number }, [string, string | null, string | null]>(
        "SELECT * FROM days WHERE day >= ? AND (? IS NULL OR account_id = ?) ORDER BY day, account_id",
      )
      .all(sinceDay, id, id);
    return rows.map((r) => ({
      account: r.account_id as DailyRollup["account"],
      day: r.day,
      cost: r.cost,
      requests: r.requests,
      peakFive: r.peak_five,
      peakWeek: r.peak_week,
      capHits: r.cap_hits,
    }));
  }

  // MARK: Alerts

  /** The window an alert last fired for, so it fires once per window. */
  alertWindow(id: string, kind: string): string | null {
    return this.db.query<{ window_key: string }, [string, string]>("SELECT window_key FROM alert_state WHERE account_id = ? AND kind = ?").get(id, kind)?.window_key ?? null;
  }

  setAlertWindow(id: string, kind: string, windowKey: string | null, at: number): void {
    if (windowKey === null) this.db.run("DELETE FROM alert_state WHERE account_id = ? AND kind = ?", [id, kind]);
    else this.db.run("INSERT OR REPLACE INTO alert_state (account_id, kind, window_key, fired_at) VALUES (?, ?, ?, ?)", [id, kind, windowKey, at]);
  }
}
