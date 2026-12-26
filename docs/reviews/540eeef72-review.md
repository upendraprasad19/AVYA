---
reviewed_at: 2026-12-26T01:45:12+05:30
staged_against: 540eeef721e73c4a4df7e9805db0ead2f83a9438
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [correctness, security, cross-account, regression-guard, ci-flake, doc-truth, live-apply]
findings_count: 8
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is answered and GitHub was green on the reviewed commit
---

# B-pass: delete-account-with-meals (OI-752)

Base 97b7b17522519a33e003b477d9c063d178a2e489, head 540eeef721e73c4a4df7e9805db0ead2f83a9438. Everything below was run on the reviewer's own throwaway stack (Postgres 17, GoTrue, PostgREST) and own tree copy; nothing reached the live project. The SQL itself: no defect found (K1, K2).

## Finding 1 — P2 — live-apply

- **file:line:** docs/plans/delete-account-with-meals.md:73 (the question of section 5, used in steps 3 and 5)
- **claim:** The question that the live step runs before and after the apply does not run: `t.tgname || ' ' || t.tgenabled` is `text || "char"`.
- **verification:** Extracted the block from the plan byte for byte and ran it on the stack (both with the 181 bodies and with the draft): `ERROR: operator is not unique: text || "char"` (HINT: explicit type casts). With `t.tgenabled::text` it returns the row the plan expects, both md5 values as listed (181: 1f8613db…, 9659…; draft: 7fd734cd…, 6629fa94…), `prosecdef` f, `proconfig` `{search_path=public}`, triggers `O`. Step 3's "Another md5: stop" and step 5's check cannot be done as written, in the middle of a live step.
- **suggested-fix:** Write `t.tgenabled::text`; run the block once on the stack before the go.
- **status:** fixed: the cast is in; the block, copied out of the plan, ran on the throwaway stack with both texts of the functions and gave the values of the table.

## Finding 2 — P3 — live-apply

- **file:line:** docs/plans/delete-account-with-meals.md:74 and section 5 step 5 ("everything else as kept in step 3")
- **claim:** The last column `others` (count of other non-idle client backends) is a live activity count; step 5 asks that "everything else" equals step 3.
- **verification:** On the stack it read 0 before and 1 after the apply with nothing of mine running (a PostgREST/GoTrue session). On live it will differ at random; the plan says "otherwise the way back" and does not say that this column is informational.
- **suggested-fix:** Say that `others` is read only (not compared), or compare md5, prosecdef, proconfig, proacl, owner, triggers only.
- **status:** fixed: the column is gone, it told nothing that step 5 could compare.

## Finding 3 — P2 — regression-guard

- **file:line:** scripts/ci/local_supabase.sh:119-124, scripts/ci/delete_account_check.py:82-85 and :302-303; test/contracts/ci_integration_job_on_pr_test.dart
- **claim:** Nothing in the Dart tests pins the check itself. The test pins the workflow line `run: bash scripts/ci/local_supabase.sh delete` only; neither `delete()` in local_supabase.sh nor the script's failure path is read by any test (the bundle step has a pin that its script names `restore_bundle_check.py`; delete has none). The 28 breaks of the diagnosis were run by hand and are not repeatable.
- **verification:** Three breaks of my own in my tree copy, tests run `account_delete_with_meals_test`, `ci_integration_job_on_pr_test`, `restore_bundle_one_statement_test`, `nutrition_slot_sync_writer_to_reader_test` (52 tests, baseline green): (1) `delete()` ends `return 0` instead of `return 1` after a red check: 52 pass; (2) `check()` no longer appends to `problems`: 52 pass; (9) `raise SystemExit(...)` at the end replaced by a `print` (exit 0 with problems): 52 pass. The check can be turned into a green no-op by one edit and no test or gate goes red. (Harm c: "the check says it does not fail".)
- **suggested-fix:** Add to the contract test: `local_supabase.sh` `delete()` contains `delete_account_check.py` and `return 1` and no `|| true`; the script ends in `raise SystemExit` when `problems` is non-empty and `check()` appends. Mutate each once.
- **status:** fixed, by running it: the check's end is a small class now, and tests start it (one thing that does not hold: exit 1), start the setup script with stand-ins (it hands 0 and 1 on), and read that `main` asks through that class and ends there. Ten breaks, among them the seat's three: all red.

## Finding 4 — P3 — ci-flake (a harmless change stops every pull request)

