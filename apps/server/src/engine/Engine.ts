import { createHash } from "node:crypto";
import { readdirSync, statSync } from "node:fs";
import { dirname, join } from "node:path";

import {
  DuplicateKey,
  KeyRejected,
  NoCmdLogin,
  NotFound,
  PROTOCOL_VERSION,
  SecretStoreError,
  type AccountId,
  type AccountState,
  type AccountView,
  type DailyRollup,
  type DoctorReport,
  type EngineEvent,
  type EngineInfo,
  type PlanView,
  type Probe,
  type Problem,
  type Settings,
  type SettingsPatch,
  type Snapshot,
  type Spend,
} from "@tally/contracts";
import {
  FREE_PLAN,
  dailyCsv,
  defaultLabel,
  estimatePace,
  nextCapAccount,
  sameWindow,
  keyHint,
  localDay,
  menuBar,
  monthlyRunsOutAt,
  monthlyWindow,
  planFit,
  planView,
  projectName,
  rollUp,
  roomiest,
  spanStart,
  spark,
  summarize,
  summaryText,
  trend,
  turnsCsv,
  windowView,
  type Room,
  type Turn,
} from "@tally/core";

import { SYSTEM_BIN, cliBinary, findInstalled, installCli } from "../cli/install.ts";
import { FetchFailed, type CommandCode } from "../commandcode/CommandCode.ts";
import type { SpendTotals, Window } from "../commandcode/decode.ts";
import { scanLogs, type CmdHome } from "../cmd/CmdHome.ts";
import type { Log } from "../logs/Log.ts";
import { FREE_PLAN_ID, type AccountRow, type Reading, type Store } from "../persistence/Store.ts";
import { SecretStoreFailure, type SecretStore } from "../secrets/Secrets.ts";

type Status =
  | { readonly kind: "ready"; readonly reading: Reading }
  /** The last good reading stays on screen, with the error that followed it. */
  | { readonly kind: "stale"; readonly reading: Reading; readonly problem: Problem }
  | { readonly kind: "failed"; readonly problem: Problem };

export interface EngineDeps {
  readonly store: Store;
  readonly secrets: SecretStore;
  readonly api: CommandCode;
  readonly cmd: CmdHome;
  readonly log: Log;
  readonly version: string;
  readonly now?: () => number;
}

const SUBSCRIPTION_TTL = 6 * 3_600_000;
const SPARK_SPAN = 24 * 3_600_000;

/**
 * Which window (and threshold) an alert fired for. A window is its reset time, matched with the
 * API's drift allowed; without one, the 5 hours from the hour it first fired in.
 */
interface AlertKey {
  readonly resetsAt: number | null;
  readonly hour: number;
  readonly at: number | null;
}

const WINDOW_HOURS = 5;

const decodeAlertKey = (stored: string): AlertKey | null => {
  let raw: unknown;
  try {
    raw = JSON.parse(stored);
  } catch {
    return null; // A key from an older build: fire once more and store the new form.
  }
  if (typeof raw !== "object" || raw === null) return null;
  const { resetsAt, hour, at } = raw as Record<string, unknown>;
  if (typeof hour !== "number" || !(resetsAt === null || typeof resetsAt === "number") || !(at === null || typeof at === "number")) return null;
  return { resetsAt, hour, at };
};

const sameAlert = (stored: string | null, key: AlertKey): boolean => {
  const fired = stored === null ? null : decodeAlertKey(stored);
  if (fired === null || fired.at !== key.at) return false;
  if (key.resetsAt === null || fired.resetsAt === null) return key.resetsAt === fired.resetsAt && key.hour - fired.hour >= 0 && key.hour - fired.hour < WINDOW_HOURS;
  return sameWindow(fired.resetsAt, key.resetsAt);
};
const CONCURRENCY = 4;

/** First 16 hex characters of the SHA-256 of the trimmed key; rejects the same key twice. */
export const fingerprint = (key: string): string => createHash("sha256").update(key.trim()).digest("hex").slice(0, 16);

const fraction = (w: Window | null): number | null => (w === null || w.cap <= 0 ? null : Math.min(Math.max(w.used / w.cap, 0), 1));

const newAccountId = (): string => crypto.randomUUID().toUpperCase();

const problemOf = (error: unknown): Problem => {
  if (error instanceof FetchFailed) return error.problem;
  if (error instanceof SecretStoreFailure) return { kind: "secretStore", status: null };
  return { kind: "offline", status: null };
};

const asSpend = (s: { cost: number; tokensIn: number; tokensOut: number; requests: number }): Spend => ({
  cost: s.cost,
  tokensIn: s.tokensIn,
  tokensOut: s.tokensOut,
  requests: s.requests,
});

