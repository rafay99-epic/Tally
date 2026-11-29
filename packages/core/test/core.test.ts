import { describe, expect, test } from "bun:test";

import { defaultLabel, estimatePace, keyHint, menuBar, monthlyRunsOutAt, monthlyWindow, planFit, planView, projectName, rollUp, roomiest, spark, summarize, toCsv, trend, type Sample, type Turn } from "../src/index.ts";

const sample = (minutes: number, used: number, resetsAt: number | null = null, cap = 100): Sample => ({ at: minutes * 60_000, used, cap, resetsAt });

describe("trend", () => {
  const sample = (minute: number, used: number, resetsAt: number | null = null): Sample => ({ at: minute * 60_000, used, cap: 100, resetsAt });
  test("percentage points gained over the last hour of the current window", () => {
    expect(trend([sample(0, 10), sample(30, 20), sample(70, 35)], 70 * 60_000)).toBe(15);
    // A reset (use dropping) starts the window over.
    expect(trend([sample(40, 90), sample(50, 5), sample(60, 12)], 60 * 60_000)).toBe(7);
    expect(trend([sample(0, 10), sample(2, 12)], 2 * 60_000)).toBeNull();
    expect(trend([], 0)).toBeNull();
  });
});

describe("pace", () => {
  test("climbing use reaches the cap before reset", () => {
    // 10 per 10 minutes, 60 left: 60 minutes after the last reading.
    const pace = estimatePace([sample(0, 30), sample(10, 40)], 10 * 60_000);
    expect(pace).toEqual({ _tag: "CapAt", at: 70 * 60_000 });
  });

  test("the window resets first", () => {
    expect(estimatePace([sample(0, 30, 20 * 60_000), sample(10, 40, 20 * 60_000)], 10 * 60_000)).toEqual({ _tag: "ResetsFirst" });
  });

  test("flat use is idle, and too short a span says nothing", () => {
    expect(estimatePace([sample(0, 2), sample(10, 2)], 10 * 60_000)).toEqual({ _tag: "Idle" });
    expect(estimatePace([sample(0, 2), sample(2, 3)], 2 * 60_000)).toBeNull();
  });

  test("readings before a drop belong to the previous window", () => {
    expect(estimatePace([sample(0, 90), sample(5, 5), sample(10, 10)], 10 * 60_000)).toEqual({ _tag: "CapAt", at: 100 * 60_000 });
  });

  test("a full window has no pace", () => {
    expect(estimatePace([sample(0, 50), sample(10, 100)], 10 * 60_000)).toBeNull();
  });
});

describe("accounts", () => {
  test("roomiest needs two readable accounts and prefers 5 hour room, then weekly", () => {
    const a = { id: "a" as never, fiveHour: 0.5, weekly: 0.9 };
    const b = { id: "b" as never, fiveHour: 0.2, weekly: 0.1 };
    const c = { id: "c" as never, fiveHour: 0.2, weekly: 0.0 };
    expect(roomiest([a])).toBeNull();
    expect(roomiest([a, b])).toBe("b" as never);
    expect(roomiest([a, b, c])).toBe("c" as never);
  });

  test("labels and key hints", () => {
    expect(defaultLabel("GOAT", new Set(["GOAT", "GOAT 2"]))).toBe("GOAT 3");
    expect(defaultLabel("Pro", new Set())).toBe("Pro");
    expect(keyHint("user_abcdefghijklmnop1234")).toBe("user_…1234");
    expect(keyHint("short")).toBe("…");
  });

  test("plans and the monthly window", () => {
    expect(planView("individual-go", null).name).toBe("Go");
    expect(planView("team-future", null)).toEqual({ id: "team-future", name: "team-future", monthlyCredits: null, renewsAt: null, free: false });
    expect(monthlyWindow(8, 20, null)?.fraction).toBe(0.6);
    expect(monthlyWindow(4, null, planView("individual-go", 123))?.used).toBe(6);
    expect(monthlyWindow(4, null, null)).toBeNull();
  });
});

describe("usage rows", () => {
  const turn = (model: string, cost: number, tokensIn: number, cacheRead: number, project = "p"): Turn => ({
    at: 0,
    model,
    project,
    cost,
    tokensIn,
    tokensOut: 10,
    cacheRead,
  });

  test("groups by model, most expensive first, with cache hit rate and cost per turn", () => {
    const rows = summarize([turn("z-ai/glm-5.3-flash", 1, 100, 50), turn("z-ai/glm-5.3-flash", 2, 100, 50), turn("ox-alpha", 0, 10, 0)], "model");
    expect(rows.map((r) => r.name)).toEqual(["glm-5.3-flash", "ox-alpha"]);
    expect(rows[0]).toMatchObject({ provider: "z-ai", cost: 3, tokens: 220, turns: 2, cacheHitRate: 0.5, costPerTurn: 1.5 });
  });

  test("project names drop the home and code folder", () => {
    expect(projectName("users-prometheus-code-envpilot-action")).toBe("envpilot-action");
    expect(projectName("users-prometheus")).toBe("~");
    expect(projectName("private-tmp-ccprobe")).toBe("private-tmp-ccprobe");
  });

  test("sparklines are thinned by bucket max", () => {
    const many = Array.from({ length: 200 }, (_, i) => sample(i, i % 10 === 0 ? 100 : 0));
    const points = spark(many, 20);
    expect(points).toHaveLength(20);
    expect(points.every((p) => p === 1)).toBe(true);
  });
});

