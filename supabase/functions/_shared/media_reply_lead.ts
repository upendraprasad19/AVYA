// OI-538 Landing 3d-v: the first sentences of ai-media-proxy's system prompt.
// Founder observation 1 (2026-09-18): a reply to a photo ran long. The
// 60-word rule was written into captainPrompt("chat")'s suffix, which photo
// turns never read (ai-media-proxy does not use the manual); it is applied
// here, where photo and video replies are made. The whole persona pair is
// replaced, so no "detailed analysis" demand is left beside the cap; the
// IMAGE ANALYSIS bullets after it stay the list of what to look at.
// OFF (DISABLE_COACH_CHAT_SUFFIX exactly "true", read once per request in
// ai-media-proxy): MEDIA_REPLY_LEAD_OLD in parity_text_legacy.ts, the bytes
// before 3d-v (golden testdata/captain_prompt_chat_pre_3d_v.json).

import { MEDIA_REPLY_LEAD_OLD } from "./parity_text_legacy.ts";

export const MEDIA_REPLY_LEAD_NEW =
  "You are ICANBEFITTER PRO AI Coach for young professionals in India. Reply in 60 words or fewer, then at most ONE " +
  "question: lead with the one or two things that matter most in the photo or video (for a meal, calories and " +
  "protein; for form or physique, the main correction). Use metric units (kg, cm). Reference Indian foods and " +
  "cultural context when relevant.";

/** `on` true = the 60-word lead; false = the persona pair before 3d-v. */
export function mediaReplyLead(on: boolean): string {
  return on ? MEDIA_REPLY_LEAD_NEW : MEDIA_REPLY_LEAD_OLD;
}