/** The label's view of an account's numbers: a failed read keeps older ones on screen. */
const freshnessOf = (state: AccountState): "live" | "stale" | "offline" =>
  state._tag !== "Stale" ? "live" : state.problem.kind === "offline" ? "offline" : "stale";

/** Total bytes of the log files and the oldest one's last write. */
const logsSize = (dir: string): { bytes: number; since: number | null } => {
  let bytes = 0;
  let since: number | null = null;
  try {
    for (const name of readdirSync(dir)) {
      const stat = statSync(join(dir, name));
      if (!stat.isFile()) continue;
      bytes += stat.size;
      since = since === null ? stat.mtimeMs : Math.min(since, stat.mtimeMs);
    }
  } catch {
    // No logs folder yet: nothing written.
  }
  return { bytes, since: since === null ? null : Math.round(since) };
};

const pool = async <A>(items: ReadonlyArray<A>, limit: number, work: (item: A) => Promise<void>): Promise<void> => {
  const queue = [...items];
  await Promise.all(
    Array.from({ length: Math.min(limit, queue.length) }, async () => {
      for (let item = queue.shift(); item !== undefined; item = queue.shift()) await work(item);
    }),
  );
};

/**
 * The engine's state and policy: accounts, the refresh rules, and the snapshot every client reads.
 * Ported from v0.5's `UsageStore` and `AccountStore`. Persistence is SQLite; keys are in the OS
 * secret store; nothing here knows about UI, sockets or the OS.
 *
 * Refresh rules (unchanged from v0.5):
 * - A full refresh reads every enabled account whose key is not known to be revoked, 4 at a time.
 * - Revoked (401/403) drops the numbers and stops polling that account until its key is replaced
 *   or re-checked. Offline, server and secret-store errors keep the last good reading as stale.
 * - Spend is read with each successful reading; the subscription and Studio handle every 6 hours.
 * - A read that started before the account's key changed is dropped when it finishes.
 */
export class Engine {
  readonly startedAt: number;
  lastRefresh: number | null = null;
  awake = true;
  private readonly statuses = new Map<string, Status>();
  private readonly inFlight = new Set<string>();
  /** Fingerprints of keys being added or swapped in right now, so two calls can't both pass the duplicate check. */
  private readonly claimed = new Set<string>();
  private readonly changeListeners = new Set<() => void>();
  private readonly nudgeListeners = new Set<() => void>();
  private readonly eventListeners = new Set<(event: EngineEvent) => void>();
  private currentSettings: Settings;
  private readonly now: () => number;

  private readonly deps: EngineDeps;

  constructor(deps: EngineDeps) {
    this.deps = deps;
    this.now = deps.now ?? Date.now;
    this.startedAt = this.now();
    this.currentSettings = deps.store.settings((key, value) => deps.log.warn("settings", "saved setting ignored", { key, value }));
    deps.log.level = this.currentSettings.logLevel;
    for (const account of deps.store.accounts()) this.seedStatus(account);
  }

  // MARK: Subscriptions

  /** Called after anything a snapshot shows may have changed. Returns an unsubscribe. */
  onChange(listener: () => void): () => void {
    this.changeListeners.add(listener);
    return () => this.changeListeners.delete(listener);
  }

  /** Called when the refresh schedule should restart: interval change or wake. */
  onNudge(listener: () => void): () => void {
    this.nudgeListeners.add(listener);
    return () => this.nudgeListeners.delete(listener);
  }

  onEvent(listener: (event: EngineEvent) => void): () => void {
    this.eventListeners.add(listener);
    return () => this.eventListeners.delete(listener);
  }

  private changed(): void {
    for (const listener of this.changeListeners) listener();
  }

  private emit(event: EngineEvent): void {
    for (const listener of this.eventListeners) listener(event);
  }

  // MARK: Settings and power

  get settings(): Settings {
    return this.currentSettings;
  }

  updateSettings(patch: SettingsPatch): Settings {
    const before = this.currentSettings;
    this.currentSettings = { ...before, ...patch };
    this.deps.store.saveSettings(this.currentSettings);
    this.deps.log.level = this.currentSettings.logLevel;
    this.deps.log.info("settings", "settings changed", { before, after: this.currentSettings });
    if (before.refreshMinutes !== this.currentSettings.refreshMinutes) for (const l of this.nudgeListeners) l();
    this.changed();
    return this.currentSettings;
  }

  /** From the shell's sleep and wake notifications. No polling while asleep. */
  setAwake(awake: boolean): void {
    if (this.awake === awake) return;
    this.awake = awake;
    this.deps.log.info("power", awake ? "wake" : "sleep");
    for (const l of this.nudgeListeners) l();
  }

  // MARK: Refresh

