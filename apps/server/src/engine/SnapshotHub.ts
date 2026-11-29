import type { Snapshot } from "@tally/contracts";

import type { Engine } from "./Engine.ts";

const COALESCE_MS = 250;
/** Time-based values (pace, sparkline span, "today") need a rebuild even when nothing happened. */
const TICK_MS = 60_000;

/** Snapshot without its timestamp, for "did anything a client shows change?". */
const keyOf = (s: Snapshot): string => JSON.stringify({ ...s, takenAt: 0 });

/**
 * Holds the latest snapshot and pushes it to subscribers. Changes are coalesced (at most 4 a
 * second) and deduplicated, so a refresh of ten accounts sends a handful of snapshots, not dozens.
 */
export class SnapshotHub {
  private latest: Snapshot;
  private key: string;
  private timer: ReturnType<typeof setTimeout> | null = null;
  private readonly tick: ReturnType<typeof setInterval>;
  private readonly listeners = new Set<(snapshot: Snapshot) => void>();
  private readonly offChange: () => void;

  private readonly engine: Engine;

  constructor(engine: Engine) {
    this.engine = engine;
    this.latest = engine.snapshot();
    this.key = keyOf(this.latest);
    this.offChange = engine.onChange(() => this.schedule());
    this.tick = setInterval(() => this.schedule(), TICK_MS);
    this.tick.unref?.();
  }

  current(): Snapshot {
    return this.latest;
  }

  subscribe(listener: (snapshot: Snapshot) => void): () => void {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  }

  close(): void {
    this.offChange();
    clearInterval(this.tick);
    if (this.timer !== null) clearTimeout(this.timer);
  }

  private schedule(): void {
    if (this.timer !== null) return;
    this.timer = setTimeout(() => {
      this.timer = null;
      const next = this.engine.snapshot();
      const key = keyOf(next);
      if (key === this.key) return;
      this.latest = next;
      this.key = key;
      for (const listener of this.listeners) listener(next);
    }, COALESCE_MS);
  }
}
