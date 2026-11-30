import type { AccountId, LabelStyle, MenuBar, Pace, PlanView, UsageRow, WindowView } from "@tally/contracts";

/**
 * Pure domain math, shared by the engine and any client that needs it. No IO and no clocks:
 * time is always a parameter, so every function here is table-testable.
 */

// MARK: Plans

interface PlanInfo {
  readonly name: string;
  readonly monthlyCredits: number | null;
}

/** Known plans by id, from commandcode.ai/pricing (the table CodexBar keeps). */
export const PLAN_CATALOG: Readonly<Record<string, PlanInfo>> = {
  "individual-go": { name: "Go", monthlyCredits: 10 },
  "individual-go-v1": { name: "Go", monthlyCredits: 10 },
  "individual-pro": { name: "Pro", monthlyCredits: 30 },
  "individual-pro-v1": { name: "Pro", monthlyCredits: 80 },
  "individual-goat": { name: "GOAT", monthlyCredits: 70 },
  "individual-max": { name: "Max", monthlyCredits: 150 },
  "individual-ultra": { name: "Ultra", monthlyCredits: 300 },
};

export const FREE_PLAN: PlanView = { id: "free", name: "Free", monthlyCredits: null, renewsAt: null, free: true };

/** A subscription as shown: catalog name and credits when known, else the raw id. */
export const planView = (planId: string, renewsAt: number | null): PlanView => {
  const known = PLAN_CATALOG[planId.toLowerCase()];
  return { id: planId, name: known?.name ?? planId, monthlyCredits: known?.monthlyCredits ?? null, renewsAt, free: false };
};

/** "GOAT", or "GOAT 2" when that name is taken. */
export const defaultLabel = (planName: string, taken: ReadonlySet<string>): string => {
  if (!taken.has(planName)) return planName;
  for (let n = 2; ; n++) if (!taken.has(`${planName} ${n}`)) return `${planName} ${n}`;
};

// MARK: Windows

export const windowView = (used: number, cap: number, resetsAt: number | null): WindowView => {
  const fraction = cap > 0 ? Math.min(Math.max(used / cap, 0), 1) : 0;
  return { used, cap, fraction, percent: Math.round(fraction * 100), resetsAt };
};

/** Monthly credits as a window, sized from the API's grant or else the plan. Null when neither is known. */
export const monthlyWindow = (remaining: number, granted: number | null, plan: PlanView | null): WindowView | null => {
  const grant = granted ?? plan?.monthlyCredits ?? null;
  if (grant === null || grant <= 0) return null;
  return windowView(Math.max(grant - remaining, 0), grant, plan?.renewsAt ?? null);
};

// MARK: Pace

export interface Sample {
  readonly at: number;
  readonly used: number;
  readonly cap: number;
  readonly resetsAt: number | null;
}

const LOOKBACK = 60 * 60_000;
const MINIMUM_SPAN = 4 * 60_000;
/** Reset times this close are the same window; the API's value drifts a little per call. */
const RESET_TOLERANCE = 2 * 60_000;

/** Whether two reset times name the same window, allowing for the API's drift. */
export const sameWindow = (a: number | null, b: number | null): boolean =>
  a === null || b === null ? a === b : Math.abs(a - b) <= RESET_TOLERANCE;

/**
 * Where the 5 hour window is heading, from the last hour of readings in the current window.
 * Null until two readings at least four minutes apart, or when the window is already full.
 */
export const estimatePace = (samples: ReadonlyArray<Sample>, now: number, lookback = LOOKBACK): Pace | null => {
  const last = samples.at(-1);
  if (last === undefined || last.used >= last.cap) return null;
  // Readings before the last reset belong to another window. A reset shows as a new resetsAt or,
  // when the API leaves resetsAt out, as use dropping, so the window starts after the last drop.
  const recent = samples.filter((s) => now - s.at <= lookback && sameWindow(s.resetsAt, last.resetsAt));
  let start = 0;
  for (let i = 1; i < recent.length; i++) if (recent[i]!.used < recent[i - 1]!.used) start = i;
  const first = recent[start];
  if (first === undefined || last.at - first.at < MINIMUM_SPAN) return null;
  const rate = (last.used - first.used) / (last.at - first.at);
  if (rate <= 0) return { _tag: "Idle" };
  const capAt = last.at + (last.cap - last.used) / rate;
  if (last.resetsAt !== null && capAt >= last.resetsAt) return { _tag: "ResetsFirst" };
  return { _tag: "CapAt", at: Math.max(capAt, now) };
};

