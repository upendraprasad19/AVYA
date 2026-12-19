---
reviewed_at: 2026-12-05T18:06:45+05:30
staged_against: saved-food-values (PR 438, head c0aa29dbd; CI green on that head) vs main
blast_radius: platform
reviewer: two fresh-context Sonnet seats (A: the server half, `_shared/saved_foods.ts`, the coach parser and tool, the `ai-proxy` food branch and their Deno tests; B: the client, the new Dart tests, the registry rows, the SoT registry cites, the board and the nested CLAUDE.md rows)
lens_set: [writer_reader_drift, guard_without_its_mirror, secrets_in_tree, unawaited_no_error_sink, source_grep_test_blindness, test_passes_for_wrong_reason, blast_radius_mismatch]
findings_count: 13
verdict: accepted
verdict_note: no P0, no P1; thirteen findings (seven from seat A, six from seat B), one of them a false alarm (seat B finding 1: Dart's int.tryParse ignores surrounding whitespace, probed), every other code, test and record finding folded in the fold commit, none ledgered open.
---

# Code Review (B-pass) - the AI food log and the Coach use the user's saved food values (programme step 7, OI-558 item 4)

Two seats on the committed head `c0aa29dbd`, after CI was green on it. Neither seat edited the repo; both reports were treated as data and each claim was checked against the code before any fix.

## Seat A (server)

No P0. 31 Deno tests passed in the seat's run; `deno check` ok.

- **P2-1 (guard_without_its_mirror, real, `saved_foods.ts` resolver / `ai-proxy` / `applySavedFoods`):** stray keys were stripped only when at least one candidate existed, so with no candidate (the common case on the AI tab) a key a model typed (`saved_food_id`, `quantity_g`, `unknown`) reached the client verbatim, and the plan's "ONLY producer" claim was false there; the old test locked it in. **Folded:** the resolver strips with no candidates too (a clean reply is returned as the SAME object, so the byte-identical reply is kept), `ai-proxy` calls it for every reply behind its own try, `applySavedFoods` no longer returns early on an empty list. Tests: the strip test in `saved_foods_test.ts`, the coach test in `food_parser_saved_foods_test.ts`, a wiring pin that no candidate-count guard stands before the call; mutants F1, F2, F7.
- **P2-2 (real):** the resolved item's name was the prompt-sanitised name (invisible characters dropped, spaces collapsed, cut at 64 units), not the name the user saved. **Folded:** the candidate carries `shownName` (the stored name, trimmed, at most 200 characters, never in a prompt) and the item takes it; mutant F3.
- **P2-3 (real):** an amount of 0.04 g resolved to an all-zero item with `quantity_g` 0, and `Number()` accepted "0x10" and "1e2". **Folded:** `MIN_GRAMS` 0.1 and a strict decimal pattern for string amounts; mutants F4, F5.
- **P2-4 (test gap, accepted as presence only):** `ai-proxy` has no Deno test; its byte-identity with no candidates is proved by reading the diff and by the Dart source-grep pin (labelled presence and order). The extra pin for "the resolver runs for every reply" was added with this fold (F2). Stated cost: the read is one extra database read, up to 1500 ms, before the model call on every AI-tab log (it is bounded and fail-open; the same read runs in parallel with nothing else on that path).
- **P3-5 (real):** the serving description in the prompt line was not JSON-escaped (a user could forge a second segment in their own prompt). **Folded:** it goes through `sanitizeJsonForPrompt` like the name; mutant F6.
- **P3-6 (stated in the plan):** a second item for the same ref stays the model's estimate; no change.
- **P3-7 (test honesty, folded):** the tests would not have caught a dropped `.order("id")`, a changed default deadline, a lost lower-case ref, the block cut, or an intent builder wired to a stub (the old test asserted only `typeof === "function"`). **Folded:** an order-then-id assertion, the deadline constant, a lower-case and padded ref test, the block-size test, and an end-to-end intent builder test with the real loader and parser; mutants F8, F9, F10.

## Seat B (client and records)

No P0, no P1.

- **P2-1 (false alarm, probed):** the seat claimed `int.tryParse(" 5")` is null in Dart, so a padded number would clear the marker while Save stored 0. A probe (`dart run`) shows `int.tryParse(" 5")` is 5 (Dart ignores surrounding whitespace), so Save and `statedByWholeNumber` already agree. **Kept as hardening:** `"-5"`, `"+5"` and `"0x10"` do parse, so the edit fields now take digits only (a negative macro could be saved before); the helper's comment and a test now state the real parse.
- **P2-2 (real):** the "unknown" hint (about 50 px at 12 px) does not fit a fifth of the sheet at 360 px. **Folded:** the hint is "?", the same mark the row shows.
- **P2-3 (test honesty, real):** no test touched any widget change. **Folded:** `test/widgets/saved_food_unknown_card_test.dart` (7 tests: caption and '?' columns, the blank prefill with the hint, an untouched SAVE, a typed number, a typed 0, digits only, the coach view); ten widget and helper mutants (W1 to W10).
- **P2-4 (real):** the match-key rows were `pinned` but only the Dart test read `name_key` and only the Deno test read `match_key`. **Folded:** the Deno test now also runs the `name_key` cases through `matchKey` (the two keys agree on the app's stored names, the server key adds NFC, apostrophes and whitespace).
- **P2-5 (real):** two OI board lines (OI-558 item 3, OI-587) still said step 7 must write the unit. **Folded:** reworded; the historical diagnose docs keep their wording (history).
- **P2-6 (record, real):** the diagnose doc said 12 tests for `saved_food_item_rules_test.dart`; it had 11. **Folded:** counts recomputed from the files.
- **P3:** the SoT concept now lists the card's row, the edit sheet and the coach row as readers (folded); the window pin in `counter_increment_on_analyse_test.dart` is bounded by the method, not by a character count (folded); the coach card's "Total ... protein" line does not mark an unknown (stated: the caption and '?' on the row do).

## Founder triage notes
none (no founder decision needed; the `ai-proxy` deploy, the device check and OI-623 stay founder-owned).

## Tuning entry
- **2026-12-05** - blast-radius platform - 13 findings; 1 false_alarm; tuning: none to the skill; two traps recorded: (1) a reviewer's claim about a language's parse behaviour (`int.tryParse` and whitespace) must be probed before a fix, and (2) "the resolver is the ONLY producer of a key" needs the no-candidate branch too: a guard written for the case the author built (candidates found) left the common case (none) open.
