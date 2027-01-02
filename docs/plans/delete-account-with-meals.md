# An account with meals can be deleted again (OI-752)

Branch `delete-account-with-meals` · tier L (schema) · execution mode: inline · diagnose `c752d4`

## 1. What is wrong, for a person

Whoever has ever logged a meal cannot delete their account. The app says that it did not work, every time, and the account stays. Someone who never logged a meal is deleted as they should be, which is why a fresh test account shows nothing. Since 23 November 2026 (migration 181).

## 2. Facts (read or measured 2026-12-25)

| # | Fact | Where |
|---|---|---|
| F1 | Live, four test accounts asked the app's own function to delete them: the one without a meal got 200 and is gone, the three with meals got 500 `auth_delete_failed` | `delete-account`, live |
| F2 | The database's log at those seconds: `42501 permission denied for table users`, in `nutrition_logs_tombstone_trg()`, statement `DELETE FROM users`, role `supabase_auth_admin` | Postgres log, live |
| F3 | That role has no right on `public.users`, `public.nutrition_logs` or `public.nutrition_slot_tombstones` (`has_table_privilege`) | live |
| F4 | The cascaded DELETE runs with the rights of the table's owner. The AFTER triggers of its rows run with the rights of whoever sent the first statement, at `pg_trigger_depth()` 1. The guard `pg_trigger_depth() > 1` of migration 181 therefore never fires in a cascade | measured on Postgres 17.6 of this machine; comment and line in `supabase/migrations/181_nutrition_slot_sync.sql` |
| F5 | The second function, `nutrition_log_items_rev_trg()`, fails the same way as soon as the meal has an item: it updates `nutrition_logs` | measured, half a fix at a time |
| F6 | Over all triggers of the public tables these two are the only AFTER DELETE functions with the caller's rights that touch a table | live, `pg_trigger` and `pg_proc` |
| F7 | 27 of 67 live accounts have a meal | live |
| F8 | The check that was to cover it stood in `supabase/tests/nutrition_slot_rpc_live_verify.sql` as a step by hand; nothing says it was done. The file runs as the owner, who may do everything | the file, `a6c4e2` |

## 3. The change

Both functions begin, before anything else, with

```sql
IF current_user = 'supabase_auth_admin' THEN
  RETURN NULL;
END IF;
```

The depth guard goes, for it guards nothing. The question about a missing user stays: it is what lets the owner delete an account from the SQL editor. Two `CREATE OR REPLACE FUNCTION`, no table, row, right, policy or trigger is touched. The text waits in `supabase/local/drafts/account_delete_with_meals.sql`; the bodies of migration 181 stand at its end as the way back.

Why the role's name is enough: the sign-in service writes no meal, item or marker in any other statement than the cascade of a deleted user. Its other statements touch the `auth` tables, and the trigger that makes a new user's rows runs with the owner's rights. Nobody can become that role: not a signed-in user, not our server, not the owner (tried, five roles).

**The price:** the name, read from the live log on 2026-12-25. If Supabase ever deletes users under another role, the fault is back for everybody with a meal. The person sees it (the deletion is refused); we do not hear of it until the alert of OI-753 is live. GitHub's sign-in service changes only when somebody raises the version of the Supabase tool in the workflow, and then the check below notices; the live one is not watched by anything else. Until OI-753 is live, which comes before the store launch, only test accounts can meet it.

**Weighed and not taken**

| Instead | Why not |
|---|---|
| Owner's rights for the two functions | Works too (measured), and needs no role's name. But then every user's write to a meal's item runs past the policies of `nutrition_logs`, held only by the policy of the item (today it does hold: a stranger's `log_id` is refused before the trigger runs), for the sake of one statement of one role that has nothing to do in these functions. The first draft of this plan said that a user could reach a stranger's meal this way: wrong, corrected after the first review |
| Rights on our tables for the sign-in service's role | Works too (measured: the question about the missing user comes before the marker's insert). But a platform role gets rights on the users and their meals that it has no other use for, and a new table with such a trigger would need the same again |
| `delete-account` deletes the meals first | A second place that must know the order; every other way to delete a user stays broken |
| `pg_trigger_depth() >= 1` | True for every trigger: nobody would leave a marker again |

## 4. What keeps it that way

`scripts/ci/delete_account_check.py`, a step of the required job "Supabase Integration Tests" on every pull request. On the throwaway database with the live structure it

1. signs made-up users in and gives three of them a row in every table that hangs on a user, by every link, in every schema of ours, read from the structure (52 tables today): a new table is in without a line of code, and one whose columns refuse a plain value stops the check and says what it needs. One user gets a value in every column that may stay empty, links to other tables included (377 of 395 take one; fewer than nine in ten and the check fails); the other two get the required columns only. A trigger may act on either;
2. shows the other side of the two functions, as the signed-in user and as our server: a food added raises the meal's revision, a meal taken away leaves its marker;
3. deletes the full and the bare user through the sign-in service, as `delete-account` does: 200, no row left that hangs on them, no table that names them anywhere (one that is meant to is entered in `MAY_NAME`, with the reason), each row went or stayed without a name as its link says, the third user has lost nothing;
4. deletes the third one as the owner, as the SQL editor does.

The rows are written with triggers and links switched off, so they say nothing about what the app's own triggers make of a write. What the check does not show either: a trigger that acts on one particular value (a status, a number above a limit); two rows of one kind that matter to each other; what a password sign-in does not make at the sign-in service (a second factor, the identity of a Google sign-in, which is how most people come in); and the function `delete-account` itself, which does not run here. A column that names a user without a link to one stops the check: such a row would outlive the account (one is meant to, in `account_deletion_log`).

