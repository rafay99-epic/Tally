import * as Schema from "effect/Schema";

/**
 * Everything a client may show, already computed by the engine. Shells format these values and
 * never redo the math, so the menu bar, the CLI and any future UI always agree.
 *
 * Times are epoch milliseconds so every client decodes them as plain numbers.
 */

/** Bumped on any breaking change to the wire contract. */
export const PROTOCOL_VERSION = 1;

export const Millis = Schema.Number;

/** A UUID string. v0.5 accounts keep their ids through the import. */
export const AccountId = Schema.String.pipe(Schema.brand("AccountId"));
export type AccountId = typeof AccountId.Type;

/** Why a read failed. Each kind maps to one thing the UI says. */
export const ProblemKind = Schema.Literals(["revoked", "secretStore", "offline", "server", "unreadable"]);
export type ProblemKind = typeof ProblemKind.Type;

export const Problem = Schema.Struct({
  kind: ProblemKind,
  /** HTTP status for `server`, otherwise null. */
  status: Schema.NullOr(Schema.Number),
});
export type Problem = typeof Problem.Type;

/** One rolling limit with its share used, ready to draw. */
export const WindowView = Schema.Struct({
  used: Schema.Number,
  cap: Schema.Number,
  /** 0...100, rounded. */
  percent: Schema.Number,
  /** 0...1, unrounded, for bars. */
  fraction: Schema.Number,
  resetsAt: Schema.NullOr(Millis),
});
export type WindowView = typeof WindowView.Type;

/** Where the 5 hour window is heading at the current rate. */
export const Pace = Schema.Union([
  Schema.TaggedStruct("CapAt", { at: Millis }),
  Schema.TaggedStruct("ResetsFirst", {}),
  Schema.TaggedStruct("Idle", {}),
]);
export type Pace = typeof Pace.Type;

export const AccountState = Schema.Union([
  /** Enabled, never read yet. */
  Schema.TaggedStruct("Unread", {}),
  Schema.TaggedStruct("Ready", {}),
  /** The last good numbers are still shown, with the error that followed them. */
  Schema.TaggedStruct("Stale", { problem: Problem }),
  Schema.TaggedStruct("Failed", { problem: Problem }),
  Schema.TaggedStruct("Disabled", {}),
]);
export type AccountState = typeof AccountState.Type;

export const PlanView = Schema.Struct({
  id: Schema.String,
  name: Schema.String,
  /** Monthly credits in USD, when known. */
  monthlyCredits: Schema.NullOr(Schema.Number),
  renewsAt: Schema.NullOr(Millis),
  free: Schema.Boolean,
});
export type PlanView = typeof PlanView.Type;

export const Spend = Schema.Struct({
  cost: Schema.Number,
  tokensIn: Schema.Number,
  tokensOut: Schema.Number,
  requests: Schema.Number,
});
export type Spend = typeof Spend.Type;

/**
 * Whether the plan suits how the account is used, from the last 30 days of daily rollups.
 * `Roomy` names a cheaper plan when one exists.
 */
export const PlanFit = Schema.Union([
  Schema.TaggedStruct("Tight", { capHits: Schema.Number }),
  Schema.TaggedStruct("Roomy", { peakWeekly: Schema.Number, cheaper: Schema.NullOr(Schema.String) }),
  Schema.TaggedStruct("Fits", { peakWeekly: Schema.Number }),
]);
export type PlanFit = typeof PlanFit.Type;

/** One account's day: spend and requests as of the last reading that day, and the peaks. */
export const DailyRollup = Schema.Struct({
  account: AccountId,
  /** Local calendar date, `YYYY-MM-DD`. */
  day: Schema.String,
  cost: Schema.Number,
  requests: Schema.Number,
  /** Highest 5 hour and weekly fractions seen that day, 0...1. */
  peakFive: Schema.Number,
  peakWeek: Schema.Number,
  /** Times the 5 hour window reached its cap that day. */
  capHits: Schema.Number,
});
export type DailyRollup = typeof DailyRollup.Type;

export const AccountView = Schema.Struct({
  id: AccountId,
  label: Schema.String,
  enabled: Schema.Boolean,
  keyHint: Schema.String,
  state: AccountState,
  fiveHour: Schema.NullOr(WindowView),
  weekly: Schema.NullOr(WindowView),
  monthly: Schema.NullOr(WindowView),
  /** Monthly credits left in USD, shown even when the grant is unknown. */
  monthlyRemaining: Schema.NullOr(Schema.Number),
  fetchedAt: Schema.NullOr(Millis),
  plan: Schema.NullOr(PlanView),
  spend: Schema.Struct({ period: Schema.NullOr(Spend), today: Schema.NullOr(Spend) }),
  /** Last 24 h of 5 hour fractions (0...1), oldest first, at most 96 points. */
  spark: Schema.Array(Schema.Number),
  pace: Schema.NullOr(Pace),
  /** Change in 5 hour use over the last hour, in percentage points; null without enough readings. */
  fiveHourTrend: Schema.NullOr(Schema.Number),
  /** Where the weekly window is heading, from the last day of readings. */
  weeklyPace: Schema.NullOr(Pace),
  /** When monthly credits run out at the last 7 days' average spend; null without enough history. */
  monthlyRunsOutAt: Schema.NullOr(Millis),
  planFit: Schema.NullOr(PlanFit),
  studioUrl: Schema.NullOr(Schema.String),
  /** A read for this account is in flight. */
  checking: Schema.Boolean,
});
export type AccountView = typeof AccountView.Type;

