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

Both functions begin with

```sql
IF current_user = 'supabase_auth_admin' THEN
  RETURN NULL;
END IF;
```

The depth guard goes, for it guards nothing. The question about a missing user stays: it is what lets the owner delete an account from the SQL editor. Two `CREATE OR REPLACE FUNCTION`, no table, row, right, policy or trigger is touched. The text waits in `supabase/local/drafts/account_delete_with_meals.sql`; the bodies of migration 181 stand at its end as the way back.

Why the role's name is enough: the sign-in service writes no meal, item or marker in any other statement than the cascade of a deleted user. Its other statements touch the `auth` tables, and the trigger that makes a new user's rows runs with the owner's rights.

**Weighed and not taken**

| Instead | Why not |
|---|---|
| Owner's rights for the two functions | The item function updates the meal that `log_id` names. With the owner's rights a signed-in user could raise the revision of a stranger's meal and empty its `entries` by writing an item with that id: the item's own policy checks the item, not that update |
| Rights on our tables for the sign-in service's role | A platform role gets rights it has no other use for, and the marker's insert would then fail on the link to the user who is gone |
| `delete-account` deletes the meals first | A second place that must know the order; every other way to delete a user stays broken |
| `pg_trigger_depth() >= 1` | True for every trigger: nobody would leave a marker again |

## 4. What keeps it that way

`scripts/ci/delete_account_check.py`, a step of the required job "Supabase Integration Tests" on every pull request. On the throwaway database with the live structure it

1. gives two made-up users a row in every table that hangs on a user, by every link, read from the structure (52 tables today): a new table is in without a line of code, and one whose columns refuse a plain value stops the check until it has one;
2. shows the other side of the two functions, as the signed-in user and as our server: a food added raises the meal's revision, a meal taken away leaves its marker;
3. deletes one user through the sign-in service, as `delete-account` does: 200, no row left that hangs on them, no table that names them anywhere, a row that the structure keeps is there without a name, the other user has lost nothing;
4. deletes the other one as the owner, as the SQL editor does.

`test/contracts/account_delete_with_meals_test.dart` says what stands in the newest text of the two functions; `test/contracts/ci_integration_job_on_pr_test.dart` that the step is there and cannot fail softly.

**Breaks** (local, each alone, checked to have applied): the live text (red at the deletion), the marker half alone, the item half alone (both red at the deletion), the item guard for everybody and for all but the app (red at the revision), the marker guard for everybody and for all but the app (red at the marker), the question about a missing user gone (red at the owner's deletion), a new table that refuses a deletion by a link to the user, and one by a link to a template (red at the deletion). Ten of ten. A new table that keeps its row without a name is green, as it should be.

## 5. Order of the live step

1. This branch green with the draft, two reviews, the code review.
2. The founder's go for this one change.
3. `sh scripts/mint_migration.sh account_delete_with_meals`; the draft goes byte for byte (`cmp`) into `supabase/migrations/<n>_account_delete_with_meals.sql`; before it: the two functions live equal migration 181's (`pg_get_functiondef`), nothing else is running.
4. `apply_migration` with that text. No lock on a table; a request that runs at that second ends with the old text.
5. After it: both functions live equal the file, `prosecdef` false, `proconfig` `search_path=public`, the rights unchanged. Then the three test accounts that were refused delete themselves through the app's function: 200 three times, no row left.
6. Same commit: the migration, `backups/applied_migrations.json`, the draft deleted, the migration's row in `docs/sot_registry.yaml` (concept `nutrition_slot_sync`), OI-752 closed.

**Way back:** the text at the end of the file. It brings the fault back and nothing else; only on the founder's word.

## 6. What this does not do

- `delete-account` erases the user's files and cancels their subscription before the step that failed, and a refusal is reported to nobody: OI-753, with a function deploy of its own.
- Who was refused since 23 November is not known: `account_deletion_log` holds successes only. The app is in no store and every account is a test account.
