---
reviewed_at: 2026-12-25T23:19:57+05:30
staged_against: 05d11ff9f6746cd604eff1b7dfb6417998e245c6
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, blast_radius_mismatch, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 6
verdict: accepted
verdict_note: accepted by the author under the founder's delegation; six P3, four fixed or said in the documents, one test added, one kept with a reason
---

# Code Review — meal-sync-lost-answer (d40375f4..05d11ff9)

No P0, P1 or P2 found. Six P3. 14 own breaks, all 14 turned a test red (each by a real assertion, not by a load error).

## Finding 1 — P3 — writer_reader_drift (docs)
- **file:line:** docs/naming_conventions.md:90 (and the glossary row "sent note", about :827)
- **claim:** the row says the note is `o?: {entry_id: [signature]}` and "entry id to the signatures it gave". The code stores `signature@logged_at` (`NslotEntryView.sentState`, nutrition_slot_merge.dart:168) and the plan, the diagnose c740e2 and the code say so. A reader of the glossary would build a note that matches on the signature alone, which is the loss round 2 found.
- **verification:** `sed -n 160,170p lib/core/services/sync/nutrition_slot_merge.dart`; `git diff d40375f4 05d11ff9 -- docs/naming_conventions.md`.
- **suggested-fix:** write `[signature@logged_at]` and "the states (signature and time)".
- **status:** fixed: both rows say `signature@logged_at` now.

## Finding 2 — P3 — guard_without_its_mirror
- **file:line:** lib/core/services/sync/nutrition_slot_engine.dart:845-849 (note kept on a delete that moves no revision), :722-725 (the slot stays in deleteSlots)
- **claim:** the note of a delete of nothing never goes. Plan section 7 says so, but not how common it is: log a meal while offline, one push attempt (note written, request fails), delete the meal before it ever reaches the server, go online: delete at base rev 0 answers ok/noop (migration 181 lines 403-405), rev does not move, the note stays for the life of the install. Costs: the date's ledger shard never goes, the slot is in deleteSlots on every pass, and one request per such slot each time the skip index is lost. With the skip index disabled (`hashSkipDisabled`, section.dart:219) it is one delete per such slot at EVERY pass (up to 50 per pass). No loss of user data.
- **verification:** read migration 181:396-406 and engine 800-850; the test 'a request that never arrived' pins the quiet state with the index on only.
- **suggested-fix:** accept and state it (plan section 7 plus "common offline path"), or keep the pass count in the note and drop it after N noop deletes. A test with the index disabled would pin the cost.
- **status:** fixed in words: plan section 7 says how a slot gets there, what it costs and that it costs a request at every push with the skip index switched off. No limit by count: the write it waits for may still arrive, and a wrong guess brings the meal back.

## Finding 3 — P3 — missing_input / cost
- **file:line:** lib/core/services/sync/nutrition_slot_engine.dart:143-157 (`noting`), :287-297 (whole day shard written)
- **claim:** no cap on `o`. Plan section 7 prices ONE entry edited 300 times (20,000 characters). The slot records every entry of the slot at each new state, and the whole date shard is rewritten with each note. I measured (probe test, removed): 100 entries x 300 different states = 957,905 characters of JSON, 300 `noting` calls 127 ms, 100 `fromJson` 74 ms. That needs a bulk change of all entries many times while offline, which I found no path for (every edit stamps `logged_at` for the edited row only), so unlikely, but the number in the plan is for the wrong shape.
- **verification:** python/Dart probe in my tree (deleted after); `noting` code read.
- **suggested-fix:** a cap (for example 32 states per id or 64 KB per slot) that, when passed, drops the note: that is the behaviour of main, never worse. Or say in section 7 that the bound is per changed entry.
- **status:** fixed in words: plan section 7 names the size without a limit and why no screen comes near it.

