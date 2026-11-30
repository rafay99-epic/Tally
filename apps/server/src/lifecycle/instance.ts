import { chmodSync, closeSync, existsSync, openSync, readFileSync, rmSync, writeFileSync, writeSync } from "node:fs";

import { EngineFile } from "@tally/contracts";
import * as Schema from "effect/Schema";

const decodeEngineFile = Schema.decodeUnknownSync(Schema.fromJsonString(EngineFile));

export const isAlive = (pid: number): boolean => {
  try {
    process.kill(pid, 0);
    return true;
  } catch (error) {
    // EPERM means it exists but belongs to someone else.
    return (error as NodeJS.ErrnoException).code === "EPERM";
  }
};

/** `engine.json`, if present and well formed. Says nothing about whether that engine is alive. */
export const readEngineFile = (path: string): EngineFile | null => {
  try {
    return decodeEngineFile(readFileSync(path, "utf8"));
  } catch {
    return null;
  }
};

export const writeEngineFile = (path: string, file: EngineFile): void => {
  writeFileSync(path, JSON.stringify(file), { mode: 0o600 });
  chmodSync(path, 0o600);
};

/** Removes `engine.json` only if it still describes this process. */
export const removeEngineFile = (path: string, pid: number): void => {
  if (readEngineFile(path)?.pid === pid) rmSync(path, { force: true });
};

export type Lock = { readonly held: true; release(): void } | { readonly held: false; readonly owner: number };

/**
 * One engine per channel. The lock file holds the owner's pid; a lock left by a dead process is
 * taken over.
 */
export const acquireLock = (path: string): Lock => {
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const fd = openSync(path, "wx", 0o600);
      writeSync(fd, String(process.pid));
      closeSync(fd);
      return {
        held: true,
        release: () => {
          if (existsSync(path) && readFileSync(path, "utf8").trim() === String(process.pid)) rmSync(path, { force: true });
        },
      };
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== "EEXIST") throw error;
      const owner = Number.parseInt(readFileSync(path, "utf8").trim(), 10);
      if (Number.isFinite(owner) && owner !== process.pid && isAlive(owner)) return { held: false, owner };
      rmSync(path, { force: true });
    }
  }
  return { held: false, owner: -1 };
};

/** A free loopback port: the preferred one if it's free, else one the OS picks. */
export const pickPort = (preferred: number): number => {
  const tryPort = (port: number): number | null => {
    try {
      const server = Bun.listen({ hostname: "127.0.0.1", port, socket: { data() {} } });
      const bound = server.port;
      server.stop(true);
      return bound;
    } catch {
      return null;
    }
  };
  const port = tryPort(preferred) ?? tryPort(0);
  if (port === null) throw new Error("no free loopback port");
  return port;
};
