// supabase/functions/restore-user-snapshot/restore_bundle.ts
//
// Scale phase 4a-1 (docs/plans/scale4-startup-sync.md): the whole bundle in ONE database statement,
// `public.restore_bundle()`, instead of the ~60 requests of restore_reads.ts (13 to 48 s live, 2026-12-23).
//
// It is called with the CALLER'S token, never the service role: the function takes no user id, runs with the caller's
// rights, and row security decides what it sees. (The token is the bearer; the key is the anon key: rule e8a1c3.)
//
// Three answers:
//   bundle  the rows, as the bytes the database sent. Not parsed: 2 to 8 MB would cost several times that in memory.
//           The app checks every key (`SyncService.validatedSnapshotTables`), CI compares the content with the reads
//           (scripts/ci/restore_bundle_check.py).
//   reads   there is no usable function (missing, refused, broken by a later migration, too much data, switched off), or
//           one statement took longer than it may (57014: 20 s by its own setting, ADR-0017): the caller runs
//           restore_reads.ts, as before. In a real overload that costs little: at most three reads run at once and the
//           first failure ends them. A 500 here would lock a user with much data out of every reload.
//   busy    the DATABASE is in trouble (no connection, no resources, no answer): 60 more requests would make it worse. The caller
//           answers 500, which the app does not send again; it keeps its saved copy and says so
//           (`endsRestoreWithoutFanout`).
//
// Switch without a deploy: the secret RESTORE_BUNDLE, exactly `off`.

export type BundleAnswer =
  | { kind: "bundle"; tables: Uint8Array }
  | { kind: "reads"; reason: string }
  | { kind: "busy"; reason: string };

/** Longer than the API's wait for a free connection (10 s) and the function's own limit in the database (20 s) together, so this only ends a call that hangs. */
export const BUNDLE_TIMEOUT_MS = 31_000;

/** An answer shorter than this is not a bundle: the 31 keys alone are longer. */
export const SHORTEST_BUNDLE = 400;

const BUSY_STATUS = new Set([502, 503, 504, 520, 521, 522, 523, 524]);

/** 53xxx no resources, 57xxx stopped, PGRST00x no connection. Not 57014, the time limit of ONE statement. PURE. */
export function isDatabaseTrouble(status: number, code: string): boolean {
  if (code === "57014") return false;
  return BUSY_STATUS.has(status) || /^(53|57|PGRST00)/.test(code);
}

export async function askForBundle(o: {
  url: string;
  anonKey: string | undefined;
  token: string;
  lever: string | undefined;
  fetchFn?: typeof fetch;
  timeoutMs?: number;
}): Promise<BundleAnswer> {
  if (o.lever === "off") return { kind: "reads", reason: "switched_off" };
  if (!o.anonKey) return { kind: "reads", reason: "no_key" };
  try {
    const res = await (o.fetchFn ?? fetch)(`${o.url}/rest/v1/rpc/restore_bundle`, {
      method: "POST",
      headers: {
        "apikey": o.anonKey,
        "Authorization": `Bearer ${o.token}`,
        "Content-Type": "application/json",
      },
      body: "{}",
      signal: AbortSignal.timeout(o.timeoutMs ?? BUNDLE_TIMEOUT_MS),
    });
    const bytes = new Uint8Array(await res.arrayBuffer());
    if (res.status !== 200) {
      const code = errorCode(bytes);
      const reason = `status_${res.status}${code ? `_${code}` : ""}`;
      return { kind: isDatabaseTrouble(res.status, code) ? "busy" : "reads", reason };
    }
    if (bytes.length < SHORTEST_BUNDLE) {
      const tooLarge = new TextDecoder().decode(bytes).includes('"too_large"');
      return { kind: "reads", reason: tooLarge ? "too_large" : "not_a_bundle" };
    }
    if (bytes[0] !== 0x7b || bytes[bytes.length - 1] !== 0x7d) return { kind: "reads", reason: "not_a_bundle" };
    return { kind: "bundle", tables: bytes };
  } catch (e) {
    // The time limit above, or no connection at all.
    return { kind: "busy", reason: e instanceof Error ? e.name : "unknown" };
  }
}

/** The error code of a PostgREST answer, or "". Only a code-shaped value: it goes into the log. */
function errorCode(bytes: Uint8Array): string {
  if (bytes.length > 4096) return "";
  try {
    const code = JSON.parse(new TextDecoder().decode(bytes))?.code;
    return typeof code === "string" && /^[A-Z0-9]{5,10}$/.test(code) ? code : "";
  } catch {
    return "";
  }
}

/** The response body around the rows: the same three keys as the reads path. */
export function bundleBody(schemaVersion: number, generatedAt: string, tables: Uint8Array): Blob {
  const head = `{"schema_version":${schemaVersion},"generated_at":${JSON.stringify(generatedAt)},"tables":`;
  return new Blob([head, tables as BlobPart, "}"]);
}
