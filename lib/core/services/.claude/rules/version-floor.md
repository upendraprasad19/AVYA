---
paths:
  - "version_floor.dart"
---

# The oldest Android build we support

## Rules

| Rule | What it says |
|---|---|
| Only an answer of this run may close the app | `VersionFloor` reads `app_version_policy` with the public key, no user session and no `RequestGate`. No answer, no row, junk or an unknown own build = open, and nothing is kept on the phone: without a network nobody can update. Never cache the floor. |
| The must-update screen lies over the app, not in it | `MustUpdateGate` (`lib/shared/widgets/must_update_gate.dart`) stands in `MaterialApp.builder` with the app always as the first child of one tree; Back is answered by its own observer, registered before the router's. It never creates `activeWorkoutProvider` (`ref.exists` first) and waits for a running workout. |

How it is used: `docs/operations/VERSION_FLOOR.md`. Tests `test/services/version_floor_test.dart`, `test/widgets/must_update_gate_test.dart`, `test/sql/app_version_policy_local.sh`.
