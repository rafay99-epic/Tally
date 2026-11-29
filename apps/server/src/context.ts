import type { DoctorReport, EngineInfo } from "@tally/contracts";
import * as Context from "effect/Context";

import type { Engine } from "./engine/Engine.ts";
import type { SnapshotHub } from "./engine/SnapshotHub.ts";
import type { Log } from "./logs/Log.ts";

/** Everything the RPC layer and background loops need, built once by `serve()`. */
export interface EngineContextShape {
  readonly engine: Engine;
  readonly hub: SnapshotHub;
  readonly log: Log;
  readonly info: () => EngineInfo;
  readonly paths: DoctorReport["paths"];
  /** The bearer token clients must send. Rotates on every start. */
  readonly token: string;
  readonly port: number;
  /** Stops the engine gracefully. */
  readonly shutdown: (reason: string) => void;
}

export class EngineContext extends Context.Service<EngineContext, EngineContextShape>()("@tally/server/EngineContext") {}