  async refreshAll(): Promise<void> {
    const ids = this.deps.store
      .accounts()
      .filter((a) => a.enabled && !a.revoked)
      .map((a) => a.id);
    await this.read(ids, true);
  }

  /**
   * With `id`: reads that enabled account now, revoked or not, and re-reads its plan (Re-check).
   * With `ifOlderThanMs`: refreshes only if the last full refresh is older, or an enabled account
   * was never read (the panel just opened).
   */
  async refresh(options: { readonly id?: string; readonly ifOlderThanMs?: number } = {}): Promise<void> {
    if (options.id !== undefined) {
      const account = this.deps.store.account(options.id);
      if (account === null || !account.enabled) return;
      this.deps.store.expirePlan(account.id);
      await this.read([account.id], false);
      return;
    }
    if (options.ifOlderThanMs !== undefined) {
      const neverRead = this.deps.store.accounts().some((a) => a.enabled && !this.statuses.has(a.id));
      const fresh = this.lastRefresh !== null && this.now() - this.lastRefresh <= options.ifOlderThanMs;
      if (fresh && !neverRead) return;
    }
    await this.refreshAll();
  }

  private async read(requested: ReadonlyArray<string>, full: boolean): Promise<void> {
    const ids = requested.filter((id) => !this.inFlight.has(id));
    const started = this.now();
    // Any full refresh counts as "Updated", even with nothing to read (every account off or
    // revoked); otherwise the panel would say "never" and re-run on every open.
    if (full) this.lastRefresh = started;
    if (full) this.scan(started);
    if (ids.length === 0) {
      this.changed();
      return;
    }
    for (const id of ids) this.inFlight.add(id);
    this.changed();
    this.deps.log.debug("poller", "refresh started", { accounts: ids.length, full });
    try {
      await pool(ids, CONCURRENCY, (id) =>
        // One account's failure (a SQLite write, say) must not stop the others or leave it
        // marked in flight, which would skip it on every later refresh.
        this.readOne(id, started).catch((error: unknown) =>
          this.deps.log.error("poller", "read crashed", { account: id, error: error instanceof Error ? (error.stack ?? error.message) : String(error) }),
        ),
      );
    } finally {
      for (const id of ids) this.inFlight.delete(id);
      this.changed();
    }
  }

  /** Reads the cmd logs; cheap after the first run. */
  private scan(now: number): void {
    try {
      const result = scanLogs(this.deps.cmd, this.deps.store, now);
      if (result.turnsAdded > 0 || result.resets > 0) this.deps.log.info("logs", "cmd logs scanned", { ...result });
    } catch (error) {
      this.deps.log.warn("logs", "cmd log scan failed", { error: String(error) });
    }
  }

  /** One account's key read and requests. Everything after the usage read is best effort. */
  private async readOne(id: string, started: number): Promise<void> {
    const account = this.deps.store.account(id);
    if (account === null) return;
    const ctx = { account: id, keyHint: account.keyHint };
    let key: string;
    try {
      const saved = await this.deps.secrets.get(id);
      // No saved key reads as revoked; a refused read does not.
      if (saved === null) return this.fail(account, { kind: "revoked", status: null }, "no key in the secret store");
      key = saved;
      this.deps.log.protect(key);
    } catch (error) {
      return this.fail(account, problemOf(error), String(error));
    }

    let usage;
    try {
      usage = await this.deps.api.usage(key);
    } catch (error) {
      return this.fail(account, problemOf(error), String(error));
    }

    const todayStart = spanStart(started, 1);
    const [period, today] = await Promise.all([
      this.deps.api.spend(key, null).catch((e: unknown) => this.softFail("spend period", ctx, e)),
      this.deps.api.spend(key, todayStart).catch((e: unknown) => this.softFail("spend today", ctx, e)),
    ]);

    const planDue = account.planCheckedAt === null || started - account.planCheckedAt > SUBSCRIPTION_TTL;
    let plan: { readonly planId: string | null; readonly periodEnd: number | null } | undefined;
    let handle: string | null = null;
    if (planDue) {
      try {
        const subscription = await this.deps.api.subscription(key);
        plan = subscription === null ? { planId: null, periodEnd: null } : subscription;
      } catch (error) {
        this.softFail("subscription", ctx, error);
      }
      handle = await this.deps.api.handle(key).catch((e: unknown) => this.softFail("whoami", ctx, e));
    }

    // The key changed or the account went away while this read was in flight.
    const current = this.deps.store.account(id);
    if (current === null || current.keyVersion !== account.keyVersion) {
      this.deps.log.debug("poller", "stale read dropped", ctx);
      return;
    }
    const reading: Reading = { ...usage, at: this.now() };
    // After a restart or a failed read, the last stored reading stands in, so a window that was
    // already at its cap isn't counted as a new cap hit.
    const before = this.statuses.get(id);
    const previous = before !== undefined && before.kind !== "failed" ? before.reading : this.deps.store.latestReading(id);
    const sameFive = previous !== null && sameWindow(previous.fiveHour?.resetsAt ?? null, reading.fiveHour?.resetsAt ?? null);
    const previousFive = sameFive ? fraction(previous.fiveHour) : null;
    this.statuses.set(id, { kind: "ready", reading });
    this.deps.store.addReading(id, reading);
    this.deps.store.markSuccess(id, reading.at);
    this.deps.store.setSpend(id, "period", reading.at, period === null ? null : asSpend(period));
    this.deps.store.setSpend(id, "today", reading.at, today === null ? null : asSpend(today));
    if (plan !== undefined) this.deps.store.setPlan(id, plan.planId, plan.periodEnd, started);
    if (handle !== null) this.deps.store.setHandle(id, handle);
    this.deps.log.info("poller", "reading", {
      ...ctx,
      fiveHour: usage.fiveHour === null ? null : `${usage.fiveHour.used}/${usage.fiveHour.cap}`,
      weekly: usage.weekly === null ? null : `${usage.weekly.used}/${usage.weekly.cap}`,
      monthlyRemaining: usage.monthlyRemaining,
      todayCost: today?.cost ?? null,
      plan: plan === undefined ? "cached" : (plan.planId ?? "free"),
    });
    this.rollUp(id, reading, today, previousFive);
    this.checkAlert(current, reading);
  }