## Finding 4 — P3 — asserted_fixture_value (test gap)
- **file:line:** test/sync/ (no file)
- **claim:** nothing tests `NslotLedgerSlot.fromJson` with a broken `o` (not a map, a value that is not a list, a list with null/numbers, a key that is not text). The code is right (probe: `o: 5`, `'x'`, `[]`, `{a:5}`, `{a:null}` give no note; `{a:[1,null,'z']}` gives `['1','null','z']`; `rev: 3.0`, `ua: null`, `e: 5` give rev 3, empty e) but removing the `x.value is List` guard breaks every push of that date for ever, and no test would show it.
- **verification:** probe test run with capped_test.sh, 2 tests green; `grep -rn "'o'" test/sync` shows only the happy path.
- **suggested-fix:** a table test over those shapes in nutrition_slot_merge_test.dart or a small ledger test.
- **status:** fixed: a test for a note that is no map, no list, or holds a number; it goes red without the `is List` guard.

## Finding 5 — P3 — blast_radius_mismatch
- **file:line:** scripts/check_hive_map_field_drift.dart:539
- **claim:** `'o'` goes into the global `_alwaysOk` set. From now on a writer/reader drift on a key named `o` in ANY Hive map is invisible to the gate (same weakness as `e`, `ts` already there).
- **verification:** `git diff d40375f4 05d11ff9 -- scripts/check_hive_map_field_drift.dart`.
- **suggested-fix:** scope the allowance to the nslot files if the gate can, else accept and say so in the comment.
- **status:** accepted as it is: the set already holds the ledger's other one-letter keys (`e`, `_k`) with their reason and the tests that pin writer and reader; a narrower exemption is a change to the gate itself, for a key no other map uses today.

## Finding 6 — P3 — guard_without_its_mirror (limit not stated)
- **file:line:** lib/core/services/sync/nutrition_slot_merge.dart:61-64 (`nslotFoodName`), plan section 4 D7 / diagnose c741e3
- **claim:** "The phone keeps the name as typed" holds until ANOTHER phone edits that meal. Phone A keeps a 250-character name, the cloud holds 200, B pulls and edits the quantity, A pulls: A's signature (of the cut name) equals the ledger's, rule 2 takes the cloud row, and A's name is now 200 characters. Same for a name with a broken character (invisible). The plan names the first 200 characters in the cloud and on the second phone, not this return trip. Not a regression (nothing could be sent before) and unlikely (no name that long without a paste).
- **verification:** read nslotMergeSlot rule 2 and `nslotCanonicalText`; the names test only reads phone B and the unchanged phone A.
- **suggested-fix:** one sentence in section 4 / c741e3 impact_analysis; no code.
- **status:** fixed in words: plan D7 and diagnose c741e3 name the limit.

## Tuning entry
- **2026-12-25** - blast-radius platform - 6 findings; 0 false_alarm; tuning: none. The 14 own breaks of the seat all landed on a failing assertion; the lens "guard_without_its_mirror" found no P0-P2 in the merge (table below); a probe test of a broken stored shape was the only way to see item K2.

## Seat notes

