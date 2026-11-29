/**
 * Lenient decoders for Command Code's undocumented `/alpha` routes, the same ones the `cmd` CLI
 * calls. There is no public contract, so optional parts that drift are dropped and only a missing
 * core field fails the read (`Unreadable`). Ported from v0.5's `CommandCodeAPI.swift`.
 */

export class Unreadable extends Error {
  override readonly name = "Unreadable";
}

export interface Window {
  readonly used: number;
  readonly cap: number;
  readonly resetsAt: number | null;
}

export interface Usage {
  readonly fiveHour: Window | null;
  readonly weekly: Window | null;
  /** Monthly plan credits left, in USD. */
  readonly monthlyRemaining: number;
  readonly monthlyGranted: number | null;
}

export interface Subscription {
  readonly planId: string;
  readonly periodEnd: number | null;
}

export interface SpendTotals {
  readonly cost: number;
  readonly tokensIn: number;
  readonly tokensOut: number;
  readonly requests: number;
}

type Json = Record<string, unknown>;

const isObject = (v: unknown): v is Json => typeof v === "object" && v !== null && !Array.isArray(v);

/** A number sent as a JSON number or a numeric string. */
export const lenientNumber = (v: unknown): number | null => {
  if (typeof v === "number") return Number.isFinite(v) ? v : null;
  if (typeof v === "string" && v.trim() !== "") {
    const n = Number(v.trim());
    return Number.isFinite(n) ? n : null;
  }
  return null;
};

/** A non-negative count; out-of-range values clamp instead of failing. */
const count = (v: unknown): number | null => {
  const n = lenientNumber(v);
  return n === null ? null : Math.min(Math.max(Math.trunc(n), 0), Number.MAX_SAFE_INTEGER);
};

/** Unix seconds, Unix milliseconds, or ISO 8601. Anything past 10^10 seconds must be milliseconds. */
export const lenientDate = (v: unknown): number | null => {
  const n = lenientNumber(v);
  if (n !== null) return n > 0 ? (n > 10_000_000_000 ? n : n * 1000) : null;
  if (typeof v === "string") {
    const t = Date.parse(v);
    return Number.isNaN(t) ? null : t;
  }
  return null;
};

const parse = (text: string): unknown => {
  try {
    return JSON.parse(text);
  } catch {
    throw new Unreadable("not JSON");
  }
};

/** A zero or missing cap would make every percentage meaningless, so the window is dropped. */
const window = (v: unknown): Window | null => {
  if (!isObject(v)) return null;
  const cap = lenientNumber(v["cap"]);
  if (cap === null || cap <= 0) return null;
  return { used: lenientNumber(v["used"]) ?? 0, cap, resetsAt: lenientDate(v["resetAt"]) };
};

export const decodeUsage = (text: string): Usage => {
  const body = parse(text);
  if (!isObject(body) || !isObject(body["credits"])) throw new Unreadable("no credits");
  const credits = body["credits"];
  const monthlyRemaining = lenientNumber(credits["monthlyCredits"]);
  if (monthlyRemaining === null) throw new Unreadable("no monthlyCredits");
  const limits = isObject(body["windowLimits"]) ? body["windowLimits"] : isObject(credits["windowLimits"]) ? credits["windowLimits"] : {};
  return {
    fiveHour: window(limits["fiveHour"]),
    weekly: window(limits["weekly"]),
    monthlyRemaining,
    monthlyGranted: lenientNumber(credits["monthlyCreditsGranted"]),
  };
};

/** Null is the free tier, but only for an explicit `"data": null` on success. */
export const decodeSubscription = (text: string): Subscription | null => {
  const body = parse(text);
  if (!isObject(body) || body["success"] !== true || !("data" in body)) throw new Unreadable("bad envelope");
  const data = body["data"];
  if (data === null) return null;
  if (!isObject(data) || typeof data["planId"] !== "string") throw new Unreadable("no planId");
  return { planId: data["planId"], periodEnd: lenientDate(data["currentPeriodEnd"]) };
};

/** The body itself, or the same thing inside a `data` wrapper. */
const unwrap = (body: unknown): Json => (isObject(body) && isObject(body["data"]) ? body["data"] : isObject(body) ? body : {});

/** Accepts `{"summary": {...}}`, `{"data": {"summary": {...}}}`, `{"data": {...}}` or a flat body. */
export const decodeSpend = (text: string): SpendTotals => {
  const payload = unwrap(parse(text));
  const totals = isObject(payload["summary"]) && lenientNumber(payload["summary"]["totalCost"]) !== null ? payload["summary"] : payload;
  const cost = lenientNumber(totals["totalCost"]);
  if (cost === null) throw new Unreadable("no totalCost");
  const tokensIn = count(totals["totalTokensIn"]) ?? 0;
  const tokensOut = count(totals["totalTokensOut"]) ?? Math.max((count(totals["totalTokens"]) ?? 0) - tokensIn, 0);
  return { cost, tokensIn, tokensOut, requests: count(totals["totalCount"]) ?? 0 };
};

const HANDLE = /^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/;

/**
 * The Studio handle (org login, else user name). It becomes a URL path segment, so only what a
 * handle can be is accepted; a malformed org login falls back to the user name.
 */
export const decodeHandle = (text: string): string | null => {
  const payload = unwrap(parse(text));
  const org = isObject(payload["org"]) ? payload["org"]["login"] : undefined;
  const user = isObject(payload["user"]) ? payload["user"]["userName"] : undefined;
  return [org, user].find((v): v is string => typeof v === "string" && HANDLE.test(v)) ?? null;
};