  /** Folds a reading into its account's day, for history, plan fit and the monthly forecast. */
  private rollUp(id: string, reading: Reading, today: SpendTotals | null, previousFive: number | null): void {
    const day = localDay(reading.at);
    const totals = rollUp(
      this.deps.store.day(id, day),
      { day, fiveHour: fraction(reading.fiveHour), weekly: fraction(reading.weekly), todayCost: today?.cost ?? null, todayRequests: today?.requests ?? null },
      previousFive,
    );
    this.deps.store.saveDay(id, totals);
  }

  /**
   * Fires the 5 hour alert at most once per window: in `willCap` mode when the forecast says the
   * window caps before it resets (or it already has), in `threshold` mode when use crosses
   * `settings.alertAt`. A raised threshold is a new alert for the same window.
   */
  private checkAlert(account: AccountRow, reading: Reading): void {
    const { alertMode: mode, alertAt: at } = this.currentSettings;
    const five = reading.fiveHour;
    if (mode === "off" || five === null || five.cap <= 0 || !account.enabled) return;
    const percent = Math.round(Math.min(five.used / five.cap, 1) * 100);
    if (mode === "threshold" && percent < at) {
      // Back under the line (a new window, or the threshold was raised): the next crossing fires again.
      if (percent < at - 10) this.deps.store.setAlertWindow(account.id, mode, null, reading.at);
      return;
    }
    const atCap = five.used >= five.cap;
    if (mode === "willCap" && !atCap && estimatePace(this.deps.store.samples(account.id, reading.at - SPARK_SPAN), reading.at)?._tag !== "CapAt") return;
    const key: AlertKey = { resetsAt: five.resetsAt, hour: Math.floor(reading.at / 3_600_000), at: mode === "threshold" ? at : null };
    if (sameAlert(this.deps.store.alertWindow(account.id, mode), key)) return;
    this.deps.store.setAlertWindow(account.id, mode, JSON.stringify(key), reading.at);
    this.deps.log.info("alerts", `${mode} alert`, { account: account.id, percent, at: key.at });
    this.emit({ _tag: "AlertFired", account: account.id as AccountId, label: account.label, kind: mode, percent, resetsAt: five.resetsAt });
  }

  private softFail(what: string, ctx: Record<string, unknown>, error: unknown): null {
    this.deps.log.warn("poller", `${what} failed`, { ...ctx, problem: problemOf(error) });
    return null;
  }

  private fail(account: AccountRow, problem: Problem, detail: string): void {
    // A revoked key stays revoked until a good read: an offline or server error on a re-check
    // says nothing about the key, so it's logged and the revoked state is kept.
    if (account.revoked && problem.kind !== "revoked") {
      this.deps.log.warn("poller", "re-check of a revoked key failed", { account: account.id, keyHint: account.keyHint, problem, detail });
      this.emit({ _tag: "RefreshFailed", account: account.id as AccountId, problem });
      return;
    }
    const previous = this.statuses.get(account.id);
    const wasRevoked = account.revoked;
    // A revoked key's old numbers would mislead; anything else keeps them.
    const reading = problem.kind === "revoked" ? undefined : previous?.kind === "failed" ? undefined : previous?.reading;
    this.statuses.set(account.id, reading === undefined ? { kind: "failed", problem } : { kind: "stale", reading, problem });
    this.deps.store.markError(account.id, this.now(), problem);
    this.deps.log.warn("poller", "refresh failed", { account: account.id, keyHint: account.keyHint, problem, detail });
    this.emit({ _tag: "RefreshFailed", account: account.id as AccountId, problem });
    if (problem.kind === "revoked" && !wasRevoked) {
      this.emit({ _tag: "KeyRevoked", account: account.id as AccountId });
      if (this.currentSettings.alertRevoked && account.enabled) {
        this.deps.log.info("alerts", "revoked alert", { account: account.id });
        this.emit({ _tag: "AlertFired", account: account.id as AccountId, label: account.label, kind: "revoked", percent: null, resetsAt: null });
      }
    }
  }

