# The calm Coach chat

Founder, 2026-12-31: "Coach chat window looks cluttered. See how WhatsApp does it"; words: "Log", Navy theme. Pictures: artifact NDCzapdaiEExNyFXVp9FnM (local copy in `docs/mockups/`, gitignored). Starts after part 1 (`leaving-the-service.md`).
Execution mode: inline, one unit per PR, each with its own ×2 review. Tier L, account and up. This file fixes the cut and what was found; each unit gets its detailed plan when it starts.
Another session (`web-update-bar`) edits `screens/ai_coach/screen.dart`: merge main before unit 1 and again before its PR.

| Unit | What | What makes it bigger than it looks |
|---|---|---|
| 1. Calm look | one-row header, new bubbles with the time in the corner, day labels, text 15, moving dots, one + menu, typing while a reply is on its way | `RichText` ignores the system text size today; `_dot` runs once and stops; Upgrade moves to the menu, so the warning at the last 2 to 3 messages must carry it (FC8 test); the measurement chip needs a place |
| 2. "Log it" | confirm cards become messages; one line after the tap | the SERVER writes "Queued. Tap APPLY to log it." and the app matches those sentences (`queued_line_settlement.dart`, parity tests): button words, server text and old stored replies must change together; the big plan previews stay sheets |
| 3. The coach speaks first | one opening a day and one after a workout, written by the app | must use Home's own rules for today, a missed day (`missed_question.dart`) and rest (rule 25), never a second copy; not stored as a chat turn |
| 4. Helpful or not | press and hold a reply | `was_helpful` exists live but in no app code; the write path and its RLS are to be checked |

Safety: an opening never speaks over an answer about pain, injury or crisis, and says nothing about food or weight to a user `reviewSafetyFlags` flags.
