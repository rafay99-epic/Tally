import { accessSync, constants, mkdirSync, readlinkSync, rmSync, statSync, symlinkSync } from "node:fs";
import { homedir } from "node:os";
import { basename, delimiter, join } from "node:path";

import { CliInstallFailed } from "@tally/contracts";

/** Where `tally` goes by default, and the folder that needs no admin rights. */
export const SYSTEM_BIN = "/usr/local/bin";
export const USER_BIN = "~/.local/bin";

const expand = (dir: string, home: string): string => (dir === "~" ? home : dir.startsWith("~/") ? join(home, dir.slice(2)) : dir);

/**
 * The binary an install links to: this process when it is the compiled `tally` (the copy bundled
 * in the app, or a standalone install). Null when the engine runs from source under `bun`.
 */
export const cliBinary = (execPath: string = process.execPath): string | null =>
  /^tally(\.exe)?$/i.test(basename(execPath)) ? execPath : null;

const isExecutable = (path: string): boolean => {
  try {
    accessSync(path, constants.X_OK);
    return statSync(path).isFile();
  } catch {
    return false;
  }
};

/**
 * The first `tally` on `PATH` or in the usual bin folders. The engine runs under the app's minimal
 * `PATH`, so the folders a shell adds (Homebrew, `~/.local/bin`, `~/bin`) are checked too.
 */
export const findInstalled = (env: Record<string, string | undefined> = process.env, home: string = homedir()): string | null => {
  const name = process.platform === "win32" ? "tally.exe" : "tally";
  const dirs = [...(env["PATH"] ?? "").split(delimiter), SYSTEM_BIN, "/opt/homebrew/bin", expand(USER_BIN, home), join(home, "bin")];
  for (const dir of new Set(dirs.filter((d) => d !== ""))) {
    const path = join(dir, name);
    if (isExecutable(path)) return path;
  }
  return null;
};

/** The `tally` bundled in a Tally app (any channel, any location): links to it are ours to replace. */
const TALLY_HELPER = /\.app\/Contents\/Helpers\/tally$/;

const quoted = (s: string): string => `'${s.replaceAll("'", "'\\''")}'`;

/**
 * Links `binary` as `<dir>/tally`, replacing an older Tally link but never a real file or a link
 * to anything else (a Homebrew install, another tool). A `~` folder is
 * created when missing. Failures carry the shell line that does the same by hand.
 */
export const installCli = (binary: string | null, rawDir: string = SYSTEM_BIN, home: string = homedir()): string => {
  const dir = expand(rawDir, home);
  if (process.platform === "win32") throw new CliInstallFailed({ message: "Installing the command isn't supported on Windows yet", dir, command: null });
  if (binary === null) throw new CliInstallFailed({ message: "This engine runs from source; use `pnpm tally` instead", dir, command: null });
  const target = join(dir, "tally");
  const sudo = rawDir.startsWith("~") ? "" : "sudo ";
  const command = `${sudo}mkdir -p ${quoted(dir)} && ${sudo}ln -sf ${quoted(binary)} ${quoted(target)}`;
  try {
    if (rawDir.startsWith("~")) mkdirSync(dir, { recursive: true });
    let existing: string | null = null;
    try {
      existing = readlinkSync(target);
    } catch (error) {
      // ENOENT: nothing there yet. EINVAL: a real file, someone else's, so leave it. Anything else
      // (a link loop, no permission) means it can't be checked, so it isn't touched either.
      const code = (error as { code?: unknown }).code;
      if (code === "EINVAL") throw new CliInstallFailed({ message: `${target} already exists and isn't a link`, dir, command });
      if (code !== "ENOENT") throw error;
    }
    if (existing === binary) return target;
    if (existing !== null && !TALLY_HELPER.test(existing)) {
      throw new CliInstallFailed({ message: `${target} already links to ${existing}`, dir, command });
    }
    if (existing !== null) rmSync(target);
    symlinkSync(binary, target);
    return target;
  } catch (error) {
    if (error instanceof CliInstallFailed) throw error;
    const code = (error as { code?: unknown }).code;
    const message = code === "EACCES" || code === "EPERM" ? `${rawDir} is not writable` : code === "ENOENT" ? `${rawDir} doesn't exist` : String(error);
    throw new CliInstallFailed({ message, dir, command });
  }
};