K1 — Done. Line by line (engine, merge, section). Callers of `readLedger`: push loop fp (:744), `_pushSlot` (:784), ok path (:842), conflict (:865), `_noteSent` (:896), `_applyWinners` (:1045, 1059), `readAllLedgers` (:281; push :713, rebaseline :1199 reads only `.e`): all read the note, all intended. `applyLocked` callers: conflict (:872, gets the re-read slot with this request's note), `_applyWinners` (:1060, gets the whole shard). `NslotLedgerSlot(...)`: ok (:843, note kept only when rev did not move), conflict w==null (:868, drops: server has nothing), conflict winner (:874, drops after use), `_applyWinners` (:1069, drops), rebaseline (:1401, drops: documented), `_noteSent` (:897, creates a rev-0 slot only to carry a note; same base rev as no slot), kill-switch strip (:270, drops). No unintended keep or drop found.

K2 — Done, one finding. Older build reads a ledger with `o`: ignores it, drops it at its next write (read fromJson/toJson in old code: only rev, ua, e). This build reads an old ledger: sent = {}. Broken notes by probe: no throw (see Finding 4). Id not in the slot: `nslotBaseAfterSent` removes/keeps only that id in base, harmless. Thousands of entries: 5,000-id parse is linear; see Finding 3 for the size.

K3 — Done, no finding. Walk of pushIfChanged: first push (fp has no suffix, note written inside, put ok moves rev so the stored fp, taken before the push, is never matched again: one cheap pass later); answered; failed (index forgets; a killed app keeps the old stored fp, and the new fp carries `|unanswered` while the note is on the disk, so an UNDO that restores the old rows is not skipped); aborted (nothing stored); cleared index (one request per slot with a note); kill switch on (note stripped on read: fp loses the suffix, slot may leave visited and its stored fp is pruned; on again the note on disk comes back and costs one request); off again same. A slot not in the cloud cannot be skipped: the only confirmed fp with the suffix is the delete of nothing, and its fp holds rev|ua|rows, so any change re-sends. Sent at every pass: only with the index disabled (Finding 2).

K4 — Done, no finding. I enumerated 2 bases x 4 local x 5 cloud x 8 note shapes = 320 cases in python against the five rules (script k4.py in the scratchpad). 29 differ from the code of main. Every one is one of: (a) cloud holds our sent state, local deleted: remove (stays deleted); (b) cloud holds our sent state, local differs: keepLocal where main took the cloud (the edit/UNDO holds); (c) cloud lacks the entry, we sent '' for it, local has it: keepLocal where main removed it (the documented mirror: the other phone's delete loses against our UNDO). Rule 2 can never fire on a rebased id (ls == b means ls == cs, rule 1 first), so the note only ever turns a take/remove into a keep. No row removes a local entry that differs from what we sent or that we did not send. A 'moved' entry, a state of another time, other content: base unchanged (rows 'not ours' of the table in merge_test).

K5 — Done, no finding. `_noteSent`: stale() before the read, the write issued at once after (no await between), `!stale()` after, then the request in the same synchronous step; breaking the post-check (B7) turned 'signed out while the note goes to the disk' red. Pull: `applyLocked` stale() as before; ledger write is `_writeLedgerShards` with its stale(). Two accounts: notes hold signatures and times only, in the same box and shard as the ledger, cleared by the same resets (simulation_service.dart:196 clears 'nslot_'). New phone: no ledger, no note. A rev-0 ledger slot created only for a note does not trip the pull's stale test (rev > 0).

K6 — Done, one finding (6). Name readers: signature `nslotCanonicalText`, payload `buildPayload`, cloud to local `toLocalEntries` (remote.dart:191, no change needed), saved meal push and its key (`savedMealKey`, `saveMealPreset`), custom food push (`_projectCustomFood`). `nslotFoodName` is idempotent (f(f(x)) == f(x)) and equals the old text for every sendable name; `pgSafeText` keeps Hindi/Tamil/Arabic (BMP) and ZWJ/ZWNJ, paired emoji; lower-casing is after the cleaning so case and script are untouched. A cut can end on a ZWJ (cosmetic). Old meal sync behind its switch left word for word (sync_nutrition.dart:429). Amount text and unknown markers already refuse the same characters (logged_amount_rules.dart:47-52).

K7 — Done, no finding. Old `cleanText` and new `pgSafeText` are the same function (NUL, lone low dropped, lone high dropped, pair kept); old `_cut` in both files and `cutText` are the same; the `clean` callback of the batcher is unchanged, order clean-then-cut unchanged; no `_cut`/`_isHighSurrogate` left. Ran telemetry_batcher_test, telemetry_batcher_wire_test, telemetry_resend_queue_behavioral_test, nlog_food_name_reader_guard_test: 97 green.

K8 — Done. Breaks (each: exact edit, applied by grep of the new text and a count of 1 of the old, result), all put back (diff against my copies: identical):
1. engine `noting`: before `final s = states[id] ?? '';` insert `if (!states.containsKey(id)) continue;` (no '' noted): applied; 4 red (delete then UNDO x2, UNDO last, one-writer random).
2. engine fp: the `'${...isEmpty ? '' : '|unanswered'}'` suffix replaced by `''`: applied; 1 red ('an edit on its way when the app was closed').
3. merge `sentState` => `signature` (no time): applied; 2 red (same edit on two phones, the table).
4. engine ok path `sent: res.rev > baseRev ? const {} : ...` => `sent: const {}`: applied; 1 red ('arrives after the delete that overtook it').
5. engine deleteSlots: drop `|| sent.isNotEmpty`: applied; 1 red ('the push alone sends that delete').
6. engine `_pushSlot` early return: drop `(ledger?.sent ?? const {}).isEmpty &&`: applied; 3 red.
7. engine `_noteSent`: drop `&& !stale()` after the write: applied; 1 red ('signed out while the note goes to the disk').
8. merge `nslotBaseAfterSent`: `if (!contains(now?.sentState ?? '')) continue;` => `if (now != null && !contains(now.sentState)) continue;` (a missing cloud entry always rebased): applied; 1 red (the table only; no engine test).
9. engine `_applyWinners`: `applyLocked(d, ws, shard)` => the same slots without `sent`: applied; 8 red.
10. engine `noting`: start from `{}` instead of the old note: applied; 4 red.
11. engine conflict: `{meal: ?shard[meal]}` => `{meal: ?ledger}` (older read, without this request's note): applied; 2 red.
12. merge `nslotFoodName`: without `pgSafeText`: applied; 2 red (half emoji, U+0000).
13. nutrition_write_service `savedMealKey`: without `pgSafeText`: applied; 1 red.
14. sync_nutrition `savedName`: without `pgSafeText`: applied; 1 red (same single test as 13, one test holds both asserts).
Weak spots: breaks 2, 4, 5, 7, 8 are each held by ONE test; 13 and 14 by one test. Fake server vs migration 181: refusals for NUL/lone surrogate (fake `text()` over entries and items) = jsonb parse refusal; lengths stricter than SQL by design (UTF-16 vs characters, header C4a); noop delete, conflict, rev rules match SQL lines 282, 396-405. Keys of maps are not checked by the fake (jsonb refuses them too; the client never sends such a key). Test counts in the plan (21, 6, 4) match the files.

K9 — Done. Per slot sent: +1 `box.putAll` of the whole date shard (up to 50 per pass), +1 `readLedger` + `noting` copy. Per pass over all slots: one more lookup per slot, nothing else (`readAllLedgers`/`readLedger` unchanged in shape). Two years of meals, ledger empty (first push): about 2,900 extra shard writes spread over 58 passes. Pull: `nslotBaseAfterSent` is O(note) per winner (measured 100 calls on a 100x300 note: 24 ms). Offline for days: a new write only when a state is new (test 'noted once' writes == 1); `noting` copies the whole note each time, so total bytes written grow with the square of the number of distinct states of one day (Finding 3).

K10 — Done, 2 false statements (Findings 1 and 6). Checked and true: plan F1-F5 and D1-D8 against the code and migration 181, section 6 test counts (21/6/4), section 7 byte arithmetic (36+1+23+quotes about 65), OI-735 'no caller' (git grep: only the provider wrapper and tests), OI-741 'columns have no limit' (no length check on user_saved_meals or user_custom_foods in migrations), c740e2/c741e3 line cites (777, 892, 543, 236; 427, 572, 574, 61, 71, 221), sync.md and food.md, closed OI-740/741 entries, blast_radius.yaml (no earlier glob shadows pg_text.dart). sot_registry: I mapped all 1,993 cites of base through every hunk of every diffed file (script cites.py): every changed range equals the mapped one, none starts inside a hunk; the only non-sentinel difference is the engine push range 653-821 => 701-902, which now also holds `_noteSent` (named in its method text). Stale and not from this diff: line 21750 cites engine 629/697, already wrong at base (655/724).

## Not done
- Plan claim 'sixteen of the 21 fail with the engine of main' and the 36/8/10 GitHub breaks: not rerun (no old engine to run the new tests against without a port).
- The 5,000-schedule benches of the two plan reviews: not rerun; I ran lost_answer, merge, names, convergence_random, pg_text-related and telemetry tests green on the head.
- No run of the real SQL (no database); the fake was compared with migration 181 by reading.
- No device, no web run, no `flutter analyze` of the whole project (`dart analyze lib/core` and the new tests: 0 warnings, 40 infos, none in the diff).
- Breaks of my own capped at 14; the delete-branch `_noteSent`, the `readLedger` strip and `fromJson` guards were not mutated (Finding 4 for the last).