/**
 * How much 5 hour use moved over the last hour of readings in the current window, in whole
 * percentage points ("up 15% in the last hour"). Null until two readings at least four minutes apart.
 */
export const trend = (samples: ReadonlyArray<Sample>, now: number, lookback = LOOKBACK): number | null => {
  const last = samples.at(-1);
  if (last === undefined || last.cap <= 0) return null;
  const recent = samples.filter((s) => now - s.at <= lookback && s.cap > 0 && sameWindow(s.resetsAt, last.resetsAt));
  let start = 0;
  for (let i = 1; i < recent.length; i++) if (recent[i]!.used < recent[i - 1]!.used) start = i;
  const first = recent[start];
  if (first === undefined || last.at - first.at < MINIMUM_SPAN) return null;
  return Math.round((Math.min(last.used / last.cap, 1) - Math.min(first.used / first.cap, 1)) * 100);
};

/** Fractions for a sparkline, thinned to at most `points` by taking the max of each bucket. */
export const spark = (samples: ReadonlyArray<Sample>, points = 96): Array<number> => {
  const fractions = samples.map((s) => (s.cap > 0 ? Math.min(Math.max(s.used / s.cap, 0), 1) : 0));
  if (fractions.length <= points) return fractions;
  const size = fractions.length / points;
  return Array.from({ length: points }, (_, i) => Math.max(...fractions.slice(Math.floor(i * size), Math.floor((i + 1) * size))));
};

// MARK: Accounts

export interface Room {
  readonly id: AccountId;
  readonly fiveHour: number;
  readonly weekly: number | null;
}

/**
 * With two or more readable accounts, the one with the most 5 hour room left (ties go to more
 * weekly room). The account to switch to next.
 */
export const roomiest = (rooms: ReadonlyArray<Room>): AccountId | null => {
  if (rooms.length < 2) return null;
  const score = (r: Room) => [1 - r.fiveHour, 1 - (r.weekly ?? 0)] as const;
  return rooms.reduce((best, r) => {
    const [a1, a2] = score(r);
    const [b1, b2] = score(best);
    return a1 > b1 || (a1 === b1 && a2 > b2) ? r : best;
  }).id;
};

export interface LabelAccount {
  readonly id: AccountId;
  readonly revoked: boolean;
  readonly fiveHour: WindowView | null;
  readonly weekly: WindowView | null;
  readonly pace: Pace | null;
  readonly weeklyPace: Pace | null;
  /** Whether the numbers are the latest read (`live`) or kept from before a failed one. */
  readonly freshness: "live" | "stale" | "offline";
}

const forecastOf = (window: WindowView, pace: Pace | null): "calm" | "willCap" | "atCap" =>
  window.fraction >= 1 ? "atCap" : pace?._tag === "CapAt" ? "willCap" : "calm";

/**
 * The account "Next cap" follows: the one at its 5 hour cap or capping soonest; when none will
 * cap, the highest 5 hour use. Revoked accounts and accounts without a reading never win.
 */
export const nextCapAccount = <A extends LabelAccount>(enabled: ReadonlyArray<A>): A | null => {
  type Live = A & { readonly fiveHour: WindowView };
  const live = enabled.filter((a): a is Live => !a.revoked && a.fiveHour !== null);
  const capAt = (a: Live) => (a.fiveHour.fraction >= 1 ? -1 : a.pace?._tag === "CapAt" ? a.pace.at : Infinity);
  const soonest = live.reduce<Live | null>((best, a) => (best === null || capAt(a) < capAt(best) ? a : best), null);
  if (soonest !== null && capAt(soonest) !== Infinity) return soonest;
  return live.reduce<Live | null>((best, a) => (best === null || a.fiveHour.fraction > best.fiveHour.fraction ? a : best), null);
};

