import { homedir, platform } from "node:os";
import { join } from "node:path";

/** Release channels install side by side with separate data, secrets and ports. */
export type Channel = "stable" | "dev";

export const BUNDLE_ID: Record<Channel, string> = {
  stable: "com.syntaxlabtechnology.tally",
  dev: "com.syntaxlabtechnology.tally.dev",
};

/** Default engine port per channel. The engine falls back to a free port when it's taken. */
export const DEFAULT_PORT: Record<Channel, number> = { stable: 47900, dev: 47901 };

/**
 * Where the engine keeps its database, logs and `engine.json`. On macOS this is the same folder
 * the v0.5 app used (`~/Library/Application Support/<bundle id>`), so `history.json` is next to it.
 */
export const dataDir = (channel: Channel, env: Record<string, string | undefined> = process.env): string => {
  const id = BUNDLE_ID[channel];
  switch (platform()) {
    case "darwin":
      return join(homedir(), "Library", "Application Support", id);
    case "win32":
      return join(env["APPDATA"] ?? join(homedir(), "AppData", "Roaming"), channel === "dev" ? "Tally Dev" : "Tally");
    default:
      return join(env["XDG_DATA_HOME"] ?? join(homedir(), ".local", "share"), channel === "dev" ? "tally-dev" : "tally");
  }
};

export const logsDir = (data: string): string => join(data, "logs");
export const engineFile = (data: string): string => join(data, "engine.json");
export const lockFile = (data: string): string => join(data, "engine.lock");
export const databaseFile = (data: string): string => join(data, "tally.sqlite");

/** The `cmd` CLI's home. Tally only reads from it. */
export const commandCodeHome = (): string => join(homedir(), ".commandcode");
