# Invite message with a bold code, and code fields that accept the whole message (OI-686)

Status: BUILT 2026-12-13 (uncommitted). Three review rounds; round 3 converged (section 7). Tier M (touches `lib/features/onboarding` and
`lib/features/auth` UI, so not S). Execution mode (§4.12.7): inline, worktree
`referral-universal-link`, one PR. Client only: no migration, no Edge Function, no deploy.
Founder decisions 2026-12-13: bold code on its own line; the message says it can be pasted
whole; the fields look as they do now; the code is not shortened; the link stays the Play
listing; the universal link is OI-682 (parked until the iOS launch).

## 1. Facts (read 2026-12-13)

| Fact | Where |
|---|---|
| Share text writer; the Play literal lives in the sheet | `lib/features/profile/screens/invite_friends_sheet.dart:162-172` |
| `referral_share_play_id_test.dart` source-reads the sheet for the Play id | `test/contracts/referral_share_play_id_test.dart` |
| Welcome field: filter `[A-Z0-9\-]` + limit 13, `onChanged` writes the stash | `lib/features/onboarding/screens/welcome_screen.dart:264-303` |
| Apply sheet field: filter `[A-Z0-9-]` + limit 13; `_format` `^AVYA-[A-Z0-9]{8}$` | `lib/features/profile/screens/apply_referral_sheet.dart:34, 123-129` |
| Sign-up field: `maxLength: 20`, no filter, value goes to auth metadata | `lib/features/auth/screens/sign_in_screen.dart:1010-1018, 1109` |
| Invite sheet's own GOT A CODE field: `maxLength: 20`; `_applyCode` trims + uppercases | `invite_friends_sheet.dart:122-124, 381-387` |
| Server format check, the only judge | `supabase/functions/redeem-referral/index.ts` `CODE_FORMAT` |
| Stash is memory only | `lib/features/auth/providers/referral_code_stash_provider.dart:15-21` |

A pasted message today: the two filtered fields keep its first 13 capital letters, digits
and hyphens (garbage); the two `maxLength: 20` fields keep its first 20 characters.

## 2. Design

### 2.1 One pure rule
New file `lib/core/utils/referral_code_input.dart`:
- `String? extractReferralCode(String text)`: scans every match of `AVYA-[A-Z0-9]{8}`
  (case-insensitive, NO lookbehind or lookahead in the pattern: Safari before 16.4 throws on
  lookbehind) and returns, uppercased, the FIRST match whose neighbour characters (checked in
  code) are not a letter or digit; null when none. (`*AVYA-6Z9LLH15*`, a code in backticks or
  before punctuation, and a whole message all give the code; the word "AVYA" in the
  message's first line is not followed by `-` + 8, so it never matches; a 9-character tail
  or `XAVYA-...` gives null.)
