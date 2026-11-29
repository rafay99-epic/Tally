import type { Problem } from "@tally/contracts";

import { Unreadable, decodeHandle, decodeSpend, decodeSubscription, decodeUsage } from "./decode.ts";
import type { SpendTotals, Subscription, Usage } from "./decode.ts";

/** A failed read, as the UI will describe it. */
export class FetchFailed extends Error {
  override readonly name = "FetchFailed";
  readonly problem: Problem;
  constructor(problem: Problem) {
    super(problem.kind === "server" ? `server ${problem.status}` : problem.kind);
    this.problem = problem;
  }
}

/** One finished request, for the log. Never carries the key. */
export interface RequestRecord {
  readonly route: string;
  readonly status: number | null;
  readonly ms: number;
  readonly problem: Problem["kind"] | null;
  /** The response body, only kept when debug logging asks for it. */
  readonly body?: string;
}

/** Command Code's billing API. `liveCommandCode` is the real one; tests pass fakes. */
export interface CommandCode {
  usage(key: string): Promise<Usage>;
  /** Null means no subscription (free tier). */
  subscription(key: string): Promise<Subscription | null>;
  /** Spend since `since`, or over the current billing period when null. */
  spend(key: string, since: number | null): Promise<SpendTotals>;
  handle(key: string): Promise<string | null>;
}

const TIMEOUT_MS = 15_000;

export const problemForStatus = (status: number): Problem | null =>
  status >= 200 && status < 300 ? null : status === 401 || status === 403 ? { kind: "revoked", status } : { kind: "server", status };

export const liveCommandCode = (options: {
  readonly base?: string;
  readonly onRequest?: (record: RequestRecord) => void;
  readonly keepBodies?: () => boolean;
}): CommandCode => {
  const base = options.base ?? "https://api.commandcode.ai";
  const get = async <A>(route: string, key: string, decode: (text: string) => A, query?: Record<string, string>): Promise<A> => {
    const url = new URL(route, base);
    for (const [k, v] of Object.entries(query ?? {})) url.searchParams.set(k, v);
    const started = performance.now();
    const record = (status: number | null, problem: Problem["kind"] | null, body?: string) =>
      options.onRequest?.({ route, status, ms: Math.round(performance.now() - started), problem, ...(body === undefined ? {} : { body }) });
    let response: Response;
    try {
      response = await fetch(url, {
        headers: { Authorization: `Bearer ${key}`, Accept: "application/json" },
        signal: AbortSignal.timeout(TIMEOUT_MS),
      });
    } catch {
      record(null, "offline");
      throw new FetchFailed({ kind: "offline", status: null });
    }
    const text = await response.text().catch(() => "");
    const keep = options.keepBodies?.() === true ? text.slice(0, 4_000) : undefined;
    const problem = problemForStatus(response.status);
    if (problem !== null) {
      record(response.status, problem.kind, keep);
      throw new FetchFailed(problem);
    }
    try {
      const value = decode(text);
      record(response.status, null, keep);
      return value;
    } catch (error) {
      if (!(error instanceof Unreadable)) throw error;
      record(response.status, "unreadable", keep);
      throw new FetchFailed({ kind: "unreadable", status: response.status });
    }
  };
  return {
    usage: (key) => get("/alpha/billing/credits", key, decodeUsage),
    subscription: (key) => get("/alpha/billing/subscriptions", key, decodeSubscription),
    spend: (key, since) =>
      get("/alpha/usage/summary", key, decodeSpend, since === null ? undefined : { since: new Date(since).toISOString() }),
    handle: (key) => get("/alpha/whoami", key, decodeHandle),
  };
};
