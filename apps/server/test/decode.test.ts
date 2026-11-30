import { describe, expect, test } from "bun:test";

import { problemForStatus } from "../src/commandcode/CommandCode.ts";
import { Unreadable, decodeHandle, decodeSpend, decodeSubscription, decodeUsage } from "../src/commandcode/decode.ts";

// Same fixtures as v0.5's CommandCodeDecodingTests.swift and InsightsDecodingTests.swift.

describe("credits", () => {
  test("monthly credits and top-level window limits", () => {
    const u = decodeUsage(`{"credits":{"monthlyCredits":8,"monthlyCreditsGranted":20},
      "windowLimits":{"fiveHour":{"used":1,"cap":4,"resetAt":"2026-11-29T03:00:00.000Z"},
                      "weekly":{"used":30,"cap":60,"resetAt":1800003600000}}}`);
    expect(u.monthlyRemaining).toBe(8);
    expect(u.monthlyGranted).toBe(20);
    expect(u.fiveHour).toEqual({ used: 1, cap: 4, resetsAt: 1_795_921_200_000 });
    expect(u.weekly?.resetsAt).toBe(1_800_003_600_000);
  });

  test("window limits nested under credits", () => {
    const u = decodeUsage(`{"credits":{"monthlyCredits":4,"windowLimits":{"fiveHour":{"used":2,"cap":8}}}}`);
    expect(u.fiveHour).toEqual({ used: 2, cap: 8, resetsAt: null });
  });

  test("numbers as strings and seconds timestamps", () => {
    const u = decodeUsage(`{"credits":{"monthlyCredits":"8.7784"},"windowLimits":{"fiveHour":{"used":"3","cap":"4","resetAt":1800000000}}}`);
    expect(u.monthlyRemaining).toBe(8.7784);
    expect(u.fiveHour).toEqual({ used: 3, cap: 4, resetsAt: 1_800_000_000_000 });
  });

  test("a window with no usable cap is dropped, not fatal", () => {
    const u = decodeUsage(`{"credits":{"monthlyCredits":1},"windowLimits":{"fiveHour":{"used":1,"cap":0},"weekly":{"used":"x"}}}`);
    expect(u.fiveHour).toBeNull();
    expect(u.weekly).toBeNull();
  });

  test("the old shape without window limits still decodes", () => {
    const u = decodeUsage(`{"credits":{"belowThreshold":false,"monthlyCredits":8.7784,"purchasedCredits":0}}`);
    expect(u.fiveHour).toBeNull();
    expect(u.monthlyGranted).toBeNull();
  });

  test("missing monthly credits is unreadable", () => {
    expect(() => decodeUsage(`{"credits":{}}`)).toThrow(Unreadable);
    expect(() => decodeUsage("not json")).toThrow(Unreadable);
  });
});

describe("subscription", () => {
  test("plan and period end", () => {
    expect(decodeSubscription(`{"success":true,"data":{"planId":"individual-go","currentPeriodEnd":"2026-06-06T07:28:50.000Z"}}`)).toEqual({
      planId: "individual-go",
      periodEnd: 1_780_730_930_000,
    });
  });

  test("explicit null data is the free tier; a failure envelope is unreadable", () => {
    expect(decodeSubscription(`{"success":true,"data":null}`)).toBeNull();
    expect(() => decodeSubscription(`{"success":false}`)).toThrow(Unreadable);
    expect(() => decodeSubscription(`{"success":true,"data":{"status":"active"}}`)).toThrow(Unreadable);
    expect(() => decodeSubscription("<html>")).toThrow(Unreadable);
  });
});

describe("spend", () => {
  test("summary, wrapped, and flat shapes", () => {
    expect(decodeSpend(`{"summary":{"totalCost":21.4,"totalTokensIn":1200,"totalTokensOut":300,"totalCount":42}}`)).toEqual({
      cost: 21.4,
      tokensIn: 1200,
      tokensOut: 300,
      requests: 42,
    });
    expect(decodeSpend(`{"success":true,"data":{"summary":{"totalCost":"3.5","totalCount":"7"}}}`)).toEqual({ cost: 3.5, tokensIn: 0, tokensOut: 0, requests: 7 });
    expect(decodeSpend(`{"totalCost":1,"totalTokens":10,"totalTokensIn":4}`)).toEqual({ cost: 1, tokensIn: 4, tokensOut: 6, requests: 0 });
  });

  test("absurd counts clamp; no cost is unreadable", () => {
    const s = decodeSpend(`{"summary":{"totalCost":1,"totalTokensIn":1e30,"totalTokensOut":-5,"totalCount":1e19}}`);
    expect(s.tokensIn).toBe(Number.MAX_SAFE_INTEGER);
    expect(s.tokensOut).toBe(0);
    expect(() => decodeSpend(`{"summary":{}}`)).toThrow(Unreadable);
  });
});

describe("handle", () => {
  test("org login first, user name as fallback, only safe handles", () => {
    expect(decodeHandle(`{"user":{"userName":"rafay"},"org":{"login":"syntax"}}`)).toBe("syntax");
    expect(decodeHandle(`{"data":{"user":{"userName":"rafay"},"org":null}}`)).toBe("rafay");
    expect(decodeHandle(`{"user":{}}`)).toBeNull();
    expect(decodeHandle(`{"user":{"userName":"../evil?x=1"}}`)).toBeNull();
    expect(decodeHandle(`{"user":{"userName":"rafay.99_dev"}}`)).toBe("rafay.99_dev");
    expect(decodeHandle(`{"user":{"userName":"rafay"},"org":{"login":"bad org"}}`)).toBe("rafay");
  });
});

test("status codes", () => {
  expect(problemForStatus(200)).toBeNull();
  expect(problemForStatus(401)).toEqual({ kind: "revoked", status: 401 });
  expect(problemForStatus(403)).toEqual({ kind: "revoked", status: 403 });
  expect(problemForStatus(503)).toEqual({ kind: "server", status: 503 });
});
