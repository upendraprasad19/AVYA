---
paths:
  - "_shared/purge_user_storage.ts"
  - "_shared/user_owned_buckets.ts"
  - "delete-account/**"
  - "log-client-error/**"
---

# Account deletion and the client error log

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `delete_account_rate_limit` | `consume_quota('delete_account', <hourly bucket>)` at the TOP of `delete-account/index.ts`, 429 on `-1` | none (hard gate). Fails OPEN on a `consume_quota` error (DPDP §17 erasure must not be blocked) — the OPPOSITE of `verify_payment_rate_limit` (`.claude/rules/payments.md`). Pin: `delete_account_rate_limit_writer_to_reader_test.dart`. |
| `account_delete_refused` (OI-753, `c753b1`) | `delete-account/refused.ts` `watchDeletion`: a critical `alerts` row when a deletion the user confirmed does not happen: the sign-in service refused it, anything threw before the account was gone, or it has not ended after 140 seconds. A second one that says the same of the same user in 24 hours is a `warn`. After a `not_finished` the outcome is told as well, and the outcome, an end or a refusal that was told, settles that row. `left_behind`: the account is gone, but a subscription may run on or files are left. It carries the user's id, the request, the step it stopped at, what was done before (subscription, Google Play, files as numbers) and the error's short code, never a message or a path. An error of the last step is checked first (`whereIsUser`: only `user_not_found` is gone; still there counts only after an answer of the service itself): the line can drop after the deletion went through | The admin page and `alert-critical-notify` (a message to the operator, only when that channel is set up). A report that fails or hangs never changes the user's answer and holds it for nine seconds at most (eighteen after the 140). A function killed for memory or computing time writes nothing. Files are erased BEFORE the account on purpose: cut off between the two, the owner can still try again. Tests: `delete-account/refused_test.ts`. |
| `log_client_error_payload` | client `ErrorTelemetry.recordNonFatal` POSTs to `log-client-error` Edge Function (rate-limit 100→2000/window, `next_window_at` signal, HIGH_PRIORITY_OP_TYPES bypass) | `client_errors` Postgres table + audit queries. APK Test #16.1 / D silent-drop fix. |
