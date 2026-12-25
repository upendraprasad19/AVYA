// supabase/functions/_shared/forget_rule_test.ts
//
// OI-746: the text, its switch and its place. Whether the model obeys it is asked before the deploy (the plan's
// questions), not here.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { FORGET_RULE, forgetRule } from "./forget_rule.ts";

Deno.test("the rule says what the coach cannot do, and promises nothing it does not know", () => {
  for (
    const line of [
      "This is about what the user told you. You have no way to delete it, so never say that something is forgotten, deleted or erased.",
      "- If they ask you to forget something they told you, and it is not about self-harm or an eating disorder, say in one sentence that you cannot delete single things and that you will leave it alone from now on. Do not ask why.",
      "- If they say that it is over or was wrong (the knee healed, the weight is another one now), that is news and no request to forget: answer as usual.",
      "Only if they ask how to remove it, or want everything about them deleted: deleting the account removes their data (Profile, Danger Zone). Clear conversation only empties the screen.",
      "An injury, the food type or the diet strategy that their plan uses: they change it in Edit Profile.",
      "A logged meal: they remove it in the Nutrition tab. Changing the goal is a normal request.",
      '"Forget it" as an answer to your question only means no.',
      "Keep an injury, an allergy or a medical condition in mind where it matters for their safety, without retelling the old message.",
    ]
  ) assert(FORGET_RULE.includes(line), line);
  // The last text the model reads must not push out the crisis lines of the manual.
  assert(FORGET_RULE.endsWith("What you were told above about self-harm, eating disorders and medical risk comes first, here too."));
  // The nightly summary may or may not drop it: nobody is promised that.
  assertEquals(/summar|memory|night/i.test(FORGET_RULE), false);
});

Deno.test("the switch: exactly \"true\" takes the whole text away", () => {
  const with_ = (v?: string) => forgetRule((n) => n === "DISABLE_COACH_FORGET_RULE" ? v : undefined);
  assertEquals(with_("true"), "");
  for (const v of [undefined, "", "false", "TRUE", "1"]) assertEquals(with_(v), "\n\n" + FORGET_RULE);
});

Deno.test("ai-proxy appends it once, last of all texts, so that the prompt before it is the one of before", async () => {
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  assertEquals(src.split("forgetRule()").length, 2);
  // A statement of its own at the depth of the ones before it, right after the one before: under no condition.
  const line = "\n    systemPrompt += forgetRule();\n";
  const at = src.indexOf(line);
  const before = "\n    systemPrompt += openSuggestionAddendumFor(shownSnapshot);\n";
  const between = src.slice(src.indexOf(before) + before.length, at + 1);
  assert(src.includes(before) && at > 0);
  assertEquals(between.split("\n").filter((l) => l !== "" && !/^ {4}\/\/ /.test(l)), []);
  assert(at < src.indexOf("[ai-proxy] system_prompt_size="));
  assertEquals(src.lastIndexOf("systemPrompt +="), at + 5);
});
