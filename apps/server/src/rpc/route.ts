import { timingSafeEqual } from "node:crypto";

import { PROTOCOL_VERSION, TallyRpc } from "@tally/contracts";
import * as Effect from "effect/Effect";
import * as HttpRouter from "effect/http/HttpRouter";
import * as HttpServerRequest from "effect/http/HttpServerRequest";
import * as HttpServerResponse from "effect/http/HttpServerResponse";
import * as RpcSerialization from "effect/rpc/RpcSerialization";
import * as RpcServer from "effect/rpc/RpcServer";

import { EngineContext } from "../context.ts";
import { handlersLayer } from "./handlers.ts";

const problem = (status: number, code: string, message: string) => HttpServerResponse.jsonUnsafe({ code, message }, { status });

const sameToken = (given: string, expected: string): boolean => {
  const a = Buffer.from(given);
  const b = Buffer.from(expected);
  return a.length === b.length && timingSafeEqual(a, b);
};

/**
 * Why a request may not reach the engine, or null when it may. Loopback only, a bearer token from
 * `engine.json` or the ready line, and no browser `Origin` (stops web pages and DNS rebinding).
 */
export const rejection = (
  headers: Readonly<Record<string, string | undefined>>,
  port: number,
  token: string,
): { status: number; code: string } | null => {
  const host = headers["host"] ?? "";
  if (host !== `127.0.0.1:${port}` && host !== `localhost:${port}`) return { status: 421, code: "host" };
  if (headers["origin"] !== undefined) return { status: 403, code: "origin" };
  const auth = headers["authorization"] ?? "";
  if (!auth.startsWith("Bearer ") || !sameToken(auth.slice(7), token)) return { status: 401, code: "token" };
  return null;
};

/** WebSocket RPC at `/rpc`, one server per connection (Vitals' `ws/route.ts` pattern). */
export const rpcRoute = HttpRouter.add(
  "GET",
  "/rpc",
  Effect.gen(function* () {
    const request = yield* HttpServerRequest.HttpServerRequest;
    const context = yield* EngineContext;
    const denied = rejection(request.headers, context.port, context.token);
    if (denied !== null) {
      context.log.warn("rpc", "connection rejected", { reason: denied.code, status: denied.status });
      return problem(denied.status, denied.code, "Not allowed");
    }
    const connection = crypto.randomUUID().slice(0, 8);
    context.log.debug("rpc", "connection opened", { connection });
    const handler = yield* Effect.gen(function* () {
      const { protocol, httpEffect } = yield* RpcServer.makeProtocolWithHttpEffectWebsocket;
      yield* RpcServer.make(TallyRpc, { disableTracing: true, disableFatalDefects: true }).pipe(
        Effect.provideService(RpcServer.Protocol, protocol),
        Effect.provide(handlersLayer),
        Effect.forkScoped,
      );
      return httpEffect;
    }).pipe(Effect.provide(RpcSerialization.layerJson));
    return yield* handler.pipe(Effect.ensuring(Effect.sync(() => context.log.debug("rpc", "connection closed", { connection }))));
  }).pipe(Effect.scoped),
);

/** `GET /health`: no auth, no data beyond the version, for quick checks with curl. */
export const healthRoute = HttpRouter.add(
  "GET",
  "/health",
  Effect.gen(function* () {
    const context = yield* EngineContext;
    return HttpServerResponse.jsonUnsafe({ ok: true, protocol: PROTOCOL_VERSION, version: context.info().version });
  }),
);
