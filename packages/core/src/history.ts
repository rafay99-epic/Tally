import type { AccountView, DailyRollup, PlanFit, PlanView, Snapshot, WindowView } from "@tally/contracts";

import { PLAN_CATALOG, type Turn } from "./index.ts";

/** One reading, as the daily rollup needs it. Fractions are 0...1. */
export interface DayReading {
  readonly day: string;
  readonly fiveHour: number | null;
  readonly weekly: number | null;
  readonly todayCost: number | null;
  readonly todayRequests: number | null;
}

export type DayTotals = Omit<DailyRollup, "account">;

/** `YYYY-MM-DD` in local time. */
export const localDay = (ms: number): string => {
  const d = new Date(ms);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

/**
 * Folds one reading into its day. Spend is the latest "today" total (it only grows within a day),
 * peaks are maxima, and a cap hit counts when the 5 hour window reaches its cap after being below it.
 */
export const rollUp = (day: DayTotals | null, reading: DayReading, previousFive: number | null): DayTotals => {
  const base = day ?? { day: reading.day, cost: 0, requests: 0, peakFive: 0, peakWeek: 0, capHits: 0 };
  const hit = reading.fiveHour !== null && reading.fiveHour >= 1 && (previousFive === null || previousFive < 1);
  return {
    day: base.day,
    cost: reading.todayCost ?? base.cost,
    requests: reading.todayRequests ?? base.requests,
    peakFive: Math.max(base.peakFive, reading.fiveHour ?? 0),
    peakWeek: Math.max(base.peakWeek, reading.weekly ?? 0),
    capHits: base.capHits + (hit ? 1 : 0),
  };
};

const lastDays = <T extends { readonly day: string }>(days: ReadonlyArray<T>, n: number): Array<T> =>
  [...days].sort((a, b) => a.day.localeCompare(b.day)).slice(-n);

/**
 * Whether the plan suits the account, from up to 30 days of rollups. Null with under 7 days of
 * history. Tight: 3 or more cap hits in the last 7 days. Roomy: weekly use never above 40%, with
 * the next cheaper plan when there is one.
 */
export const planFit = (days: ReadonlyArray<Pick<DailyRollup, "day" | "peakWeek" | "capHits">>, plan: PlanView | null): PlanFit | null => {
  if (days.length < 7) return null;
  const capHits = lastDays(days, 7).reduce((n, d) => n + d.capHits, 0);
  const peakWeekly = Math.max(...days.map((d) => d.peakWeek));
  if (capHits >= 3) return { _tag: "Tight", capHits };
  if (peakWeekly >= 0.4) return { _tag: "Fits", peakWeekly };
  const credits = plan?.monthlyCredits ?? null;
  const cheaper =
    credits === null
      ? null
      : (Object.values(PLAN_CATALOG)
          .filter((p) => p.monthlyCredits !== null && p.monthlyCredits < credits)
          .sort((a, b) => (b.monthlyCredits ?? 0) - (a.monthlyCredits ?? 0))[0]?.name ?? null);
  return { _tag: "Roomy", peakWeekly, cheaper };
};

/** When monthly credits run out at the average spend of the last 7 days that had any. */
export const monthlyRunsOutAt = (remaining: number | null, days: ReadonlyArray<Pick<DailyRollup, "day" | "cost">>, now: number): number | null => {
  if (remaining === null || remaining <= 0) return null;
  const spent = lastDays(days, 7).filter((d) => d.cost > 0);
  if (spent.length < 3) return null;
  const perDay = spent.reduce((n, d) => n + d.cost, 0) / spent.length;
  return now + (remaining / perDay) * 86_400_000;
};

// MARK: Export

const FORMULA = /^[=+\-@\t\r]/;
const NEEDS_QUOTES = /[",\n\r]/;

/** One CSV cell. A leading `=`, `+`, `-` or `@` is defused so a spreadsheet won't run it. */
const cell = (value: string | number | null): string => {
  const text = value === null ? "" : String(value);
  const safe = typeof value === "string" && FORMULA.test(text) ? `'${text}` : text;
  return NEEDS_QUOTES.test(safe) ? `"${safe.replaceAll('"', '""')}"` : safe;
};

export const toCsv = (header: ReadonlyArray<string>, rows: ReadonlyArray<ReadonlyArray<string | number | null>>): string =>
  `${[header, ...rows].map((row) => row.map(cell).join(",")).join("\n")}\n`;

export const dailyCsv = (rollups: ReadonlyArray<DailyRollup>, labels: ReadonlyMap<string, string>): string =>
  toCsv(
    ["day", "account", "cost_usd", "requests", "peak_5h_pct", "peak_weekly_pct", "cap_hits"],
    rollups.map((r) => [r.day, labels.get(r.account) ?? r.account, r.cost.toFixed(4), r.requests, Math.round(r.peakFive * 100), Math.round(r.peakWeek * 100), r.capHits]),
  );

export const turnsCsv = (turns: ReadonlyArray<Turn>): string =>
  toCsv(
    ["time", "project", "model", "cost_usd", "tokens_in", "tokens_out", "cache_read"],
    turns.map((t) => [new Date(t.at).toISOString(), t.project, t.model, t.cost.toFixed(6), t.tokensIn, t.tokensOut, t.cacheRead]),
  );

const pct = (w: WindowView | null): string => (w === null ? "-" : `${w.percent}%`);
const usd = (n: number): string => `$${n.toFixed(2)}`;

/** Every enabled account in plain text, for notes or an expense report. */
export const summaryText = (s: Snapshot, now: number): string => {
  const lines = [`Command Code usage, ${new Date(now).toLocaleString()}`];
  for (const a of s.accounts.filter((x: AccountView) => x.enabled)) {
    const plan = a.plan === null ? "" : ` (${a.plan.name})`;
    const period = a.spend.period === null ? "" : `, ${usd(a.spend.period.cost)} this period`;
    const today = a.spend.today === null ? "" : `, ${usd(a.spend.today.cost)} today`;
    lines.push(`${a.label}${plan}: 5h ${pct(a.fiveHour)}, weekly ${pct(a.weekly)}, month ${pct(a.monthly)}${period}${today}`);
  }
  if (s.today !== null) {
    const partial = s.today.counted < s.today.of ? ` (${s.today.counted} of ${s.today.of} accounts)` : "";
    lines.push(`Total today: ${usd(s.today.cost)}${partial}`);
  }
  return `${lines.join("\n")}\n`;
};
