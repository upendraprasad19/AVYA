// AS6e-1a: the requests the app builds (test/profile/progress_review_findings_test.dart holds it to the same file) go
// through the real parser whole, and the review says what the file says.
//   ~/.deno/bin/deno test --no-check --allow-all --node-modules-dir=none supabase/functions/progress-review/requests_test.ts
import { assert, assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { composeReview } from "./compose.ts";
import { CATALOGUE, parseRequest } from "./contract.ts";

const FILE = new URL("../_shared/testdata/progress_review_requests.json", import.meta.url);
interface Row {
  name: string;
  request: { findings: { code: string }[]; safety_flags: string[] };
  wins: string[];
  watchouts: string[];
  notes: string[];
}
const { today, requests } = JSON.parse(await Deno.readTextFile(FILE)) as { today: string; requests: Row[] };

for (const r of requests) {
  Deno.test(`request: ${r.name}`, () => {
    const parsed = parseRequest(r.request, today);
    assert(parsed.ok);
    // One finding left out, and the review is not stored.
    assertEquals(parsed.dropped, { bad_value: 0, same_group: 0, too_many_lifts: 0 });
    assertEquals(parsed.findings as unknown[], r.request.findings);
    const review = composeReview(parsed.findings, { reduced: parsed.flags.length > 0 });
    assert(review);
    const codes = (list: { finding_id: string }[]) => list.map((l) => review.findings.find((f) => f.id === l.finding_id)!.code);
    assertEquals([codes(review.wins), codes(review.watchouts), codes(review.notes)], [r.wins, r.watchouts, r.notes]);
  });
}

Deno.test("the app has a user for every code", () => {
  const used = new Set(requests.flatMap((r) => r.request.findings.map((f) => f.code)));
  assertEquals([...used].sort(), Object.keys(CATALOGUE).sort());
});