describe("features", () => {
  const w = (fraction: number) => ({ used: fraction * 4, cap: 4, percent: Math.round(fraction * 100), fraction, resetsAt: null });
  const acct = (id: string, five: number, weekly = 0.5, revoked = false, capAt: number | null = null) => ({
    id: id as never,
    revoked,
    fiveHour: w(five),
    weekly: w(weekly),
    pace: capAt === null ? null : ({ _tag: "CapAt", at: capAt } as const),
    weeklyPace: null,
    freshness: "live" as const,
  });

  test("label styles pick the metric and account", () => {
    const a = acct("a", 0.2, 0.7);
    const b = acct("b", 0.9);
    expect(menuBar("focused", a, [a, b])).toMatchObject({ _tag: "Window", account: "a", metric: "fiveHour", showText: true });
    expect(menuBar("ring", a, [a, b])).toMatchObject({ account: "a", showText: false });
    expect(menuBar("nextCap", a, [a, b])).toMatchObject({ account: "b", forecast: "calm" });
    expect(menuBar("weekly", a, [a, b])).toMatchObject({ metric: "weekly", window: { percent: 70 } });
    expect(menuBar("focused", acct("c", 0.1, 0.1, true), [])).toEqual({ _tag: "Revoked", account: "c" as never });
    expect(menuBar("focused", null, [])).toEqual({ _tag: "Idle" });
  });

  test("next cap picks the soonest cap, skips revoked accounts, and marks the forecast", () => {
    const soon = acct("soon", 0.3, 0.5, false, 1_000);
    const later = acct("later", 0.8, 0.5, false, 5_000);
    const revoked = acct("gone", 0.2, 0.5, true, 10);
    expect(menuBar("nextCap", later, [later, soon, revoked])).toMatchObject({ account: "soon", forecast: "willCap" });
    expect(menuBar("nextCap", soon, [soon, acct("full", 1)])).toMatchObject({ account: "full", forecast: "atCap" });
    expect(menuBar("nextCap", revoked, [revoked])).toEqual({ _tag: "Revoked", account: "gone" as never });
  });

  test("the label carries whether its numbers are live", () => {
    const offline = { ...acct("a", 0.4), freshness: "offline" as const };
    expect(menuBar("focused", offline, [offline])).toMatchObject({ freshness: "offline" });
  });

  test("rollups keep the latest spend, the peaks, and count cap hits on the way up", () => {
    const r1 = rollUp(null, { day: "2026-12-01", fiveHour: 0.5, weekly: 0.2, todayCost: 1, todayRequests: 3 }, null);
    const r2 = rollUp(r1, { day: "2026-12-01", fiveHour: 1, weekly: 0.3, todayCost: 2, todayRequests: 5 }, 0.5);
    const r3 = rollUp(r2, { day: "2026-12-01", fiveHour: 1, weekly: 0.3, todayCost: null, todayRequests: null }, 1);
    expect(r3).toEqual({ day: "2026-12-01", cost: 2, requests: 5, peakFive: 1, peakWeek: 0.3, capHits: 1 });
  });

  test("plan fit needs a week, then calls tight, roomy with a cheaper plan, or fits", () => {
    const day = (i: number, peakWeek: number, capHits = 0) => ({ day: `2026-12-${String(i).padStart(2, "0")}`, peakWeek, capHits });
    const goat = planView("individual-goat", null);
    expect(planFit([day(1, 0.1)], goat)).toBeNull();
    expect(planFit(Array.from({ length: 7 }, (_, i) => day(i + 1, 0.9, i > 3 ? 1 : 0)), goat)).toEqual({ _tag: "Tight", capHits: 3 });
    expect(planFit(Array.from({ length: 7 }, (_, i) => day(i + 1, 0.3)), goat)).toEqual({ _tag: "Roomy", peakWeekly: 0.3, cheaper: "Pro" });
    expect(planFit(Array.from({ length: 7 }, (_, i) => day(i + 1, 0.6)), goat)).toEqual({ _tag: "Fits", peakWeekly: 0.6 });
  });

  test("monthly credits last as long as the recent daily average allows", () => {
    const days = [1, 2, 3].map((i) => ({ day: `2026-12-0${i}`, cost: 2 }));
    expect(monthlyRunsOutAt(10, days, 0)).toBe(5 * 86_400_000);
    expect(monthlyRunsOutAt(10, days.slice(0, 2), 0)).toBeNull();
    expect(monthlyRunsOutAt(0, days, 0)).toBeNull();
  });

  test("CSV quotes what needs it and defuses spreadsheet formulas", () => {
    expect(toCsv(["a", "b"], [["=1+1", 'say "hi", ok']])).toBe(`a,b\n'=1+1,"say ""hi"", ok"\n`);
  });
});
