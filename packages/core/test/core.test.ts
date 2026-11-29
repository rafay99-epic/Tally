import { describe, expect, test } from "bun:test";

import { defaultLabel, estimatePace, keyHint, monthlyWindow, planView, projectName, roomiest, spark, summarize, type Sample, type Turn } from "../src/index.ts";

const sample = (minutes: number, used: number, resetsAt: number | null = null, cap = 100): Sample => ({ at: minutes * 60_000, used, cap, resetsAt });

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
