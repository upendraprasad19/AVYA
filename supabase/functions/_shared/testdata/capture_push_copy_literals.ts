// Re-records `push_copy_literals.json`, the golden of every line of text (a comment-free line holding a quote or backtick) of the streak and morning push
// message files (rule 25, OI-607; `_shared/push_copy_claims_test.ts` test (c)). Run it only after READING the new
// or changed sentence: a push states only this user's own stored fact, never a statistic about other people.
//   cd supabase/functions && deno run --node-modules-dir=none --allow-read --allow-write _shared/testdata/capture_push_copy_literals.ts
import { copyLinesOf, PUSH_COPY_FILES } from "../push_copy_claims_test.ts";

const files: Record<string, string[]> = {};
for (const path of PUSH_COPY_FILES) files[path.replace("../", "")] = await copyLinesOf(path);
const out = {
  _comment: "Golden of every line of text in the two push message files. Re-record with capture_push_copy_literals.ts after reading the change.",
  files,
};
await Deno.writeTextFile(new URL("./push_copy_literals.json", import.meta.url), JSON.stringify(out, null, 2) + "\n");
console.log(Object.entries(files).map(([k, v]) => `${k}: ${v.length}`).join(", "));