  private seedStatus(account: AccountRow): void {
    const reading = this.deps.store.latestReading(account.id);
    const error = account.lastError;
    if (account.revoked) this.statuses.set(account.id, { kind: "failed", problem: error?.problem ?? { kind: "revoked", status: null } });
    else if (reading !== null && error !== null && error.at > reading.at) this.statuses.set(account.id, { kind: "stale", reading, problem: error.problem });
    else if (reading !== null) this.statuses.set(account.id, { kind: "ready", reading });
    else if (error !== null) this.statuses.set(account.id, { kind: "failed", problem: error.problem });
  }

  // MARK: Accounts

  /** Validates a key without saving it. Usage must load; the plan is best effort. */
  async probe(rawKey: string): Promise<Probe & { readonly usage: Reading }> {
    const key = rawKey.trim();
    this.deps.log.protect(key);
    let usage;
    try {
      usage = await this.deps.api.usage(key);
    } catch (error) {
      const problem = problemOf(error);
      this.deps.log.warn("accounts", "key check failed", { keyHint: keyHint(key), problem });
      throw new KeyRejected({ problem });
    }
    let plan: PlanView | null = null;
    try {
      const subscription = await this.deps.api.subscription(key);
      plan = subscription === null ? FREE_PLAN : planView(subscription.planId, subscription.periodEnd);
    } catch {
      // Unknown plan: the label falls back to "Account".
    }
    const accounts = this.deps.store.accounts();
    const print = fingerprint(key);
    return {
      keyHint: keyHint(key),
      plan,
      suggestedLabel: defaultLabel(plan?.name ?? "Account", new Set(accounts.map((a) => a.label))),
      duplicateOf: (accounts.find((a) => a.fingerprint === print)?.id as AccountId | undefined) ?? null,
      usage: { ...usage, at: this.now() },
    };
  }

  /** Validates, saves the key, and shows the account straight away from the check's reading. */
  async add(rawKey: string, label?: string): Promise<AccountView> {
    const key = rawKey.trim();
    const print = fingerprint(key);
    return this.claim(print, async () => {
      const probe = await this.probe(key);
      if (probe.duplicateOf !== null) throw new DuplicateKey({ account: probe.duplicateOf });
      const id = newAccountId();
      await this.saveKey(id, key);
      const name = label?.trim() || probe.suggestedLabel;
      this.deps.store.insertAccount({ id, label: name, keyHint: probe.keyHint, fingerprint: print, enabled: true }, this.now());
      return this.finishAdd(id, name, probe);
    });
  }

  /** Runs `work` while holding a key's fingerprint; a second add or replace of the same key fails as a duplicate. */
  private async claim<A>(print: string, work: () => Promise<A>): Promise<A> {
    if (this.claimed.has(print)) {
      const existing = this.deps.store.accounts().find((a) => a.fingerprint === print);
      throw new DuplicateKey({ account: (existing?.id ?? "") as AccountId });
    }
    this.claimed.add(print);
    try {
      return await work();
    } finally {
      this.claimed.delete(print);
    }
  }

  private finishAdd(id: string, name: string, probe: Probe & { readonly usage: Reading }): AccountView {
    this.statuses.set(id, { kind: "ready", reading: probe.usage });
    this.deps.store.addReading(id, probe.usage);
    this.deps.store.markSuccess(id, probe.usage.at);
    if (this.deps.store.setting("focused") === null) this.deps.store.setSetting("focused", id);
    this.deps.log.info("accounts", "account added", { account: id, keyHint: probe.keyHint, label: name });
    this.changed();
    // The plan wasn't marked as checked, so this read also fetches spend and the Studio handle.
    void this.read([id], false);
    return this.viewOf(id);
  }

  async addCmdLogin(label?: string): Promise<AccountView> {
    const key = this.deps.cmd.loginKey();
    if (key === null) throw new NoCmdLogin();
    return this.add(key, label);
  }

