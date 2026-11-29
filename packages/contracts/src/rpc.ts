import * as Rpc from "effect/rpc/Rpc";
import * as RpcGroup from "effect/rpc/RpcGroup";
import * as Schema from "effect/Schema";

import { AccountId, AccountView, DailyRollup, EngineEvent, PlanView, Problem, Settings, SettingsPatch, Snapshot } from "./domain.ts";
import { DoctorReport, EngineInfo } from "./engine.ts";

/** The key was refused by Command Code, or couldn't be checked. */
export class KeyRejected extends Schema.TaggedError<KeyRejected>()("KeyRejected", { problem: Problem }) {}
export class DuplicateKey extends Schema.TaggedError<DuplicateKey>()("DuplicateKey", { account: AccountId }) {}
export class NotFound extends Schema.TaggedError<NotFound>()("NotFound", { account: AccountId }) {}
/** The OS secret store (Keychain, Credential Manager, Secret Service) refused a read or write. */
export class SecretStoreError extends Schema.TaggedError<SecretStoreError>()("SecretStoreError", { message: Schema.String }) {}
/**
 * Linking `tally` into `dir` failed. `command` is the shell line that does it by hand (with sudo
 * for a system folder), or null when there is nothing to link.
 */
export class CliInstallFailed extends Schema.TaggedError<CliInstallFailed>()("CliInstallFailed", {
  message: Schema.String,
  dir: Schema.String,
  command: Schema.NullOr(Schema.String),
}) {}
/** `~/.commandcode/auth.json` has no key. */
export class NoCmdLogin extends Schema.TaggedError<NoCmdLogin>()("NoCmdLogin", {}) {}

const Key = Schema.Redacted(Schema.String);
/** Every method takes an object, so the wire payload is always `{}` or more, never null. */
const Empty = Schema.Struct({});
const AccountRef = Schema.Struct({ id: AccountId });

/** What a key would add, before saving it. */
export const Probe = Schema.Struct({
  keyHint: Schema.String,
  plan: Schema.NullOr(PlanView),
  /** "GOAT", or "GOAT 2" when that name is taken. */
  suggestedLabel: Schema.String,
  duplicateOf: Schema.NullOr(AccountId),
});
export type Probe = typeof Probe.Type;

/** One v0.5 account handed over by the Mac app on first launch. */
export const LegacyAccount = Schema.Struct({
  id: AccountId,
  label: Schema.String,
  enabled: Schema.Boolean,
  key: Key,
});

// Client → engine payloads accept a missing key where they accept null: Swift's encoder leaves
// nil optionals out.
export const LegacySample = Schema.Struct({
  at: Schema.Number,
  used: Schema.Number,
  cap: Schema.Number,
  resetsAt: Schema.optionalKey(Schema.NullOr(Schema.Number)),
});

export const TallyRpc = RpcGroup.make(
  Rpc.make("engine.info", { payload: Empty, success: EngineInfo }),
  Rpc.make("engine.doctor", { payload: Empty, success: DoctorReport }),
  Rpc.make("engine.shutdown", { payload: Empty }),

  /** The full snapshot first, then one per change. */
  Rpc.make("snapshot.watch", { payload: Empty, success: Snapshot, stream: true }),
  Rpc.make("events.watch", { payload: Empty, success: EngineEvent, stream: true }),

  Rpc.make("accounts.probe", {
    payload: { key: Key },
    success: Probe,
    error: KeyRejected,
  }),
  /** Validates the key, saves it and reads the account. No label means the suggested one. */
  Rpc.make("accounts.add", {
    payload: { key: Key, label: Schema.optionalKey(Schema.String) },
    success: AccountView,
    error: Schema.Union([KeyRejected, DuplicateKey, SecretStoreError]),
  }),
  Rpc.make("accounts.addCmdLogin", {
    payload: { label: Schema.optionalKey(Schema.String) },
    success: AccountView,
    error: Schema.Union([NoCmdLogin, KeyRejected, DuplicateKey, SecretStoreError]),
  }),
  Rpc.make("accounts.update", {
    payload: {
      id: AccountId,
      label: Schema.optionalKey(Schema.String),
      enabled: Schema.optionalKey(Schema.Boolean),
      key: Schema.optionalKey(Key),
    },
    error: Schema.Union([NotFound, KeyRejected, DuplicateKey, SecretStoreError]),
  }),
  Rpc.make("accounts.focus", { payload: AccountRef, error: NotFound }),
  Rpc.make("accounts.reorder", { payload: { ids: Schema.Array(AccountId) } }),
  Rpc.make("accounts.remove", { payload: AccountRef, error: NotFound }),
  /** The only way a key leaves the engine ("Copy key for cmd"). Logged without the key. */
  Rpc.make("accounts.revealKey", { payload: AccountRef, success: Key, error: Schema.Union([NotFound, SecretStoreError]) }),
  /** One-time import of v0.5 accounts, keys and 5 hour history from the Mac app. */
  Rpc.make("accounts.importLegacy", {
    payload: {
      accounts: Schema.Array(LegacyAccount),
      focused: Schema.optionalKey(Schema.NullOr(AccountId)),
      refreshMinutes: Schema.optionalKey(Schema.NullOr(Schema.Number)),
      history: Schema.Record(Schema.String, Schema.Array(LegacySample)),
    },
    success: Schema.Struct({ imported: Schema.Number, skipped: Schema.Number }),
    error: SecretStoreError,
  }),

  /**
   * Reads now. With `id`, reads that one account even if its key is marked revoked (Re-check).
   * With `ifOlderThanMs`, skips when the last full refresh is newer (panel open).
   */
  Rpc.make("refresh", {
    payload: { id: Schema.optionalKey(AccountId), ifOlderThanMs: Schema.optionalKey(Schema.Number) },
  }),
  Rpc.make("settings.update", { payload: SettingsPatch, success: Settings }),
  /** Daily rollups, oldest first, for up to 90 days; one account or all. */
  Rpc.make("history.days", {
    payload: { id: Schema.optionalKey(Schema.NullOr(AccountId)), days: Schema.Number },
    success: Schema.Array(DailyRollup),
  }),
  /**
   * Usage as text: `daily` CSV of rollups, `turns` CSV of cmd log turns (machine-wide), or a
   * plain-text `summary` of every account for pasting into notes or an expense report.
   */
  Rpc.make("export", {
    payload: { format: Schema.Literals(["daily", "turns", "summary"]), days: Schema.optionalKey(Schema.NullOr(Schema.Number)) },
    success: Schema.String,
  }),
  /**
   * Links the `tally` command into `dir` (default `/usr/local/bin`; `~` expands). Returns the link's
   * path. Not on Windows yet.
   */
  Rpc.make("cli.install", {
    /** Only the two folders the shells offer: the default and the one that needs no admin rights. */
    payload: { dir: Schema.optionalKey(Schema.NullOr(Schema.Literals(["/usr/local/bin", "~/.local/bin"]))) },
    success: Schema.Struct({ path: Schema.String }),
    error: CliInstallFailed,
  }),
  /** Sleep and wake come from the shell, so the engine needs no OS power APIs. */
  Rpc.make("power.set", { payload: { awake: Schema.Boolean } }),
);

export type TallyRpc = typeof TallyRpc;
