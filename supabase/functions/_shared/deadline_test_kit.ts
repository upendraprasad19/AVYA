// Test kit for the scale 2c deadline tests: a fake model that answers, hangs or
// stalls in its body, honours the abort signal, and records every call.
import type { FakeTime } from "https://deno.land/std@0.224.0/testing/time.ts";

export type Behaviour =
  | { after: number; status?: number; body?: unknown; text?: string }
  | "hang"
  | "stall_body";

export interface CallRecord {
  startMs: number;
  /** How long the caller let it run; null = it answered. */
  cutAfterMs: number | null;
  forced: boolean;
  // deno-lint-ignore no-explicit-any
  sent: any;
}

export const textReply = (text: string) => ({
  candidates: [{ content: { parts: [{ text }] } }],
  usageMetadata: { totalTokenCount: 1 },
});
export const callReply = (name: string, args: Record<string, unknown>) => ({
  candidates: [{ content: { parts: [{ functionCall: { name, args }, thoughtSignature: "s" }] } }],
  usageMetadata: { totalTokenCount: 1 },
});

/** The last behaviour repeats. */
export function fakeModel(plan: Behaviour[]): { calls: CallRecord[]; restore: () => void } {
  const original = globalThis.fetch;
  const calls: CallRecord[] = [];
  globalThis.fetch = ((_url: unknown, init: RequestInit) => {
    const b = plan[Math.min(calls.length, plan.length - 1)];
    const sent = JSON.parse(init.body as string);
    const rec: CallRecord = {
      startMs: Date.now(),
      cutAfterMs: null,
      forced: sent.toolConfig?.functionCallingConfig?.mode === "ANY",
      sent,
    };
    calls.push(rec);
    const cut = <T>() =>
      new Promise<T>((_, reject) =>
        init.signal!.addEventListener("abort", () => {
          rec.cutAfterMs = Date.now() - rec.startMs;
          reject(new DOMException("aborted", "AbortError"));
        })
      );
    if (b === "hang") return cut<Response>();
    if (b === "stall_body") {
      return Promise.resolve(
        { ok: true, status: 200, json: () => cut<unknown>(), text: () => cut<string>() } as unknown as Response,
      );
    }
    const status = b.status ?? 200;
    const res = {
      ok: status < 400,
      status,
      text: () => Promise.resolve(b.text ?? "err"),
      json: () => Promise.resolve(b.body ?? {}),
    } as unknown as Response;
    return Promise.race([
      new Promise<Response>((r) => setTimeout(() => r(res), b.after)),
      cut<Response>(),
    ]);
  }) as typeof fetch;
  return { calls, restore: () => (globalThis.fetch = original) };
}

/** Runs the fake clock until `p` settles. Throws when nothing is left to wait for. */
export async function drive<T>(time: FakeTime, p: Promise<T>): Promise<T> {
  let done = false;
  const q = p.finally(() => (done = true));
  q.catch(() => {});
  for (let idle = 0; !done;) {
    await time.runMicrotasks();
    if (done) break;
    idle = (await time.nextAsync()) ? 0 : idle + 1;
    if (idle > 50) throw new Error("drive: the promise never settles");
  }
  return await q;
}
