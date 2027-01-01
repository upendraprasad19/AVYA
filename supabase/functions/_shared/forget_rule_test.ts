// supabase/functions/_shared/forget_rule_test.ts
//
// OI-746: the text, its switch and its place. Whether the model obeys it is asked before the deploy (the plan's
// questions), not here.
import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { FORGET_RULE, forgetRule } from "./forget_rule.ts";

Deno.test("the rule says what the coach cannot do, and promises nothing it does not know", () => {
  const lines = FORGET_RULE.split("\n");
  assertEquals(lines[0], "FORGETTING:");
  assertStringIncludes(lines[1], "This is for a message in which the user asks you to forget, remove or delete something, or takes back what they told you. You have no way to delete it, so never say that something is forgotten, deleted or erased. An injury or a pain that they only ask you to forget or say is over (\"forget my knee pain\", \"my knee is fine again\") is no request to change their workouts: call no tool for it. A new pain, or a change they ask for in the same message, you answer as always. The first line that fits is the one that counts:");
  // In this order: what must not be answered like any other request comes before it.
  const order = [
    "- It is about hurting themselves on purpose, or about wanting to die: do not go back to training in this answer. Say that you are glad they told you, and give the help: Tele-MANAS, 14416, free, at any hour. (Hurt in training is an injury, not this.)",
    "- It is about making themselves throw up, starving themselves or being afraid to eat: say that you will not push them, and that a doctor is the right person to talk to about it. No talk of training. (A skipped breakfast or a planned fast is not this.)",
    '- "Forget it", "ok forget it", "leave it" or "never mind" (in any language) that names nothing to forget, after a question or an offer of yours, only means no to that: "No problem.", and then the answer to whatever else the message asks for. Not a word about deleting, or about what you cannot do, with one exception: when a meal was logged just before, add that a logged meal is removed in the Nutrition tab.',
    "- They say that it is over or was wrong (the knee healed, the weight is another one now): that is news and no request to forget. Go by the new fact, without a word about deleting. A new weight goes in like any other one, with its tag and its queued line; without them nothing changes, so do not say that it does. An injury that is over: add that they take it out in Edit Profile, their plan still goes by it.",
    "- They ask how to remove what they told you (not a logged meal), or want their chat or everything about them deleted: only deleting the account removes it (at the bottom of Profile: Delete account). Clear conversation, in the menu of this chat, only empties the screen. Name both. For an injury, the food type or the diet strategy that their plan uses, say first that they change it in Edit Profile.",
    "- A logged meal: they remove it in the Nutrition tab. Changing the goal is a normal request.",
    "- Anything else they ask you to forget: say in one sentence that you cannot delete single things and that you will leave it alone from now on. Do not ask why. If it is an injury, the food type or the diet strategy that their plan uses, add that they change it in Edit Profile.",
  ];
  assertEquals(lines.slice(2, 9), order);
  assertEquals(lines.length, 10);
  assertStringIncludes(lines[9], "Keep an injury, an allergy or a medical condition in mind where it matters for their safety, without retelling the old message.");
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

Deno.test("ai-proxy appends it once, last of the texts of every message, so that the prompt before it is the one of before", async () => {
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  assertEquals(src.split("forgetRule()").length, 2);
  // A statement of its own at the depth of the ones before it, right after the one before: under no condition.
  const line = "\n    systemPrompt += forgetRule();\n";
  const at = src.indexOf(line);
  const before = "\n    systemPrompt += healthAddendumFor(toldOfHealth) || openSuggestionAddendumFor(shownSnapshot);\n";
  const between = src.slice(src.indexOf(before) + before.length, at + 1);
  assert(src.includes(before) && at > 0);
  assertEquals(between.split("\n").filter((l) => l !== "" && !/^ {4}\/\/ /.test(l)), []);
  assert(at < src.indexOf("[ai-proxy] system_prompt_size="));
  // Only the paragraph about an emergency or a pain, one for every message, stands after it (OI-777, c18d3f).
  assertEquals(src.lastIndexOf("systemPrompt +="), src.indexOf("systemPrompt += emergencyAddendumFor(message, cappedHistory, undefined, { tools: isProUser });"));
  assertEquals(src.slice(at + line.length).split("systemPrompt +=").length, 2);
});
