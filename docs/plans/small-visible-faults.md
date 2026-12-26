# Five small faults a new user sees (OI-352, 381, 421, 427, 758)

Execution mode: inline. Blast radius: platform (two texts in `supabase/functions/_shared`; the sign-in provider is account). No migration, nothing in the plan engine. The server's two texts go live with a deploy of `ai-proxy`, `pr-detection`, `i-see-you-callout` and `evaluate-rank-promotions`, on the founder's go; until then the server says "1 reps" and "1 weeks" as today.

The founder, 2026-12-26: before the next app build only what a user notices; the choice is left to the session.

| OI | What the user sees | Change |
|---|---|---|
| 381 | "1 sets", "1 exercises", "NEXT IN 1 DAYS", "1 weeks to complete Phase 1" | `countLabel(n, word)` writes a number with its word. A stored text "1" counts as one, a range "8-12" as many. 27 files use it. Fractions ("3/9 sets logged") stay. The server says the same: a record of one is "1 rep" (`formatPrValue`, the twin of the app's `formattedValue`, one fixture for both) and the first promotion "held the line 1 week" (`ceremony_text.ts`). In the last week of phase 1 the line reads "Last week of Phase 1" instead of "0 weeks to complete Phase 1" |
| 352 | "0kg" for every planned lift, with the one-LOG card switched off | The meta line of a running exercise has no weight, with the switch on or off: the plan holds none, and LAST and TRY say the real ones |
| 427 | A Clean Eater badge ("Log meals every day for a week") nobody can earn | A meal on seven IST days in a row, now or at any time before. The days are those with a dot in the meal calendar (`mealDaysOf`), so a day logged later counts. Read only while the badge is open. Found on the way: Coach's Pet ("Send your first message to AI Coach") was given to everybody at the sign-up, whose commitment lies in the coach's box; it asks for a message of the user now. The streak tiles say "Stay on your plan for N weeks", which is what they count (`current_streak_weeks` only grows). `checkAll` never throws into the meal, weight or workout that was just saved |
| 421 | Google signs in with the last account without asking | `prompt=select_account` |
| 758 | "Letters only" for a name in Hindi letters | Letters and signs of every script, spaces, `.`, `-`, apostrophes, a letter first; no digit, no emoji; any apostrophe is stored as `'`, a hard space as a space, and the unseen marks for the writing direction are left out; 2 to 40 characters as a person counts them. The initial on Home is the first letter with its signs |

## Who else reads these

- The meta line: only the running workout's card, in two layouts.
- `focus_text` and the day card's subtitle hold "4 exercises"; nothing parses them.
- `unlockedBadges` is on the phone only (no cloud copy), as for every badge.
- `full_name`: Home's greeting and initial, Profile, Edit Profile (which never had the Latin rule), the coach's greeting, the pushes. DM Sans has no Indian letters; the system's font steps in, as for own exercises and foods with Hindi names.

## Tests

`count_label_one_or_many` (the rule, what the screens say, a scan of `lib/` for sets, reps and exercises, a count of the places with other words), `badge_every_tile_can_be_earned` (one rule per badge; seven days, six, a gap, over a month's end; real rows), `sign_up_name_rule` (twelve names, digits, emoji, length), the Google launch, the card, the week label.

Breaks to run: the plural for one; the scan's words; seven days to six; the gap; the badge's rule taken out; letters back to Latin; the length in code units; the prompt taken out; the weight back on the line; week 4 back to the countdown.