/** Spend, tokens and turns for one model or project, from the `cmd` logs on this machine. */
export const UsageRow = Schema.Struct({
  /** Model id (`z-ai/glm-5.3-flash`) or project folder name. */
  id: Schema.String,
  /** Display name: model without provider prefix, or the project name. */
  name: Schema.String,
  provider: Schema.NullOr(Schema.String),
  cost: Schema.Number,
  tokens: Schema.Number,
  turns: Schema.Number,
  /** Share of input tokens served from cache, 0...1. */
  cacheHitRate: Schema.Number,
  costPerTurn: Schema.Number,
});
export type UsageRow = typeof UsageRow.Type;

export const CmdLogsState = Schema.Literals(["ok", "missing", "denied", "blocked"]);
export type CmdLogsState = typeof CmdLogsState.Type;

export const Breakdown = Schema.Struct({
  today: Schema.Array(UsageRow),
  week: Schema.Array(UsageRow),
  month: Schema.Array(UsageRow),
});
export type Breakdown = typeof Breakdown.Type;

/**
 * What the menu bar label shows, already chosen per `settings.labelStyle`:
 * - `focused`: the menu bar account's 5 hour ring and %.
 * - `ring`: the same ring, no text.
 * - `nextCap`: the account whose 5 hour window caps soonest; if none will, the highest use.
 * - `weekly`: the menu bar account's weekly ring and %.
 */
export const LabelStyle = Schema.Literals(["focused", "ring", "nextCap", "weekly"]);
export type LabelStyle = typeof LabelStyle.Type;

export const MenuBar = Schema.Union([
  Schema.TaggedStruct("Idle", {}),
  Schema.TaggedStruct("Revoked", { account: AccountId }),
  Schema.TaggedStruct("Window", {
    account: AccountId,
    window: WindowView,
    metric: Schema.Literals(["fiveHour", "weekly"]),
    showText: Schema.Boolean,
    /** The template label adds an hourglass for `willCap` and a bolt for `atCap`. */
    forecast: Schema.Literals(["calm", "willCap", "atCap"]),
    /** `stale`: the last read failed and these are older numbers; `offline`: it failed for lack of a network. */
    freshness: Schema.Literals(["live", "stale", "offline"]),
  }),
]);
export type MenuBar = typeof MenuBar.Type;

export const RefreshMinutes = Schema.Literals([2, 5, 15]);
export const LogLevel = Schema.Literals(["info", "debug"]);
/**
 * When the 5 hour alert fires: `willCap` when the forecast says the window caps before it resets
 * (the default once alerts are on), `threshold` when use reaches `alertAt`.
 */
export const AlertMode = Schema.Literals(["off", "willCap", "threshold"]);
export const AlertAt = Schema.Literals([50, 75, 80, 90, 95]);

export const Settings = Schema.Struct({
  refreshMinutes: RefreshMinutes,
  logLevel: LogLevel,
  labelStyle: LabelStyle,
  alertMode: AlertMode,
  alertAt: AlertAt,
  alertRevoked: Schema.Boolean,
});
export type Settings = typeof Settings.Type;

export const SettingsPatch = Schema.Struct({
  refreshMinutes: Schema.optionalKey(RefreshMinutes),
  logLevel: Schema.optionalKey(LogLevel),
  labelStyle: Schema.optionalKey(LabelStyle),
  alertMode: Schema.optionalKey(AlertMode),
  alertAt: Schema.optionalKey(AlertAt),
  alertRevoked: Schema.optionalKey(Schema.Boolean),
});
export type SettingsPatch = typeof SettingsPatch.Type;

export const Snapshot = Schema.Struct({
  protocol: Schema.Number,
  version: Schema.String,
  takenAt: Millis,
  /** When the last full refresh started. */
  lastRefresh: Schema.NullOr(Millis),
  refreshing: Schema.Boolean,
  accounts: Schema.Array(AccountView),
  /** The account the menu bar shows: the chosen one if enabled, else the first enabled. */
  focused: Schema.NullOr(AccountId),
  /** With two or more readable accounts, the one with the most 5 hour room. */
  roomiest: Schema.NullOr(AccountId),
  /** The account "Next cap" follows, whatever the label style, so widgets and shells agree. */
  nextCap: Schema.NullOr(AccountId),
  menuBar: MenuBar,
  /** Spent today across enabled accounts, and how many of them reported it. */
  today: Schema.NullOr(Schema.Struct({ cost: Schema.Number, counted: Schema.Number, of: Schema.Number })),
  models: Breakdown,
  projects: Breakdown,
  lastTurn: Schema.NullOr(Millis),
  /**
   * Whether the `cmd` session logs (`path`) can be read: `missing` when the folder doesn't exist,
   * `denied` when its file permissions refuse Tally, `blocked` when the OS privacy settings do.
   */
  cmdLogs: Schema.Struct({ state: CmdLogsState, path: Schema.String }),
  defaultModel: Schema.NullOr(Schema.String),
  settings: Settings,
  cmdLogin: Schema.Struct({ available: Schema.Boolean, keyHint: Schema.NullOr(Schema.String) }),
});
export type Snapshot = typeof Snapshot.Type;

export const EngineEvent = Schema.Union([
  Schema.TaggedStruct("RefreshFailed", { account: AccountId, problem: Problem }),
  Schema.TaggedStruct("KeyRevoked", { account: AccountId }),
  /** Sent only for alerts the settings turn on, once per window. The shell shows a notification. */
  Schema.TaggedStruct("AlertFired", {
    account: AccountId,
    label: Schema.String,
    kind: Schema.Literals(["willCap", "threshold", "revoked"]),
    percent: Schema.NullOr(Schema.Number),
    resetsAt: Schema.NullOr(Millis),
  }),
]);
export type EngineEvent = typeof EngineEvent.Type;
