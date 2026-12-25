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
| `log_client_error_payload` | client `ErrorTelemetry.recordNonFatal` POSTs to `log-client-error` Edge Function (rate-limit 100→2000/window, `next_window_at` signal, HIGH_PRIORITY_OP_TYPES bypass) | `client_errors` Postgres table + audit queries. APK Test #16.1 / D silent-drop fix. |
