# One rule for the hours a night's row states, on the server too (OI-727)

Status: v3, 2026-12-25, after both plan reviews (last sections); built. Tier L by path (a server function, `platform`), small by content. One server function changes; no app file, no migration. Merging changes nothing for a user: the function runs the old code until its own deploy, which needs the founder's go.

## What is wrong
The app reads the hours of a night's row by one rule, `HealthReadService.sleepHoursOfRow` (`lib/core/services/health_read_service.dart:69`): `sleep_hours`, else `duration_hrs`; a number above 0 and at most 24; anything else is no night. The server's evening message about a record after a bad night (`supabase/functions/i-see-you-callout`) has a rule of its own, `sleepHoursOf` (`pr_moment.ts:45`): any finite number, a text that reads as a number too, and "a logged 0 is 0". A row of 0 hours, or below 0, would be told as "0.0h of sleep last night and you still hit a PR"; the app shows no night for it. CLAUDE.md rule 25: one rule. (A row above 24 hours changes no message: it is never under the 6 hours the message asks for.)

- **Writers of `sleep_logs`:** the app only, `_syncSleepLogs` (`lib/core/services/sync/sync_health.dart`), from the rows `HealthWriteService.logSleep` and `keepFullerSleep` wrote; both refuse hours outside (0, 24]. No server function writes the table. Nothing in the table itself refuses such hours, and the restore copies a cloud row as it is: the rule stands at the readers.
- **Readers on the server that STATE a night's hours:** this message only. `compute_coach_signals()` (migration 215) takes the average of 7 days into a score that only `re-engagement` reads and nobody is shown (`coach-one-rule.md`, an `own:` row).
- **App readers beside the rule:** `StatSnapshotService._compute7dAverages` stores an average of the cloud column in a snapshot; no screen reads it. Profile's `biometricProvider` asks the rule first and then looks at today's row and at the old list `sleep_logs`, which nothing writes since 2026-05-16. Hours the rule would refuse could come out of these two only from old rows that nothing writes any more; both stay as they are.
- **Live, read-only, 2026-12-25:** `sleep_logs` holds 0 rows, so nobody has had this message or can have a wrong one today.

## The change
1. **New `supabase/functions/_shared/sleep_row.ts`**, the port, line for line the app's rule:
   ```ts
   export function sleepHoursOfRow(row: unknown): number | null {
     if (typeof row !== "object" || row === null || Array.isArray(row)) return null;
     for (const field of ["sleep_hours", "duration_hrs"]) {
       const v = (row as Record<string, unknown>)[field];
       if (typeof v === "number" && v > 0 && v <= 24) return v;
     }
     return null;
   }
   ```
   A text ("5.5") is no number here, as in the app. The column is `numeric` and the REST server sends it as a JSON number, so no real row changes its answer. The table has no `sleep_hours`; the port keeps that half so that it stays the same rule.
2. **`i-see-you-callout`**: the read of the night moves from `index.ts`, which cannot be imported by a test, to `sleepHoursReader(supabase, userId)` in `pr_moment.ts`: the same table, column, filters and log line, and the answer goes through `sleepHoursOfRow`. `sleepHoursOf` and its test case go. No second copy stays.
3. **One fixture, both sides:** `supabase/functions/_shared/testdata/sleep_row_fixture.json` (25 rows with the hours they state, or null: each field alone, both with either one larger, one or both of them no night, 0, below 0, 24, just above 24, a text, a truth value, an empty row, no row, a list). Read by `supabase/functions/_shared/sleep_row_test.ts` (Deno, the port; it opens the file by name, as the registry test of `coach-one-rule.md` asks) and `test/contracts/sleep_row_hours_parity_test.dart` (the app's own function).
4. **The read and the message, by their behaviour** (`pr_moment_test.ts`): `sleepHoursReader` over a table that, like the REST server, sends only the asked columns and refuses one it does not have: the user's own row of that date, a 0, more than 24, a blank, another user's row, no row, a failed read with its log line; and through `prAfterBadSleep`: 0 hours give no message, 5 hours give it. `index_test.ts` pins that `index.ts` hands this reader over and reads the table nowhere itself.
5. **Documents:** the `coach-one-rule.md` row from `OI-727` to `pinned` with the port and the fixture; the registry entry `server_pr_value` names `sleepHoursReader` in place of `sleepHoursOf`, the sleep concept gets the port and this reader; the glossary gets the port, and its row "Sleep log" gets the real field names (`sleep_hours`, `duration_hrs`; it says `hours` and `duration_hours`, which exist nowhere); a diagnose doc.

No kill switch: the change can only silence a message for a row no writer stores; the way back is the version before (v25, archived).

## Proof
- Both fixture tests, the function's own tests, `deno check`, the test of `coach-one-rule.md`, the gates.
- Breaks, each must redden a test: `v > 0` to `v >= 0`; `v <= 24` to `v < 24`, and no upper bound; the two fields in the other order; the smaller of the two; a text accepted; the reader back to a rule of its own; the reader asking for another column, without the user, without the date; the log line gone; `index.ts` with a read of its own; the Dart rule's bound moved. All in a copy.

## The deploy (its own go)
From merged `main`, after the first run of the version that is live now (v25; the run is on 2026-12-25 at 19:30 IST) was read and found good; `verify_jwt` as the live function has it, read just before. Before it: compare the payload's files with those of v25; only `index.ts`, `pr_moment.ts` and the new `sleep_row.ts` may differ, or the ask to the founder names what else would go live. After it: the version, the payload archived like the ones before, then the row of `cron_call_log` of the next evening at 19:30. The way back is v25 from its archive (`backups/edge_function_payloads/i-see-you-callout/`), which gets a new version number. OI-727 closes with the deploy.

## Plan review 1 (one seat without context, read only): needs-changes, 0 P0, 1 P1, 1 P2, 4 P3
- **P1**: the port's test named the fixture in an `import` only; the registry test of `coach-one-rule.md` counts a name outside an import, so the `pinned` row would have been red. Checked in `tsNamesFixture` and its lexer: right. The test opens the file by name now.
- **P2**: the diagnose document had a placeholder where the breaks belong. Filled once they have run.
- **P3**: a port that takes the smaller of the two fields passed every row: five rows added. The case through the message built its reader from the port itself, and nothing held the column asked for: the read is a function of its own now, tested over a table that sends only what is asked. Statements put right: a stored 0.04 is still told as "0.0h", in the app's rule as well, so "never 0.0h" holds for a stored 0 only; the old rule told a night below 0 too; the table does not refuse such hours; the tier of the open issue; the first run of v25 is still to come. The two app readers beside the rule are named above.

## Plan review 2 (another seat without context, read only): converged, 0 P0, 0 P1, 0 P2, 4 P3
Wording only: the open issue still spoke of `sleepHoursOf`; "neither states hours the rule would refuse" was too strong (old rows could, nothing writes them); the two placeholders (breaks, record) are filled with the build; a note on the failed-read test (its two rows for one night cannot stand in the live table, migration 082; it is there to make the read fail). The seat compared the function's 25 files with the 24 of the archived v25: `index.ts`, `pr_moment.ts` and the new `sleep_row.ts` differ, nothing else.

## Code review (another seat without context, 8 breaks of its own): 0 P0 to P2, 5 P3, all fixed
Three of its breaks showed gaps in the tests and one a pin that saw double quotes only: a failed read without a code, limits a hair beside 0 and 24, a reader that always asks for the same user. Each has its case now. The glossary says that the table has only `duration_hrs`. `docs/reviews/23faad286-review.md`.
