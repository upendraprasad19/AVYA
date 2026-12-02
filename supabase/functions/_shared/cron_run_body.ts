/**
 * The body of a cron-run request (OI-538 Landing 4a hermes fold H-4): `{"dry_run": true}` asks for a dry run; an
 * empty body or `{}` (the repo's cron bodies, migrations 031 / 061) is a real run, and so is `{"dry_run": false}`.
 * Anything else is REFUSED rather than read as a real run, so a mistyped dry run (`{"dry_run": "true"}`,
 * `{"dryrun": true}`) never sends pushes: a body that is not JSON, JSON that is not an object (an array, a string,
 * null), an object whose `dry_run` is not a boolean, or an object with any key other than `dry_run`. The caller
 * answers 400 and ends its cron row `failed`, which pages (migration 139): intended, only a person sends a body other
 * than `{}`; the live `cron.job` bodies are read before the deploy.
 */

export type CronRunBody =
  | { ok: true; dryRun: boolean; keys: string }
  | { ok: false; keys: string };

/** The top-level key names, for a log line: at most 10, each cut to 32 characters of `[A-Za-z0-9_]`. */
function keyList(v: unknown): string {
  if (v === null || typeof v !== "object" || Array.isArray(v)) return "<none>";
  const ks = Object.keys(v).slice(0, 10).map((k) => k.replace(/[^A-Za-z0-9_]/g, "?").slice(0, 32));
  return ks.length === 0 ? "<none>" : ks.join(",");
}

export function parseCronRunBody(text: string): CronRunBody {
  if (text.trim() === "") return { ok: true, dryRun: false, keys: "<none>" };
  let body: unknown;
  try {
    body = JSON.parse(text);
  } catch {
    return { ok: false, keys: "<unparseable>" };
  }
  const keys = keyList(body);
  if (body === null || typeof body !== "object" || Array.isArray(body)) return { ok: false, keys };
  const o = body as Record<string, unknown>;
  if (Object.keys(o).some((k) => k !== "dry_run")) return { ok: false, keys };
  if (Object.hasOwn(o, "dry_run") && typeof o.dry_run !== "boolean") return { ok: false, keys };
  return { ok: true, dryRun: o.dry_run === true, keys };
}

/** Reads the request body once; a read that throws is refused. */
export async function readCronRunBody(req: Request): Promise<CronRunBody> {
  try {
    return parseCronRunBody(await req.text());
  } catch {
    return { ok: false, keys: "<unreadable>" };
  }
}
