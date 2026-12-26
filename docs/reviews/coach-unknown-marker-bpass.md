---
reviewed_at: 2026-12-05T12:44:00+05:30
staged_against: coach-unknown-marker (PR 435, head 98fa4996b; CI green on that head) vs main
blast_radius: platform
reviewer: two fresh-context Sonnet seats (1: the client reader, every other reader of nlog rows that builds coach text, the guard and its mirrors, mutation by hand; 2: the manual sentence's truth against the app and every server tool, prompt hygiene, the OFF and ON matrix, the records, what an ai-proxy deploy would ship)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, unawaited_no_error_sink, secrets_in_tree, source_grep_test_blindness, test_passes_for_wrong_reason]
findings_count: 9
verdict: accepted
verdict_note: no P0, no P1; three P2 and four P3 plus one nit and one informational; the two code and wording defects (the unconditional hedge, the split case) are folded with a test or a stated pin, the rest are stated limits recorded in the diagnose doc and the closure ledger
---

# Code Review (B-pass) - the coach reads a logged meal's unknown marker (programme step 6d-iii, OI-587)

Two seats on the committed head `98fa4996b` (the merge of `main` into the branch; the code is in `24e2beca0`), after CI was green on it. Neither seat edited the repo.

## Seat 1 (client reader and tests)

No P0 or P1. Verified clean by reading and by running the new test: `normalizeUnknownFields` never throws, so `jsonEncode`, `_compactContext`, `trimSnapshotToBudget` and `capKeptSessionExercises` cannot be broken by a hostile Hive value; a known-only day is byte-identical to before; no other `lib/` reader feeds the coach from an nlog row; `snapshot_contract.yaml` and the registry cite the right lines. Seat 1 re-ran five mutants by hand in a scratch copy (guard removed, plain filter instead of the normaliser, reading the items instead of the entry key, a guard on `meal_type`, a guard on the item count): all red (5, 2, 4, 1, 1 tests); no assertion in the new file passes vacuously (`_byName` asserts exactly one hit).

- **P2-1 (writer/reader drift, real):** a meal whose protein the user stated (which cleared only the ENTRY key) and which was then SPLIT with `moveMealItem` gets its key back: `splitMealRows` re-derives each row's key from its own items (6d-i's reviewed rule), so the row that kept the allocation carries `unknown_fields` beside the user's own number. The coach reads the same stored key the Edit Macros sheet reads, so coach and app agree. **Folded:** a tenth test pins the property (each coach row equals the stored entry key of its row), the diagnose impact (7) and the closure ledger state it; `splitMealRows` is 6d-i's reviewed split semantics and is not changed by a reader.
- **P3-1:** `meals_today` has no row cap and sits in the never-trim set, so a marked row adds 29 to 43 characters nothing can trim. Same unboundedness as before the marker. **Ledgered `verified_clean`** with the size evidence.
- **P3-2:** weekly-report's inertness rests on a source grep (it serves a sentence naming `meals_today` while it has no snapshot). An accepted class (the manual names many keys it never receives). **Ledgered.**
- **P3-3:** no test builds a `meals_today` row from a slot-sync or restore row. The reader reads one stored key; 6d-ii's test pins that `toLocalEntries` writes it. **Ledgered.**
- **nit:** the sentence repeats the path. Correct as written; kept (the second copy ties the key to its location for the snapshot-paths test).

## Seat 2 (manual sentence, records, deploy)

No P0 or P1. Verified clean: the data claims are true (each tool sums a stored 0; none counts an unknown differently from the app: no rule-25 difference); no test, size assert or input limit is pinned to the manual's length or the section's text; OFF is byte-identical in all 8 switch masks and ON holds the sentence once per mask with one blank line each side; only `ai-proxy` and `weekly-report` import the manual (`ai-media-proxy` imports `parity_text_legacy.ts` for `isChatSuffixDisabled`); the records validate and their counts are true; an `ai-proxy` deploy from this tree would change nothing but the sentence (the diff since the last recorded deploy `9d2519cb3` is the manual, its goldens and tests, plus `promote-community-item`, a separate function).

- **P2-1 (wording):** the last clause hedged every total unconditionally, though a past-date tool answer carries no marker the model could read, so it would hedge all of them or hedge inconsistently. **Folded:** the caveat is scoped ("when a row carries it, today_nutrition and the slot totals ... say today's total of it may be higher than shown"), and the tool answers for past dates are told not to carry it; phrases, ON golden and two new mutants (M9b, M17) updated and red.
- **P2-2 (wording):** the sentence named totals only, not a day's status, which the tool judges on the same stored 0. **Folded:** the sentence names "a day's totals and its status" among the answers that carry no caveat; stated as a limit and not a difference in the diagnose impact (3).
- **P3-1:** a stale entry key (the union writers keep what the entry held) makes the coach say "may be higher" for a complete meal after the unknown food is removed. 6d-i's documented design, the conservative direction, read identically by the sheet. **Stated** in the diagnose impact (6), ledgered.
- **P3-2 (informational):** two Deno suites (`future-prediction`, `re-engagement`) fail locally with `AddrInUse` on port 8000, the known VPS clash; the touched areas ran 1561 passed, 0 failed. **Ledgered.**
- **nit:** two registry cites off by one and the diagnose cited the literal's comment line. **Folded:** `930-972` and line 204.

Deploy caveat from seat 2, kept for the founder's go: the live `ai-proxy` is assumed to be v132 from `9d2519cb3`; before deploying, run the API `GET /functions/ai-proxy` version check and `git diff --name-only HEAD...origin/main -- supabase/functions`, and do not compare against the stale `backups/edge_function_payloads/ai-proxy` JSONs.

## Founder triage notes

None needed: nothing here asks a decision. The `ai-proxy` deploy of the sentence remains the founder's own go.

## Tuning entry
- **2026-12-05** - blast-radius platform - 9 findings; 0 false_alarm; tuning: none to the skill; two test traps recorded in bug class 2.190: a Hive box iterates in KEY order so "a row after a marked one" needs the SAME name and quantity (keys base, base_2, base_3) and its order asserted as a precondition, and a key-set check of a day against ITSELF before and after seeding passes a mutant that adds the key to both (use an absolute literal set). A manual sentence that tells the model to hedge must say WHEN (a row carries the marker) and must not reach an answer that carries none.