/**
 * The menu bar label for a style. `nextCap` picks across `enabled` (revoked accounts never win);
 * the others use `focused`.
 */
export const menuBar = (style: LabelStyle, focused: LabelAccount | null, enabled: ReadonlyArray<LabelAccount> = []): MenuBar => {
  let subject = focused;
  if (style === "nextCap") subject = nextCapAccount(enabled) ?? focused;
  if (subject === null) return { _tag: "Idle" };
  if (subject.revoked) return { _tag: "Revoked", account: subject.id };
  const weekly = style === "weekly";
  const window = weekly ? subject.weekly : subject.fiveHour;
  if (window === null) return { _tag: "Idle" };
  return {
    _tag: "Window",
    account: subject.id,
    window,
    metric: weekly ? "weekly" : "fiveHour",
    showText: style !== "ring",
    forecast: forecastOf(window, weekly ? subject.weeklyPace : subject.pace),
    freshness: subject.freshness,
  };
};

/** `user_…1234`. Keys too short to hide anything show only the ellipsis. */
export const keyHint = (raw: string): string => {
  const key = raw.trim();
  if (key.length <= 12) return "…";
  const underscore = key.indexOf("_");
  const head = underscore > 0 && underscore <= 8 ? key.slice(0, underscore + 1) : "";
  return `${head}…${key.slice(-4)}`;
};

// MARK: Models and projects

export interface Turn {
  readonly at: number;
  readonly model: string;
  readonly project: string;
  readonly cost: number;
  readonly tokensIn: number;
  readonly tokensOut: number;
  readonly cacheRead: number;
}

/** `glm-5.3-flash` and `z-ai` from `z-ai/glm-5.3-flash`. */
export const splitModel = (model: string): { name: string; provider: string | null } => {
  const slash = model.indexOf("/");
  return slash < 0 ? { name: model, provider: null } : { name: model.slice(slash + 1), provider: model.slice(0, slash) };
};

/** Groups turns by model or project, most expensive first (then most tokens, for free models). */
export const summarize = (turns: Iterable<Turn>, by: "model" | "project"): Array<UsageRow> => {
  const groups = new Map<string, { cost: number; tokensIn: number; tokensOut: number; cached: number; turns: number }>();
  for (const t of turns) {
    const key = by === "model" ? t.model : t.project;
    const g = groups.get(key) ?? { cost: 0, tokensIn: 0, tokensOut: 0, cached: 0, turns: 0 };
    g.cost += t.cost;
    g.tokensIn += t.tokensIn;
    g.tokensOut += t.tokensOut;
    g.cached += t.cacheRead;
    g.turns += 1;
    groups.set(key, g);
  }
  return [...groups]
    .map(([id, g]): UsageRow => {
      const names = by === "model" ? splitModel(id) : { name: id, provider: null };
      return {
        id,
        ...names,
        cost: g.cost,
        tokens: g.tokensIn + g.tokensOut,
        turns: g.turns,
        cacheHitRate: g.tokensIn > 0 ? Math.min(g.cached / g.tokensIn, 1) : 0,
        costPerTurn: g.turns > 0 ? g.cost / g.turns : 0,
      };
    })
    .sort((a, b) => b.cost - a.cost || b.tokens - a.tokens);
};

/** Local midnight `days - 1` days before `now`'s day: 1 = today, 7 = the last 7 days. */
export const spanStart = (now: number, days: number): number => {
  const d = new Date(now);
  d.setHours(0, 0, 0, 0);
  d.setDate(d.getDate() - (days - 1));
  return d.getTime();
};

/**
 * A project folder in `~/.commandcode/projects` as shown. The CLI names folders after the
 * lowercased project path with `/` turned into `-` (`users-me-code-envpilot-action`), so the
 * original can't be recovered; dropping the home and a `code`-style parent is the best guess.
 */
export const projectName = (folder: string): string => {
  if (/^users-[^-]+$/.test(folder)) return "~";
  const match = /^users-[^-]+-(?:(?:code|projects|dev|src|repos|work)-)?(.+)$/.exec(folder);
  return match?.[1] ?? folder;
};

export * from "./history.ts";
