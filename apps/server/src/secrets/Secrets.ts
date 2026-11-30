/**
 * Where API keys live: the OS secret store through `Bun.secrets` (macOS Keychain, Windows
 * Credential Manager, Linux Secret Service). Only the engine reads or writes keys.
 *
 * The service name is the channel's bundle id plus `.engine`, separate from the items v0.5's Swift
 * app wrote, so the engine never touches items another binary owns (that would prompt).
 */
export interface SecretStore {
  get(account: string): Promise<string | null>;
  set(account: string, key: string): Promise<void>;
  delete(account: string): Promise<void>;
}

export class SecretStoreFailure extends Error {
  override readonly name = "SecretStoreFailure";
}

const wrap = async <A>(what: string, run: () => Promise<A>): Promise<A> => {
  try {
    return await run();
  } catch (error) {
    throw new SecretStoreFailure(`${what}: ${error instanceof Error ? error.message : String(error)}`);
  }
};

/** What a key is overwritten with when its item can't be deleted (Bun treats an empty value as a delete). Reads see "no key". */
const TOMBSTONE = "tally:deleted";

/**
 * macOS lets a newer signed build of the engine read and update an item an older build created,
 * but not delete it (errSecInvalidOwnerEdit, -25244). So a failed delete overwrites the key with a
 * tombstone instead: the secret is gone either way, and reads see "no key".
 */
export const osSecrets = (service: string): SecretStore => ({
  get: (name) => wrap("read", async () => {
    const value = await Bun.secrets.get({ service, name });
    return value === null || value === TOMBSTONE ? null : value;
  }),
  set: (name, value) => wrap("write", () => Bun.secrets.set({ service, name, value })),
  delete: (name) =>
    wrap("delete", async () => {
      try {
        await Bun.secrets.delete({ service, name });
      } catch {
        await Bun.secrets.set({ service, name, value: TOMBSTONE });
      }
    }),
});

/** In-memory store for tests and for `--memory-secrets` dev runs. */
export const memorySecrets = (seed: Record<string, string> = {}): SecretStore & { readonly items: Map<string, string> } => {
  const items = new Map(Object.entries(seed));
  return {
    items,
    get: async (name) => items.get(name) ?? null,
    set: async (name, value) => void items.set(name, value),
    delete: async (name) => void items.delete(name),
  };
};