- **file:line:** scripts/ci/delete_account_check.py:104-106 and :107-111
- **claim:** (a) A composite foreign key between two tables that have nothing to do with users stops the check (`wide` is computed over all keys of our schemas, not over `owned`). (b) A partitioned table that hangs on a user crashes with `KeyError: 'public.zz_part'`, printed under "takes no made-up row … give the column one in VALUES", which sends the author to the wrong fix; `columns` reads `relkind = 'r'` only while `keys` has the partitioned parent.
- **verification:** On the stack: `zz_a(x,y)` + `zz_b` with `FOREIGN KEY (x,y)`: exit 1 "a link over two columns, which this script does not fill: ['public.zz_b']". `zz_part` partitioned by range with a user FK: exit 1 with the KeyError text above. Also a required enum column stops it (by design, message names the table, and VALUES takes a line). Passed (no problem): bigserial key, "Order"/"user"/"Select" column names, generated and identity columns, a view, two schemas with a table of one name. All tables dropped afterwards.
- **suggested-fix:** Restrict `wide` to tables in `owned` (after the loop); read relkind in ('r','p') and skip the parent of a partitioned table, or say so in the error.
- **status:** fixed: only tables that hang on a user are asked about links over two columns; a partitioned table counts once and gets its row like any other. Both tried on the stack, and a partitioned table that refuses the deletion is red.

## Finding 5 — P3 — regression-guard (what the check misses)

- **file:line:** scripts/ci/delete_account_check.py:1-17 (the list "What it does not show")
- **claim:** The check fills only tables that have a foreign key chain to the user, and the header does not say so: a new table that holds `user_id` without a foreign key (or as text) is never filled, never looked at, and survives the deletion with the person's data; the check stays green. The check also never runs the Edge Function `delete-account`, where all four earlier failures of account deletion lay (diagnosis `recurrence:`).
- **verification:** `zz_orphan(id, user_id uuid not null, note text)` and `zz_orphan2(user_id text)` on the stack: the check exits 0, "no table names the user anywhere" ok. A value-bound trigger (`WHEN status='active'` reading `public.users` with invoker rights) also passes (stated in the header, confirmed).
- **suggested-fix:** In the header list add "a table with no foreign key to a user"; optionally a second scan: every uuid/text column named `*user_id` without a key is reported.
- **status:** fixed, and further: a column named `...user_id` without a link stops the check (one is meant to stay, with its reason). That `delete-account` itself does not run here stands in the header and in the plan; OI-753 is about that function.

## Finding 6 — P3 — doc-truth

- **file:line:** supabase/local/drafts/account_delete_with_meals.sql:2 and :13
- **claim:** (a) Line 2 says "one early return each"; the tombstone function also loses its `pg_trigger_depth() > 1` early return (one added, one removed). (b) Line 13: "The first asked public.users, the second updates nutrition_logs" is the reverse of the file's own order (items function first, which updates `nutrition_logs`; tombstone second, which asks `users`); the plan's F5 calls the items function "the second", so the plan and the migration 181 file number them differently.
- **verification:** diff of the draft against 181 lines 476-534; the comment is copied into the migration byte for byte, so it will stay.
- **suggested-fix:** Say "the tombstone function asked public.users, the item function updates nutrition_logs"; "one early return each, and the depth guard of the second goes" in line 2.
- **status:** fixed: both comments. The two functions' text is unchanged, so the md5 values of the plan hold.

## Finding 7 — P3 — security (hardening)

- **file:line:** scripts/ci/delete_account_check.py:78-79
- **claim:** The "this machine only" guard is a string test: `auth.startswith("http://127.0.0.1:")` accepts `http://127.0.0.1:1@other-host/`, and `"@127.0.0.1:" in database` accepts any URL that contains that text in a query. The header promises "it refuses any address that is not this machine". Its job is to stop an accident with the live address (which it does); it is not a barrier.
- **verification:** by reading only (running it would need a non-local address, not allowed). Not reachable from CI, where both values come from `supabase status`.
- **suggested-fix:** `urllib.parse.urlsplit(...).hostname in ('127.0.0.1','localhost')` for both values.
- **status:** fixed: the host is read out of the address, for both; four addresses that only look local, or not even that, are refused in a test.

## Finding 8 — P3 — regression-guard

- **file:line:** scripts/ci/delete_account_check.py:262 and :263
- **claim:** The "other side of the two functions" step writes with triggers ON (as the user, no replica role) a meal dated the fixed day `2026-01-05`. A later rule on `nutrition_logs.date` (a window of days, a "not older than a year" check, a daily cap trigger) turns every pull request red from some day on, for a reason that is no fault of the pull request (harm d). It is already 354 days old.
- **verification:** by reading; no such trigger exists today (`pg_trigger` of the three tables: only the three of 181 and the suppress trigger).
- **suggested-fix:** `current_date` for the day (as the fill already does).
- **status:** fixed: the day after today, asked from the database.

## Seat notes

