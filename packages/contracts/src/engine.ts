import * as Schema from "effect/Schema";

/** How the engine was started. `child` engines exit when their parent closes stdin. */
export const EngineMode = Schema.Literals(["child", "foreground", "background"]);
export type EngineMode = typeof EngineMode.Type;

export const EngineInfo = Schema.Struct({
  protocol: Schema.Number,
  version: Schema.String,
  channel: Schema.Literals(["stable", "dev"]),
  mode: EngineMode,
  pid: Schema.Number,
  port: Schema.Number,
  startedAt: Schema.Number,
  dataDir: Schema.String,
});
export type EngineInfo = typeof EngineInfo.Type;

/**
 * `<data dir>/engine.json`, mode 0600. How clients find a running engine. The token rotates on
 * every start and authorizes the WebSocket.
 */
export const EngineFile = Schema.Struct({
  pid: Schema.Number,
  port: Schema.Number,
  token: Schema.String,
  protocol: Schema.Number,
  version: Schema.String,
  mode: EngineMode,
  startedAt: Schema.Number,
});
export type EngineFile = typeof EngineFile.Type;

/** The single line a `child` engine prints on stdout once it's listening (or already running). */
export const ReadyLine = Schema.Union([
  Schema.Struct({ t: Schema.Literal("ready"), port: Schema.Number, token: Schema.String, protocol: Schema.Number, version: Schema.String }),
  Schema.Struct({ t: Schema.Literal("busy"), pid: Schema.Number, port: Schema.Number }),
]);
export type ReadyLine = typeof ReadyLine.Type;

export const DoctorAccount = Schema.Struct({
  id: Schema.String,
  label: Schema.String,
  keyHint: Schema.String,
  enabled: Schema.Boolean,
  state: Schema.String,
  lastSuccessAt: Schema.NullOr(Schema.Number),
  lastError: Schema.NullOr(Schema.Struct({ at: Schema.Number, kind: Schema.String, status: Schema.NullOr(Schema.Number) })),
  secretReadable: Schema.Boolean,
});

export const DoctorReport = Schema.Struct({
  info: EngineInfo,
  uptimeMs: Schema.Number,
  awake: Schema.Boolean,
  paths: Schema.Struct({ data: Schema.String, database: Schema.String, logs: Schema.String, engineFile: Schema.String }),
  database: Schema.Struct({ bytes: Schema.Number, accounts: Schema.Number, readings: Schema.Number, turns: Schema.Number }),
  secretStore: Schema.Struct({ ok: Schema.Boolean, message: Schema.NullOr(Schema.String) }),
  commandCode: Schema.Struct({ home: Schema.String, logFiles: Schema.Number, cmdLogin: Schema.Boolean }),
  /** Total size of the log files, and when the oldest one was last written (null with none). */
  logs: Schema.Struct({ bytes: Schema.Number, since: Schema.NullOr(Schema.Number) }),
  /**
   * The `tally` command: where one is installed (null when none is found on the usual paths), and
   * the binary an install would link to (null when the engine runs from source).
   */
  cli: Schema.Struct({ installedAt: Schema.NullOr(Schema.String), binary: Schema.NullOr(Schema.String) }),
  accounts: Schema.Array(DoctorAccount),
  recentErrors: Schema.Array(Schema.Struct({ t: Schema.String, src: Schema.String, msg: Schema.String })),
});
export type DoctorReport = typeof DoctorReport.Type;
