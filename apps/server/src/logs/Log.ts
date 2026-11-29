import { appendFileSync, existsSync, mkdirSync, readdirSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";

/**
 * Local JSON-lines logs, one object per line, so an agent can read `logs/` and find the cause of a
 * failure. No telemetry: nothing here leaves the machine. Keys are masked before anything is written.
 *
 * Fixed fields: `t` (ISO time), `level`, `src`, `msg`, `run` (one id per engine start), `version`.
 * Everything else is context. `docs/diagnose.md` documents the sources and messages.
 */

export type Level = "debug" | "info" | "warn" | "error";
const RANK: Record<Level, number> = { debug: 10, info: 20, warn: 30, error: 40 };

export interface LogLine {
  readonly t: string;
  readonly level: Level;
  readonly src: string;
  readonly msg: string;
  readonly [key: string]: unknown;
}

const SECRET_FIELDS = /^(key|apiKey|token|authorization|secret|password|value)$/i;
const BEARER = /Bearer\s+[^\s"']+/gi;
/** Command Code keys look like `user_` or `org_` plus a long random tail. */
const KEY_SHAPE = /\b[a-z]{2,8}_[A-Za-z0-9]{24,}\b/g;

/** Masks secrets in any value: secret-named fields, bearer headers and key-shaped strings. */
export const redact = (value: unknown, extra: ReadonlyArray<string> = []): unknown => {
  if (typeof value === "string") {
    let out = value.replace(BEARER, "Bearer ***").replace(KEY_SHAPE, (m) => `${m.slice(0, m.indexOf("_") + 1)}***`);
    for (const secret of extra) if (secret.length >= 8) out = out.split(secret).join("***");
    return out;
  }
  if (Array.isArray(value)) return value.map((v) => redact(v, extra));
  if (typeof value === "object" && value !== null) {
    return Object.fromEntries(
      Object.entries(value).map(([k, v]) => [k, SECRET_FIELDS.test(k) && typeof v === "string" ? "***" : redact(v, extra)]),
    );
  }
  return value;
};

export interface LogOptions {
  readonly dir: string;
  readonly file?: string;
  readonly run: string;
  readonly version: string;
  readonly level?: Level;
  readonly maxBytes?: number;
  readonly keepFiles?: number;
  /** Also print each line to stderr (foreground `tally serve`). */
  readonly echo?: boolean;
}

export class Log {
  level: Level;
  private readonly path: string;
  private size: number;
  private readonly maxBytes: number;
  private readonly keepFiles: number;
  /** Last lines at any level, for crash files. */
  private readonly tail: Array<string> = [];
  /** Last warnings and errors, for `engine.doctor`. */
  readonly recentProblems: Array<LogLine> = [];
  /** Strings that must never reach a log line (keys seen this run). */
  private readonly secrets = new Set<string>();

  private readonly options: LogOptions;

  constructor(options: LogOptions) {
    this.options = options;
    mkdirSync(options.dir, { recursive: true, mode: 0o700 });
    this.path = join(options.dir, options.file ?? "engine.log");
    this.size = existsSync(this.path) ? statSync(this.path).size : 0;
    this.level = options.level ?? "info";
    this.maxBytes = options.maxBytes ?? 5 * 1024 * 1024;
    this.keepFiles = options.keepFiles ?? 5;
  }

  get file(): string {
    return this.path;
  }

  /** Registers a value to mask everywhere, as a second line of defense behind the field rules. */
  protect(secret: string): void {
    if (secret.length >= 8) this.secrets.add(secret);
  }

  debug(src: string, msg: string, context?: Record<string, unknown>): void {
    this.write("debug", src, msg, context);
  }
  info(src: string, msg: string, context?: Record<string, unknown>): void {
    this.write("info", src, msg, context);
  }
  warn(src: string, msg: string, context?: Record<string, unknown>): void {
    this.write("warn", src, msg, context);
  }
  error(src: string, msg: string, context?: Record<string, unknown>): void {
    this.write("error", src, msg, context);
  }

  /** Writes `crash-<time>.log` with the cause and the last 200 lines; keeps the newest 20. */
  crash(reason: string, detail: string): string {
    const file = join(this.options.dir, `crash-${new Date().toISOString().replace(/[:.]/g, "-")}.log`);
    const body = [
      `reason: ${reason}`,
      `version: ${this.options.version}`,
      `run: ${this.options.run}`,
      `pid: ${process.pid}`,
      `uptimeMs: ${Math.round(process.uptime() * 1000)}`,
      "",
      String(redact(detail, [...this.secrets])),
      "",
      "last log lines:",
      ...this.tail,
    ].join("\n");
    writeFileSync(file, body, { mode: 0o600 });
    const crashes = readdirSync(this.options.dir).filter((f) => f.startsWith("crash-")).sort();
    for (const old of crashes.slice(0, Math.max(crashes.length - 20, 0))) rmSync(join(this.options.dir, old), { force: true });
    this.error("engine", "crash", { reason, file });
    return file;
  }

  private write(level: Level, src: string, msg: string, context?: Record<string, unknown>): void {
    if (RANK[level] < RANK[this.level]) return;
    const line = {
      t: new Date().toISOString(),
      level,
      src,
      msg,
      run: this.options.run,
      version: this.options.version,
      ...(context === undefined ? {} : (redact(context, [...this.secrets]) as Record<string, unknown>)),
    } satisfies LogLine;
    const text = `${JSON.stringify(line)}\n`;
    this.tail.push(text.trimEnd());
    if (this.tail.length > 200) this.tail.shift();
    if (RANK[level] >= RANK.warn) {
      this.recentProblems.push(line);
      if (this.recentProblems.length > 50) this.recentProblems.shift();
    }
    if (this.options.echo === true) process.stderr.write(text);
    try {
      if (this.size + text.length > this.maxBytes) this.rotate();
      appendFileSync(this.path, text, { mode: 0o600 });
      this.size += Buffer.byteLength(text);
    } catch {
      // A full disk or a removed folder must never take the engine down. The line is lost.
    }
  }

  /** engine.log → engine.log.1 → … → engine.log.<keep-1>, oldest dropped. */
  private rotate(): void {
    for (let i = this.keepFiles - 1; i >= 1; i--) {
      const from = i === 1 ? this.path : `${this.path}.${i - 1}`;
      if (existsSync(from)) renameSync(from, `${this.path}.${i}`);
    }
    this.size = 0;
  }
}

/** A short random id, for runs and the like. */
export const shortId = (prefix: string): string => `${prefix}_${crypto.randomUUID().slice(0, 8)}`;