- **K1** The SQL line by line: no defect. Every writer of `nutrition_logs`/`nutrition_log_items` found (PostgREST legacy writes, `nutrition_slot_put`/`_delete` with the marker, cascade from items, cascade from `public.users`/`auth.users` as `supabase_auth_admin` and as `postgres`; no Edge Function writes or deletes meals; `restore-user-snapshot` only reads). Only the guard by name changes behaviour, and only for a statement that GoTrue sends. The removed `pg_trigger_depth() > 1` differs only for a delete of a meal inside another trigger at depth 2, and the only functions that delete meals are the two RPCs, which set the marker. Ten roles tried to `SET ROLE supabase_auth_admin` from `SET SESSION AUTHORIZATION` (authenticated, anon, service_role, postgres, authenticator, storage/functions admin, pgbouncer, dashboard_user, etl): all refused; no function owned by that role is SECURITY DEFINER; no role is a member of it. (That is this stack's role graph; the live one was not read.) ACL, owner, `proconfig` unchanged by the apply.
- **K2** The app's path over PostgREST as a signed-in user (token from GoTrue, 127.0.0.1:55300): RPC put, put, delete, put-after-delete; legacy insert meal, add, change, add, remove item, delete meal, write again; meal with item deleted. Run with the 181 bodies and with the draft, normalised: identical, 27 lines (rev, legacy_rev, entries, item count, marker revs). `nutrition_slot_rpc_live_verify.sql` answers "ALL OK" with both.
- **K3** The script read line by line and probed on the stack: findings 4, 5, 7, 8. Passed: bigserial PK, "Order"/"user"/"Select" columns, generated and identity columns, a view, two schemas with one table name, a nullable link. Swallowed errors: the per-column `EXCEPTION WHEN others THEN NULL` and the `except (RuntimeError, LookupError, ValueError)` in `fill` blame VALUES for any psql failure (the real text is appended, so it is readable). The full run takes 30-60 s on the stack.
- **K4** Three it would miss: a table with a user id and no key (finding 5, run); a trigger bound to a value (run, stated); a change inside the Edge Function `delete-account` (not run: no function runtime here; the check calls GoTrue directly). Three harmless ones it would stop: composite FK between unrelated tables and a partitioned table (finding 4, run), a required enum column (run; by design, VALUES). The two real faults of the SQL (guard gone for the owner's path; marker lost for `authenticated`) were put on the stack and the check went red for both ("the database owner deletes an account the same way: 23503", "authenticated: a meal taken away leaves a mark … none").
- **K5** Exit codes read: python `SystemExit`/traceback is non-zero, `&& return 0 … return 1` under `set -e` is correct, an empty `supabase status` stops on `set -u`. `last_lines` masks `eyJ…` and `sb_secret_/sb_publishable_` tokens before `cut`; what can still come out of the db and auth logs is made-up emails and ids. Step order: after `bundle`, last in the job; no `if:`. The 4 sign-ins retry on 429 with 0/20/40 s (worst case 60 s each, 4 users, inside the 20-minute job). Step has no own timeout. Nothing else found.
- **K6** 9 breaks (numbers are mine): 1 `delete()` returns 0: Dart green (finding 3); 2 `check()` never records: green (finding 3); 3 `NOT EXISTS users` block removed from the tombstone body: Dart green, check on the stack red (owner step); 4 guard `session_user`: Dart red (1 of 52); 5 an extra early return for `authenticated` before the guard in the tombstone body: Dart green, check on the stack red (marker none); 7 an extra statement before the guard in the item body: Dart red (1 of 52); 8 `timeout-minutes: 1` on the step: green (not a soft fail; noted only); 9 a red check exits 0: green (finding 3). All applied (checked by count before replacing) and put back (cmp against the copy, `git status` clean). The Dart test is presence-only for the SQL, as its header says; extra early returns and the missing-user question are held by the CI check alone.
- **K7** Steps 3, 4, 5 on the stack from the 181 bodies: the question fails as written (finding 1); with the cast, md5 before and after equal the plan's table, ACL/owner/proconfig/trigger columns unchanged; applying the file as one transaction works; a meal insert and delete during an open apply took 3-8 ms; the way back (181 text) restores both md5 values. `others` varies (finding 2).
- **K8** Documents: false or loose statements found: finding 6 (draft header), the question (finding 1). Checked true against code/stack: 52 tables, 377 of 395, 16+3+8+1 = 28 cases, md5 values, 5 an hour (`RATE_LIMIT_MAX = 5`), `delete-account/index.ts:419`, "nobody can become that role" (10 roles), "no lock" (ms), bug class 2.210 text, migrations/CLAUDE.md row, nutrition-slot-sync.md edit, live-verify comment. Not part of this diff but stale: nutrition-slot-sync.md line 10 cites `delete-account/index.ts:373` (now 419).

Not done: the live project (not allowed); GoTrue with a Google identity or a second factor; `delete-account` itself (no function runtime); a run of the whole Dart suite; CI on GitHub (the CLI 3.7.0 stack, its sign-in rate limit, its container names `supabase_auth_avya-ci`); the live role graph (`postgres` there may differ from this stack's); a CRLF checkout changing the md5 of the file at the apply.

## Tuning entry

- **2026-12-26** - blast-radius platform - 8 findings; 0 false_alarm; tuning: ask for the plan's SQL to be run as written on a throwaway stack (found a type error that two plan reviews missed), and for a break of the CI step's own runner script, not only of its workflow line
