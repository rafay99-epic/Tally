import { readFileSync } from "node:fs";

import { EngineFile, PROTOCOL_VERSION, TallyRpc } from "@tally/contracts";
import { dataDir, engineFile, type Channel } from "@tally/shared";
import * as Effect from "effect/Effect";
import * as Layer from "effect/Layer";
import * as RpcClient from "effect/rpc/RpcClient";
import type { RpcClientError } from "effect/rpc/RpcClientError";
import * as RpcSerialization from "effect/rpc/RpcSerialization";
import * as Schema from "effect/Schema";
import * as Scope from "effect/Scope";
import * as Socket from "effect/socket/Socket";

/**
 * The TypeScript client for a running engine: find it through `engine.json`, connect over the
 * loopback WebSocket with its token, and call `TallyRpc`. Used by the CLI now and by a future
 * Electron or web UI.
 */

export type TallyClient = RpcClient.FromGroup<typeof TallyRpc, RpcClientError>;

const decodeEngineFile = Schema.decodeUnknownSync(Schema.fromJsonString(EngineFile));

const alive = (pid: number): boolean => {
  try {
    process.kill(pid, 0);
    return true;
  } catch (error) {
    return (error as NodeJS.ErrnoException).code === "EPERM";
  }
};

/** The running engine for this channel, or null when none is running (or its file is stale). */
export const findEngine = (channel: Channel, dir: string = dataDir(channel)): EngineFile | null => {
  try {
    const file = decodeEngineFile(readFileSync(engineFile(dir), "utf8"));
    return alive(file.pid) ? file : null;
  } catch {
    return null;
  }
};

export class EngineMismatch extends Error {
  override readonly name = "EngineMismatch";
}

/**
 * A connected client, closed when `scope` closes. Fails fast (no retries): callers decide whether
 * to start an engine and try again.
 */
export const connect = (file: EngineFile): Effect.Effect<TallyClient, EngineMismatch, Scope.Scope> =>
  Effect.gen(function* () {
    if (file.protocol !== PROTOCOL_VERSION) {
      return yield* Effect.fail(new EngineMismatch(`engine speaks protocol ${file.protocol}, this client ${PROTOCOL_VERSION}; restart Tally`));
    }
    // Sending the token as a header needs Bun's WebSocket (Node's and browsers' can't); an
    // Electron renderer will need its own constructor, so fail loudly rather than connect unauthenticated.
    if (typeof Bun === "undefined") return yield* Effect.die(new Error("@tally/client-runtime connect() needs Bun"));
    const webSocket: Socket.WebSocketConstructor["Service"] = (url) =>
      new WebSocket(url, { headers: { Authorization: `Bearer ${file.token}` } });
    const protocol = Layer.effect(RpcClient.Protocol, RpcClient.makeProtocolSocket({ retryTransientErrors: false })).pipe(
      Layer.provide(
        Layer.mergeAll(
          Socket.layerWebSocket(`ws://127.0.0.1:${file.port}/rpc`).pipe(Layer.provide(Layer.succeed(Socket.WebSocketConstructor, webSocket))),
          RpcSerialization.layerJson,
        ),
      ),
    );
    // Built into the caller's scope: `Effect.provide(layer)` would close the socket as soon as
    // `make` returned, and every call after that would wait forever.
    const context = yield* Layer.build(protocol);
    return yield* RpcClient.make(TallyRpc).pipe(Effect.provide(context));
  });