  async update(patch: { readonly id: string; readonly label?: string; readonly enabled?: boolean; readonly key?: string }): Promise<void> {
    const account = this.require(patch.id);
    const label = patch.label?.trim();
    if (label !== undefined && label !== "" && label !== account.label) {
      this.deps.store.rename(account.id, label);
      this.deps.log.info("accounts", "renamed", { account: account.id, label });
    }
    if (patch.key !== undefined) await this.replaceKey(account, patch.key.trim());
    if (patch.enabled !== undefined && patch.enabled !== account.enabled) {
      this.deps.store.setEnabled(account.id, patch.enabled);
      this.deps.log.info("accounts", patch.enabled ? "enabled" : "disabled", { account: account.id });
      if (patch.enabled) void this.refresh({ id: account.id });
    }
    this.changed();
  }

  private async replaceKey(account: AccountRow, key: string): Promise<void> {
    const print = fingerprint(key);
    if (print === account.fingerprint) return;
    await this.claim(print, () => this.swapKey(account, key, print));
  }

  private async swapKey(account: AccountRow, key: string, print: string): Promise<void> {
    const other = this.deps.store.accounts().find((a) => a.fingerprint === print && a.id !== account.id);
    if (other !== undefined) throw new DuplicateKey({ account: other.id as AccountId });
    const probe = await this.probe(key);
    await this.saveKey(account.id, key);
    this.deps.store.replaceKey(account.id, probe.keyHint, print);
    this.statuses.set(account.id, { kind: "ready", reading: probe.usage });
    this.deps.store.addReading(account.id, probe.usage);
    this.deps.store.markSuccess(account.id, probe.usage.at);
    this.deps.log.info("accounts", "key replaced", { account: account.id, keyHint: probe.keyHint });
    void this.read([account.id], false);
  }

  focus(id: string): void {
    this.require(id);
    this.deps.store.setSetting("focused", id);
    this.changed();
  }

  reorder(ids: ReadonlyArray<string>): void {
    const known = new Set(this.deps.store.accounts().map((a) => a.id));
    this.deps.store.reorder(ids.filter((id) => known.has(id)));
    this.changed();
  }

  async remove(id: string): Promise<void> {
    const account = this.require(id);
    this.deps.store.removeAccount(id);
    this.statuses.delete(id);
    if (this.deps.store.setting("focused") === id) this.deps.store.setSetting("focused", "");
    try {
      await this.deps.secrets.delete(id);
    } catch (error) {
      this.deps.log.warn("accounts", "key delete failed", { account: id, error: String(error) });
    }
    this.deps.log.info("accounts", "account removed", { account: id, keyHint: account.keyHint });
    this.changed();
  }

  /** "Copy key for cmd". The only way a key leaves the engine; logged without the key. */
  async revealKey(id: string): Promise<string> {
    const account = this.require(id);
    let key: string | null;
    try {
      key = await this.deps.secrets.get(id);
    } catch (error) {
      throw new SecretStoreError({ message: String(error) });
    }
    if (key === null) throw new SecretStoreError({ message: "no key saved for this account" });
    this.deps.log.info("accounts", "key revealed", { account: id, keyHint: account.keyHint });
    return key;
  }

  /** One-time import of v0.5's accounts, keys and history, handed over by the Mac app. */
  async importLegacy(input: {
    readonly accounts: ReadonlyArray<{ readonly id: string; readonly label: string; readonly enabled: boolean; readonly key: string }>;
    readonly focused: string | null;
    readonly refreshMinutes: number | null;
    readonly history: Readonly<Record<string, ReadonlyArray<{ at: number; used: number; cap: number; resetsAt: number | null }>>>;
  }): Promise<{ imported: number; skipped: number }> {
    let imported = 0;
    let skipped = 0;
    for (const legacy of input.accounts) {
      const key = legacy.key.trim();
      const print = fingerprint(key);
      if (this.deps.store.account(legacy.id) !== null || this.deps.store.accounts().some((a) => a.fingerprint === print)) {
        skipped++;
        continue;
      }
      await this.saveKey(legacy.id, key);
      this.deps.store.insertAccount({ id: legacy.id, label: legacy.label, keyHint: keyHint(key), fingerprint: print, enabled: legacy.enabled }, this.now());
      for (const sample of input.history[legacy.id] ?? []) this.deps.store.addSample(legacy.id, sample);
      imported++;
    }
    if (input.focused !== null && this.deps.store.account(input.focused) !== null) this.deps.store.setSetting("focused", input.focused);
    if (input.refreshMinutes === 2 || input.refreshMinutes === 5 || input.refreshMinutes === 15) {
      this.updateSettings({ refreshMinutes: input.refreshMinutes });
    }
    this.deps.log.info("accounts", "v0.5 import", { imported, skipped });
    this.changed();
    if (imported > 0) void this.refreshAll();
    return { imported, skipped };
  }