`test/contracts/account_delete_with_meals_test.dart` says what stands in the newest text of the two functions; `test/contracts/ci_integration_job_on_pr_test.dart` that the step is there, that it cannot fail softly, that the check ends red when one thing does not hold, and that it refuses an address which is not this machine.

**Breaks** (local, each alone, `docs/diagnoses/2026-12-25-account-with-meals-cannot-be-deleted-c752d4.md`): 34 cases, all of them again after the code review. Nineteen faults are red, among them the five that the two reviews built and an earlier form of the check let pass (a trigger that asks for an optional column, a table in another schema, a trigger on a session; a trigger for the empty case, a trigger for an optional link). Four tables the check cannot fill stop it with a sentence that says what to do. Ten harmless new tables stay green, and so does the unbroken structure. Ten more breaks, of the check's own end, of its look at the addresses and of the step that calls it, each make a test red.

## 5. Order of the live step

Project `dedsavbjuwgarrhphgnl`, confirmed before the first call. The two functions are told by the md5 of `prosrc`, which is the text between the `$$` with both line breaks:

| Function | live now (migration 181) | after the apply (the draft) |
|---|---|---|
| `nutrition_log_items_rev_trg` | `1f8613db96e3b1ce2e801721c1b451d4` | `7fd734cd41906b24a4b4003ee0c7cc38` |
| `nutrition_logs_tombstone_trg` | `96593e66b0a80e8ae930a85161a9049c` | `6629fa948761a9fa9cef6403d797ca4b` |

```sql
SELECT p.proname, md5(p.prosrc), p.prosecdef, p.proconfig, p.proacl::text, pg_get_userbyid(p.proowner) AS owner,
  (SELECT string_agg(t.tgname || ' ' || t.tgenabled::text, ', ' ORDER BY t.tgname) FROM pg_trigger t WHERE t.tgfoid = p.oid) AS triggers
FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('nutrition_log_items_rev_trg', 'nutrition_logs_tombstone_trg') ORDER BY 1;
```

1. This branch green with the draft, two reviews, the code review.
2. The founder's go for this one change.
3. `sh scripts/mint_migration.sh account_delete_with_meals`; the draft goes byte for byte (`cmp`) into `supabase/migrations/<n>_account_delete_with_meals.sql`. The question above: both md5 of the middle column, `prosecdef` false, `proconfig` `search_path=public`, triggers `O`; the whole answer is kept for step 5. **Another md5: stop**, somebody changed the functions, nothing is applied.
4. `apply_migration` with that text, as one call. If the tool refuses it, the founder pastes the file into the SQL editor of the dashboard. No lock on a table (measured: a write to an item while the change was open took 1 ms). A write at that second may meet the old text in one trigger and the new one in the next; for a user both do the same. PostgREST reads the structure again, as after every change of a function.
5. The question again: both md5 of the right column, everything else as kept in step 3. **Otherwise the way back.** Then the three test accounts of 2026-12-25 that were refused (their names and sign-ins are not in the repository). The first one, over the app's own interface: a food added raises the meal's revision by one, a meal taken away leaves its marker; it logs a meal again, so that it still is an account with meals, and deletes itself through the app's function: 200, no row left. **A refusal: stop**; the other two are not tried, for every try erases files and counts against the five an hour (OI-753). Then the second and the third.
6. Same commit: the migration, `backups/applied_migrations.json` (its `cloud_version` read with `list_migrations`), the draft deleted, the migration's row in `docs/sot_registry.yaml` (concept `nutrition_slot_sync`), the diagnosis `fixed`, OI-752 closed. `supabase/local/live_structure.sql` stays: the local database applies this migration after it.

**Done** 2026-12-26, 06:55 IST, after the founder's "Ok": migration 225. Live since 2026-12-26 06:55 IST (migration 225): a meal deleted over the interface left its marker, then three test accounts with meals deleted themselves, 200 each, no row left. Their meals held no single foods, and the one food added by hand was refused for a wrong column name in the script, so the trigger on the foods is proven on the throwaway stack only (the same text, by md5).

**Way back:** the text at the end of the file. It brings the fault back and nothing else; only on the founder's word.

## 6. What this does not do

- `delete-account` erases the user's files and cancels their subscription before the step that failed, and a refusal is reported to nobody: OI-753, with a function deploy of its own.
- Who was refused since 23 November is not known: `account_deletion_log` holds successes only. The app is in no store and every account is a test account.

## 7. Reviews

**Plan review 1** (2026-12-26, with the draft; 3 P2, 9 P3; `docs/plan-reviews/delete-account-with-meals.md`). The change itself stood. Two of the reasons in section 3 were wrong and are corrected; the check is wider and says what it does not show.
**Plan review 2** (2026-12-26, with the finished diff on a throwaway stack; 3 P2, 8 P3). The SQL again: no edit. Two faults the wider check still let pass and four harmless tables it refused: rebuilt with a full and a bare user. Section 5 holds the values, the question and the points where to stop.
**Code review** (2026-12-26, at 540eeef72; 2 P2, 6 P3, no false alarm; `docs/reviews/540eeef72-review.md`). The SQL again: no edit. The question of section 5 did not run as it stood (a missing cast): it has been run on the throwaway stack now, before and after the change. The check could have been made to pass by one edit without a test noticing.
