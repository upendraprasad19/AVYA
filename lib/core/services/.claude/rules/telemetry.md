---
paths:
  - "error_telemetry.dart"
  - "telemetry/**"
  - "sync/telemetry_resend_queue.dart"
  - "sync/sync_resilience.dart"
  - "sync_service.dart"
---

# Telemetry re-send queue

## Single-source-of-truth contracts

| Concept | Writer (this dir) | Reader entry point |
|---|---|---|
| `telemetry_resend_queue` (OI-559, `8c53f1`) | `sync/telemetry_resend_queue.dart` `TelemetryResendQueue.enqueue`, called from `_reportSyncFailure`'s catch with an origin (`captureOrigin`: account, signed-out flag, UTC time, version, retry count) read BEFORE any await. Entries keep `id`, `op_type`, redacted `error`, real `error_code`, `queued_at`, `uid`, `signed_out`, `client_version`, `retry_count` | `drainTelemetryQueue` -> `drain` (single flight, each id once, fresh read before every change): an entry leaves ONLY on an answer that is a Map with `ok` true and no `rate_limited`; 400/413/500 moves it to index 0 (three per pass), any other failure keeps it and stops; another account's entry is kept and skipped; nothing is dropped for failing. The re-send posts directly (`_sendQueuedReport`), never through `_reportSyncFailure`, with text cleaned again at send. Sign-out clears the queue on purpose. Kill switch `disable_telemetry_resend_fix` (removal OI-560). Tests `test/sync/telemetry_resend_queue_behavioral_test.dart`, `telemetry_resend_sync_service_behavioral_test.dart` |