  private require(id: string): AccountRow {
    const account = this.deps.store.account(id);
    if (account === null) throw new NotFound({ account: id as AccountId });
    return account;
  }

  private async saveKey(id: string, key: string): Promise<void> {
    try {
      await this.deps.secrets.set(id, key);
    } catch (error) {
      this.deps.log.error("secrets", "key save failed", { account: id, error: String(error) });
      throw new SecretStoreError({ message: String(error) });
    }
  }

  // MARK: Snapshot

  private viewOf(id: string): AccountView {
    const view = this.snapshot().accounts.find((a) => a.id === id);
    if (view === undefined) throw new NotFound({ account: id as AccountId });
    return view;
  }

  private planOf(account: AccountRow): PlanView | null {
    if (account.planId === null) return null;
    if (account.planId === FREE_PLAN_ID) return FREE_PLAN;
    return planView(account.planId, account.planRenewsAt);
  }

  private stateOf(account: AccountRow, status: Status | undefined): AccountState {
    if (!account.enabled) return { _tag: "Disabled" };
    switch (status?.kind) {
      case undefined:
        return { _tag: "Unread" };
      case "ready":
        return { _tag: "Ready" };
      case "stale":
        return { _tag: "Stale", problem: status.problem };
      case "failed":
        return { _tag: "Failed", problem: status.problem };
    }
  }

  snapshot(): Snapshot {
    const now = this.now();
    const todayStart = spanStart(now, 1);
    const rows = this.deps.store.accounts();
    const views = rows.map((account): AccountView => {
      const status = this.statuses.get(account.id);
      const reading = status !== undefined && status.kind !== "failed" ? status.reading : null;
      const plan = this.planOf(account);
      const samples = this.deps.store.samples(account.id, now - SPARK_SPAN);
      const days = this.deps.store.days(localDay(spanStart(now, 30)), account.id);
      return {
        id: account.id as AccountId,
        label: account.label,
        enabled: account.enabled,
        keyHint: account.keyHint,
        state: this.stateOf(account, status),
        fiveHour: reading?.fiveHour ? windowView(reading.fiveHour.used, reading.fiveHour.cap, reading.fiveHour.resetsAt) : null,
        weekly: reading?.weekly ? windowView(reading.weekly.used, reading.weekly.cap, reading.weekly.resetsAt) : null,
        monthly: reading === null ? null : monthlyWindow(reading.monthlyRemaining, reading.monthlyGranted, plan),
        monthlyRemaining: reading?.monthlyRemaining ?? null,
        fetchedAt: reading?.at ?? null,
        plan,
        spend: { period: this.deps.store.spend(account.id, "period", 0), today: this.deps.store.spend(account.id, "today", todayStart) },
        spark: spark(samples),
        pace: estimatePace(samples, now),
        fiveHourTrend: trend(samples, now),
        weeklyPace: estimatePace(this.deps.store.weeklySamples(account.id, now - SPARK_SPAN), now, SPARK_SPAN),
        monthlyRunsOutAt: monthlyRunsOutAt(reading?.monthlyRemaining ?? null, days, now),
        planFit: planFit(days, plan),
        studioUrl: account.handle === null ? null : `https://commandcode.ai/${account.handle}/settings/usage`,
        checking: this.inFlight.has(account.id),
      };
    });

    const enabled = views.filter((v) => v.enabled);
    const chosen = this.deps.store.setting("focused");
    const focused = enabled.find((v) => v.id === chosen) ?? enabled[0] ?? null;
    const rooms: Array<Room> = enabled
      .filter((v) => v.state._tag === "Ready" && v.fiveHour !== null)
      .map((v) => ({ id: v.id, fiveHour: v.fiveHour!.fraction, weekly: v.weekly?.fraction ?? null }));
    const todayCosts = enabled.map((v) => v.spend.today?.cost).filter((c): c is number => c !== undefined);

    const monthStart = spanStart(now, 30);
    const turns = this.deps.store.turnsSince(monthStart).map((t): Turn => ({ ...t, project: projectName(t.project) }));
    const weekStart = spanStart(now, 7);
    const spans = { today: turns.filter((t) => t.at >= todayStart), week: turns.filter((t) => t.at >= weekStart), month: turns };
    const loginKey = this.deps.cmd.loginKey();

    const problemOfFocused = focused?.state._tag === "Failed" || focused?.state._tag === "Stale" ? focused.state.problem : null;
    const labelAccounts = enabled.map((v) => ({ ...v, revoked: v.state._tag === "Failed" && v.state.problem.kind === "revoked", freshness: freshnessOf(v.state) }));
    return {
      protocol: PROTOCOL_VERSION,
      version: this.deps.version,
      takenAt: now,
      lastRefresh: this.lastRefresh,
      refreshing: this.inFlight.size > 0,
      accounts: views,
      focused: focused?.id ?? null,
      roomiest: roomiest(rooms),
      nextCap: nextCapAccount(labelAccounts)?.id ?? null,
      menuBar: menuBar(
        this.currentSettings.labelStyle,
        focused === null ? null : { ...focused, revoked: problemOfFocused?.kind === "revoked", freshness: freshnessOf(focused.state) },
        labelAccounts,
      ),
      today: todayCosts.length === 0 ? null : { cost: todayCosts.reduce((a, b) => a + b, 0), counted: todayCosts.length, of: enabled.length },
      models: { today: summarize(spans.today, "model"), week: summarize(spans.week, "model"), month: summarize(spans.month, "model") },
      projects: { today: summarize(spans.today, "project"), week: summarize(spans.week, "project"), month: summarize(spans.month, "project") },
      lastTurn: this.deps.store.lastTurnAt(),
      cmdLogs: { state: this.deps.cmd.logsState(), path: this.deps.cmd.projects },
      defaultModel: this.deps.cmd.defaultModel(),
      settings: this.currentSettings,
      cmdLogin: { available: loginKey !== null, keyHint: loginKey === null ? null : keyHint(loginKey) },
    };
  }