- `class ReferralCodeInputFormatter extends TextInputFormatter`, `formatEditUpdate(old, new)`.
  The rule: **only text that was just INSERTED is ever reduced to a code.** Nothing is
  extracted from text the field already held (round 2: a whole-text fallback swallowed a
  space typed after a code and wiped other text on a backspace or a composing commit).
  1. `new.text == old.text` (selection move, composing commit): return `new`. Load-bearing
     since (i): with a code SELECTED and the same text, reading (i) is the selected code
     and the text beside it would be wiped (found by mutating this line: nothing reddened
     until that case was added to the table).
  2. Up to three candidate insertions, each a valid reading of the same edit
     (`old = P + removed + S`, `new = P + inserted + S`), from the pure
     `referralInsertedCandidates`: (i) the reading the OLD SELECTION states (prefix = its
     start, suffix = what follows its end), used only when it is consistent with the two
     texts, so a wrong or missing selection (a test's `enterText`, a platform that reports
     none) is ignored; (ii) longest common prefix first, then the longest common suffix of
     what is left; (iii) suffix first, then prefix. (ii) alone reads `AVYA-ABCDEFGH` pasted
     in front of `AVYA-6Z9LLH15` as the insertion `ABCDEFGHAVYA-`; (iii) reads it right.
     (i) was added after round 3 (its finding 2): select all + paste of the same code in
     lower case, or a paste over part of an old code, shares characters with both sides and
     only the selection says what was replaced.
  3. `code` = the first candidate that holds a code; the candidate's own edges
     count as boundaries. Null: return `new` untouched.
  4. Else return `TextEditingValue(text: code, selection: TextSelection.collapsed(offset:
     code.length), composing: TextRange.empty)`: the field holds exactly the code.
  Consequences, each a row of the table test: a pasted message becomes the code, into an
  empty field, after other text, over a selection, or before / inside / after an old code
  (the new one wins); "A" + a pasted bare code gives the code; typing a code by hand, upper
  or lower case, passes through at every step including the last (the insertion is one
  character), so hand typing is exactly as today on all four fields; a space, a letter or a
  backspace after a full code passes through; a paste with no code passes through to the
  field's own filter and limit. The one case where hand entry differs from today: text set
  in ONE step that is itself a code in lower case (autofill, a test's `enterText`) is shown
  uppercased. Step 4 always clears composing, so no invalid composing range is returned.

### 2.2 The four fields
`ReferralCodeInputFormatter()` is added as the FIRST entry of `inputFormatters` on each
field (Flutter appends the `maxLength` limiter after the widget's own formatters, so the
extraction sees the full paste). Nothing else about the fields changes: same look, same
hint, same filters and limits after it. The Welcome field's `onChanged` then stashes the
extracted code, the sign-up field carries it to metadata, both apply paths send it to
`ReferralRepository.redeem`. No new call to the server and no new apply path.

### 2.3 The message
A top-level pure function `referralInviteMessage({required String code, required String link})`
in `invite_friends_sheet.dart`, called by `_share` with the sheet's existing Play literal.
The text stays IN THE SHEET FILE on purpose: `server_constants_parity_test.dart` pins that
file at two "7 days" hits (`kRefScanFiles`, line 1243) and mutates the exact substring
`within 7 days → 7 days of PRO` there (line 1057), and `referral_share_play_id_test.dart`
reads the Play literal there. The new text keeps that substring and both hits, so neither
pin moves; `referral_copy.dart` is not touched (its `purchase_literal_inventory_test` count stays 4).

```
🎯 Try AVYA — premium fitness coaching with an AI coach who actually knows you.

Your invite code:
*AVYA-6Z9LLH15*

Sign up and enter it within 7 days → 7 days of PRO, free.
Tip: copy this whole message and paste it into the code box in the app.

📲 <Play link>
```
The asterisks are WhatsApp bold; other apps show them literally, which the extraction
tolerates. This is the final text: the first line and the 7-day sentence are today's shipped
wording, the code line and the tip are the founder's request of 2026-12-13 (shown to the
founder in the build report; a wording change is a one-line edit). The sentence
`within 7 days → 7 days of PRO` stays in ONE string literal on one source line (the parity
test's scanner works per literal). The function is placed at the END of the file, after
the classes, so the SoT registry's cited range for this file (lines 88-120) does not move.

### 2.4 The Welcome stash on web: checked, not a bug, nothing built
The draft suspected that a code typed on Welcome is lost when a web Google sign-in reloads
the page. Read from the code, a typed code cannot be lost that way: Welcome is the `/onboarding` route
(`app_router.dart:226-231`) and `_authRedirect` sends every signed-out user to `/sign-in`
first (`app_router.dart:800-803`), so Welcome is shown only AFTER sign-in; the Google
redirect has already happened; the code is typed and read by `completeOnboarding`
(`onboarding_provider.dart:702-712`) in the same page load. A Google sign-up never sees the
sign-up form's code field (it belongs to the email password step) and gets the Welcome
field instead. Only a manual browser reload in the middle of onboarding drops a typed
code, and the user then types or pastes it again. No persistence is added (a device-level
copy would also hand one person's code to the next account on the device).

## 3. Security
Client-side text handling only. The server's checks are unchanged and remain the only
gate. The extracted code is never logged. No secret, no new network call.

## 4. Tests (each new one mutated once, §4.4 rule 21)
- `test/core/referral_code_input_test.dart`: table for `extractReferralCode` (bare code,
  lower case, `*`, `_`, backticks, trailing punctuation and newline, the full message from
  `referralInviteMessage`, two codes = first, 7 and 9 characters = null, `XAVYA-...` = null,
  empty) and for the formatter with explicit old and new values (typed character by
  character, upper and lower case, every step untouched; paste of the message into an empty
  field; after other text; over a selection; a new code pasted BEFORE, INSIDE and AFTER an
  old code (`AVYA-ABCDEFGH` at caret 0 of `AVYA-6Z9LLH15` = the new code); "A" + pasted bare
  code; a space, `-`, newline and a letter typed after a full code = untouched;
  `AVYA-6Z9LLH15 ab` then backspace = untouched; `old.text == new.text` with a changed
  composing range = untouched; paste with no code = untouched; a one-step lower-case code =
  uppercased; the returned selection and empty composing).
- Widget tests through the real fields (apply sheet by `apply-referral-input`, Welcome,
  invite sheet, sign-up): `enterText(message)` leaves exactly the code (red today: the
  filtered fields give 13 characters of garbage, the others the first 20 characters), and
  `enterText(oldText + message)` for the insert case. `enterText` runs `inputFormatters`
  (`EditableTextState.updateEditingValue` -> `_formatAndSetValue`).
- `test/contracts/referral_invite_message_test.dart`: the message has `*<code>*` on a line
  of its own, the paste tip and the link, and `extractReferralCode(message) == code` for a
  generated set of codes (writer-to-reader pin of message and fields).
- Existing test repointed, not loosened: `referral_unit_c_surfaces_test.dart:284-286` enters
  `'avya-abc12345'` and expects that text; the field now shows `AVYA-ABC12345`, so the
  expectation becomes the uppercase text (what `_applyCode` already sent). The same file's
  `apply()` helper (line 230) enters the same text and asserts nothing about the field: it
  stays green and is NOT changed.
- Re-run unchanged: `server_constants_parity_test`, `referral_share_play_id_test`,
  `referral_unit_c_lifecycle_and_pins_test`, `referral_redeem_success_contract_test`,
  `referral_repository_only_test`, `purchase_literal_inventory_test`,
  `welcome_screen_short_viewport_test`, `invite_friends_sheet_issue_failure_test`,
  `referral_signup_metadata_behavioral_test`.

## 5. Rollout
No switch: input handling on four text fields and one message text; hand typing of an
uppercase code is unchanged and pinned. Reaches users with the next web deploy (merge to
`main`) and the next APK (founder builds). Device check owed by the founder: share from
Profile to WhatsApp (confirm the long-press copy and the bold), paste the whole message on
a second account into each of the four fields, apply. Not verifiable here: Gboard / Samsung
keyboard suggestion behaviour on a real phone, and whether WhatsApp's copy keeps the `*`.

## 6. Process
Commit type `feat(referral): ...` with `closes-oi: OI-686` (a new capability, not a defect
fix, so no diagnose-doc; if review reclassifies it, the slim diagnose-doc is written). One
plan-review record for the branch, `docs/plan-reviews/referral-universal-link.md`, covering
THIS plan only (the parked `referral-universal-link.md` plan is documentation on the branch
and builds nothing). Blast radius is measured on the real diff by
`blast_radius_from_diff.dart` with positional paths; at `account` or above the B-pass
(`/code-review`) runs before the merge, self-initiated. Gate loop + whole-project analyze +
PR CI (`land_pr.sh --ci-only`) before any code review. No commit or push to `main`; the
merge and the web deploy that follows it need the founder's go.

## 7. Reviews
Round 1 (12 findings, all verified before folding): the parity-test and surfaces-test pins,
the growth threshold, 2.4's false premise (removed), the device-level stash leak (not
built), composing, the Safari lookbehind, the test list. Round 2 (not converged, 7
findings): the whole-text fallback (removed), the prefix-first diff missing a code pasted
in front of a code (two candidates), the unlisted `apply()` helper, the missing process
section (6), the copy line (final text stated), the registry range (function at the end of
the file), "cannot happen" reworded.
Round 3 (converged; 2 P2, 2 nits): the registry range moves by one line with the new import
(re-cited 89-121); a paste over a selection that shares characters with its neighbours
stayed untouched (reading (i) above, built and pinned); two codes side by side and
self-similar codes (not reachable inside 13 / 20 characters, not built).
B-pass (`docs/reviews/ca63d9465-review.md`, 3 P3, no code change): the doc wording now says a
paste that holds a code replaces the whole field text; `_submit` and three sign-in registry
cites re-cited from their anchors; an undo that a platform reports as one replacement of a
hand-typed code plus extra characters is reduced to the code (accepted, not built against).

## 8. Built (2026-12-13)
`lib/core/utils/referral_code_input.dart` (new); the formatter first on the four fields;
`referralInviteMessage` at the end of `invite_friends_sheet.dart`, `_share` calls it;
registry range re-cited. Tests: `test/core/referral_code_input_test.dart`,
`test/contracts/referral_invite_message_test.dart`, a four-field group and one repointed
assertion in `test/contracts/referral_unit_c_surfaces_test.dart`.
**Mutations (rule 21), 12 applied (each confirmed by an exact-match count of 1), 12 red:**
formatter removed from the apply sheet / Welcome / sign-up (1 red each) / invite sheet (2);
suffix-first reading removed (2); old-selection reading removed (2); prefix-first reading
removed (1); boundary check removed (4); a whole-text fallback added (4); the same-text
early return removed (0 at first: the table lacked the selected-code case; 1 after it was
added); asterisks dropped from the message (1); the code glued to a letter in the message (7).
Re-run green: every test file that names one of the four screens (393 tests),
`server_constants_parity_test`, `purchase_literal_inventory_test`. Whole-project analyze: no
warning, no error. PR 512 CI green on `ca63d9465`; B-pass done. Owed: founder device check.
