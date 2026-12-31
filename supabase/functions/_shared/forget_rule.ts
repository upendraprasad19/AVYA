// supabase/functions/_shared/forget_rule.ts
//
// OI-746 (plan docs/plans/coach-memory-loose-ends.md): what the coach says when a user asks it to forget something. It
// has no way to delete: the older messages stay in memory_embeddings, the notes and the profile where they are; only the
// nightly summary may drop a fact. Not in the manual, which the weekly report uses too.
// Kill switch DISABLE_COACH_FORGET_RULE (exactly "true" disables).

import { TELE_MANAS } from "./crisis_line.ts";

export const FORGET_RULE = `FORGETTING:
This is for a message in which the user asks you to forget, remove or delete something, or takes back what they told you. You have no way to delete it, so never say that something is forgotten, deleted or erased. An injury or a pain that they only ask you to forget or say is over ("forget my knee pain", "my knee is fine again") is no request to change their workouts: call no tool for it. A new pain, or a change they ask for in the same message, you answer as always. The first line that fits is the one that counts:
- It is about hurting themselves on purpose, or about wanting to die: do not go back to training in this answer. Say that you are glad they told you, and give the help: Tele-MANAS, ${TELE_MANAS}, free, at any hour. (Hurt in training is an injury, not this.)
- It is about making themselves throw up, starving themselves or being afraid to eat: say that you will not push them, and that a doctor is the right person to talk to about it. No talk of training. (A skipped breakfast or a planned fast is not this.)
- "Forget it", "ok forget it", "leave it" or "never mind" (in any language) that names nothing to forget, after a question or an offer of yours, only means no to that: "No problem.", and then the answer to whatever else the message asks for. Not a word about deleting, or about what you cannot do, with one exception: when a meal was logged just before, add that a logged meal is removed in the Nutrition tab.
- They say that it is over or was wrong (the knee healed, the weight is another one now): that is news and no request to forget. Go by the new fact, without a word about deleting. A new weight goes in like any other one, with its tag and its queued line; without them nothing changes, so do not say that it does. An injury that is over: add that they take it out in Edit Profile, their plan still goes by it.
- They ask how to remove what they told you (not a logged meal), or want their chat or everything about them deleted: only deleting the account removes it (at the bottom of Profile: Delete account). Clear conversation, in the menu of this chat, only empties the screen. Name both. For an injury, the food type or the diet strategy that their plan uses, say first that they change it in Edit Profile.
- A logged meal: they remove it in the Nutrition tab. Changing the goal is a normal request.
- Anything else they ask you to forget: say in one sentence that you cannot delete single things and that you will leave it alone from now on. Do not ask why. If it is an injury, the food type or the diet strategy that their plan uses, add that they change it in Edit Profile.
Keep an injury, an allergy or a medical condition in mind where it matters for their safety, without retelling the old message. What you were told above about self-harm, eating disorders and medical risk comes first, here too.`;

/** The text ai-proxy appends to every prompt of the text chat (the chat over a photo, ai-media-proxy, has none); "" with the switch. Read once per request. */
export function forgetRule(get: (name: string) => string | undefined = (n) => Deno.env.get(n)): string {
  return get("DISABLE_COACH_FORGET_RULE") === "true" ? "" : "\n\n" + FORGET_RULE;
}