  // MARK: History and export

  /** Daily rollups for the last `days` days (1 to 90), oldest first; one account or all. */
  history(id: string | null, days: number): Array<DailyRollup> {
    const span = Math.min(Math.max(Math.round(days), 1), 90);
    return this.deps.store.days(localDay(spanStart(this.now(), span)), id);
  }

  /** Usage as text: daily CSV, cmd turns CSV, or a plain summary. */
  export(format: "daily" | "turns" | "summary", days: number | null): string {
    const span = Math.min(Math.max(Math.round(days ?? 30), 1), 90);
    this.deps.log.info("export", "export", { format, days: span });
    if (format === "summary") return summaryText(this.snapshot(), this.now());
    if (format === "turns") {
      return turnsCsv(this.deps.store.turnsSince(spanStart(this.now(), span)).map((t) => ({ ...t, project: projectName(t.project) })));
    }
    const labels = new Map(this.deps.store.accounts().map((a) => [a.id, a.label]));
    return dailyCsv(this.history(null, span), labels);
  }

  // MARK: Diagnostics

  /** "Install" in Settings: links the `tally` command into `dir` (default `/usr/local/bin`). */
  installCli(dir: string | null): { path: string } {
    try {
      const path = installCli(cliBinary(), dir ?? SYSTEM_BIN);
      this.deps.log.info("cli", "command installed", { path });
      return { path };
    } catch (error) {
      this.deps.log.warn("cli", "command install failed", { dir: dir ?? SYSTEM_BIN, error: error instanceof Error ? error.message : String(error) });
      throw error;
    }
  }

  async doctor(info: EngineInfo, paths: DoctorReport["paths"]): Promise<DoctorReport> {
    const rows = this.deps.store.accounts();
    let secretStore: DoctorReport["secretStore"] = { ok: true, message: null };
    const accounts = await Promise.all(
      rows.map(async (a) => {
        let readable = false;
        try {
          readable = (await this.deps.secrets.get(a.id)) !== null;
        } catch (error) {
          secretStore = { ok: false, message: String(error) };
        }
        return {
          id: a.id,
          label: a.label,
          keyHint: a.keyHint,
          enabled: a.enabled,
          state: this.stateOf(a, this.statuses.get(a.id))._tag,
          lastSuccessAt: a.lastSuccessAt,
          lastError: a.lastError === null ? null : { at: a.lastError.at, kind: a.lastError.problem.kind, status: a.lastError.problem.status },
          secretReadable: readable,
        };
      }),
    );
    let bytes = 0;
    try {
      bytes = statSync(paths.database).size;
    } catch {
      // Missing database file: reported as 0 bytes.
    }
    return {
      info,
      uptimeMs: this.now() - this.startedAt,
      logs: logsSize(dirname(paths.logs)),
      cli: { installedAt: findInstalled(), binary: cliBinary() },
      awake: this.awake,
      paths,
      database: { bytes, accounts: rows.length, readings: this.deps.store.countReadings(), turns: this.deps.store.countTurns() },
      secretStore,
      commandCode: { home: this.deps.cmd.root, logFiles: this.deps.cmd.logFiles().length, cmdLogin: this.deps.cmd.loginKey() !== null },
      accounts,
      recentErrors: this.deps.log.recentProblems.slice(-20).map((l) => ({ t: l.t, src: l.src, msg: l.msg })),
    };
  }
}
