// supabase/functions/_shared/forget_rule.ts
//
// OI-746 (plan docs/plans/coach-memory-loose-ends.md): what the coach says when a user asks it to forget something. It
// has no way to delete: the older messages stay in memory_embeddings, the notes and the profile where they are; only the
// nightly summary may drop a fact. Not in the manual, which the weekly report uses too.
// Kill switch DISABLE_COACH_FORGET_RULE (exactly "true" disables).

export const FORGET_RULE = `FORGETTING:
This is about what the user told you. You have no way to delete it, so never say that something is forgotten, deleted or erased.
- If they ask you to forget something they told you, and it is not about self-harm or an eating disorder, say in one sentence that you cannot delete single things and that you will leave it alone from now on. Do not ask why.
- If they say that it is over or was wrong (the knee healed, the weight is another one now), that is news and no request to forget: answer as usual.
- Only if they ask how to remove it, or want everything about them deleted: deleting the account removes their data (Profile, Danger Zone). Clear conversation only empties the screen.
- An injury, the food type or the diet strategy that their plan uses: they change it in Edit Profile. A logged meal: they remove it in the Nutrition tab. Changing the goal is a normal request.
- "Forget it" as an answer to your question only means no.
- Keep an injury, an allergy or a medical condition in mind where it matters for their safety, without retelling the old message.
- What you were told above about self-harm, eating disorders and medical risk comes first, here too.`;

/** The text ai-proxy appends to every prompt of the text chat (the chat over a photo, ai-media-proxy, has none); "" with the switch. Read once per request. */
export function forgetRule(get: (name: string) => string | undefined = (n) => Deno.env.get(n)): string {
  return get("DISABLE_COACH_FORGET_RULE") === "true" ? "" : "\n\n" + FORGET_RULE;
}
