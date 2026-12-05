---
bug_id: c4e9a1
date: 2026-12-01
batch: gate50-pattern-decode
status: fixed
blast_radius: platform
symptom: >
  Gate 50 (scripts/check_reader_manifest_complete.dart) and Gate 8
  (scripts/check_naming_audit.dart) read the forbidden_legacy_patterns of
  docs/sot_registry.yaml without decoding YAML escapes. The registry writes a
  regex backslash as a YAML-escaped backslash, so `log\\['x'\\]` compiled to
  "log\" plus a one-character class: 29 of the 34 patterns could never match
  the code they forbid. It surfaced only as a FALSE POSITIVE (the Landing
  3d-iii manual text "they log\n" matched). Decoded, the patterns found 8
  hidden hits, one of them a real user-visible bug (d2f7b8, the Profile water
  dot). Gate 8 also read only `{ pattern, reason }` entries (every entry with
  allow_files was invisible to it) and skipped a bad regex with a warning.
concept: >
  forbidden_legacy_patterns: a registry rule is read exactly as YAML means
  it, by one shared reader; a value that does not decode or a regex that does
  not compile fails the gate, never passes silently.
sot_registry_entry: >
  none: gate tooling (the registry's forbidden_legacy_patterns blocks are the
  data both gates read).
writers:
  - { file: docs/sot_registry.yaml, method: "forbidden_legacy_patterns entries (34 brace-form on origin/main, 33 after the reps pattern was retired; four were written with single backslashes, at pre-change lines 678 / 1089 / 4765 / 4766 (4779 / 4780 for the last two after this change), rewritten)", line: 678 }
readers:
  - { file: scripts/forbidden_patterns_lib.dart, method: "extractForbiddenPatterns / decodeYamlDoubleQuoted / ForbiddenPatternEntry.compile (new, the ONE reader)", line: 131 }
  - { file: scripts/check_reader_manifest_complete.dart, method: "main phase 1 (was _readQuoted, raw text, RegExp.escape fallback)", line: 47 }
  - { file: scripts/check_naming_audit.dart, method: "main step 1 (was its own regex over the whole file, no allow_files, WARN + continue on a bad regex)", line: 54 }
  - { file: test/contracts/naming_audit_test.dart, method: "the Gate 8 mirror (same regex, silent continue)", line: 47 }
hive_key_prefix: "none: tooling"
hive_key_formula: "none"
sync_methods: none
restore_methods: none
cloud_table: none
cloud_columns: none
contract_test_path: test/scripts/forbidden_patterns_lib_test.dart
related_bugs: [d2f7b8, e2b7d4]
recurrence: >
  Class "a gate that never fired" (memory feedback_verify_gate_fires_before_allowlisting:
  a gate whose regex never matched the code it was meant to block). Same lesson:
  a rule read from a data file needs an end-to-end case (the rule against a real
  sample of the code it forbids), not only a parser test. The new test has one
  per sampled pattern over the REAL registry.
ist_handling: >
  Not applicable: tooling.
cross_account_guard: >
  Not applicable.
provider_invalidations: >
  None.
telemetry_op_types: >
  None.
forbidden_patterns_checked: >
  Measured inventory (plan review R1, recounted on the file): 37 `pattern:` lines
  = 34 brace-form entries in forbidden blocks + 2 block-form `pattern: |` entries
  (~10782, ~10877; no gate evaluates them, noted) + 1 prose line. Escapes present:
  only YAML-escaped backslashes, except the four single-backslash values, now
  rewritten so they decode to exactly today's regex. No `\"`, no `\n`/`\t`, no
  single-quoted values; reason / allow_files / key_prefix hold no backslash.
proposed_fix: >
  scripts/forbidden_patterns_lib.dart reads every entry decoded (an escape other
  than a backslash or a quote throws, naming the line), with its allow_files;
  compile() throws on a bad regex (no RegExp.escape fallback, no WARN+continue).
  Gate 50, Gate 8 and the Gate 8 mirror use it; Gate 8 gains allow_files.
  The 8 hidden hits: H1 fixed (d2f7b8); H2/H3/H5/H8 allow_files with reasons
  (edit sheet -> editLog canonicalises; the repair migrator; a one-shot service
  migrator; the slot-sync merge, not a user delete); H4 the `best_single_set_reps`
  pattern retired (stale premise: the edit sheet writes it; the read is a
  fallback after the per-set max), the `best_single_set_duration` reason
  corrected and the pattern kept; H6/H7 the deprecated shim's callers allowed
  until OI-554.
regression_test_planned: >
  test/scripts/forbidden_patterns_lib_test.dart (new: decoding, strict escapes,
  extraction with allow_files, compile errors, a hit outside / not inside
  allow_files, and the REAL registry: every pattern compiles and seven sampled
  patterns match real samples of the code they forbid);
  test/contracts/naming_audit_test.dart (the mirror on the lib);
  test/contracts/reader_manifest_exhaustiveness_test.dart (runs Gate 50).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "gates and registry; the one lib/ defect the decoded rules found is d2f7b8" }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "Tooling." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "None." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "None." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "None." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "Gate 50 scans supabase/functions too: no hit there under the decoded patterns." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "Tooling." }
impact_analysis: >
  Gates only, plus the water fix (d2f7b8). From now a registry rule either
  works or fails the commit. Gate 8 runs in /build-apk: it now reads 33 entries
  (was 24, entries with allow_files were skipped) and honours allow_files.
---

# Gate 50 and Gate 8 read their forbidden patterns undecoded

Plan: `docs/plans/gate50-pattern-decode.md` (rounds R1-R2); record `docs/plan-reviews/gate50-pattern-decode.md`.

## What was measured

- A copy of Gate 50 with the values decoded (scratchpad probe) reported 8 FAIL blocks; the first plan listed 7 because a
  `^FAIL` grep missed a line prefixed by build-hook output, and review R1 found the eighth by reading the code
  (`sync_nutrition.dart:866`). Lesson recorded: count the tool's own lines (`grep -c`), never an anchored subset.
- The four single-backslash registry values made the strict decoder fail the real registry at once (line 678), as review
  R1 predicted; rewritten.
- I first wrote that Dart compiles a `RegExp` lazily and added a forced first match; the mutant removing it stayed green.
  The constructor throws on a bad pattern (Gate 8's own warning came from its constructor `try`), so the line was dead and
  is removed: an equivalent mutant, recorded.
- Gate 8 after the change: 33 patterns checked (was 24).

## Mutations (rule 21)

| # | Mutant | Tests red |
|---|---|---|
| G1 | decoder returns the raw text | 10 |
| G2 | `\"` not decoded | 1 |
| G3 | an unknown escape kept instead of thrown | 2 |
| G4 | the forced first match in `compile()` removed | 0 (equivalent: removed) |
| G5 | the `sync_nutrition.dart` allow_files entry removed | 2 |
| G6 | the Gate 8 mirror ignores allow_files | 1 |
| G7 | a rewritten value back to single backslashes | 3 |

Test files run: the five named in `regression_test_planned` plus the water tests of d2f7b8 (29 tests).

## B-pass folds

One context-blind seat on `c6bb145e` (review `docs/reviews/gate50-pattern-decode-bpass.md`, closure
`docs/audit/gate50-pattern-decode-bpass.closure.yaml`): no P0/P1, 3 P2, 1 P3, all folded.

- **F1:** Gate 8's own allow_files skip and its FormatException exit had no test: the mirror
  (`test/contracts/naming_audit_test.dart`) was a hand copy of the loop, so the script's skip could be deleted with
  every test green. Now Gate 8 and the mirror call ONE function, `scanForbiddenPatterns` in
  `scripts/forbidden_patterns_lib.dart` (path allow-list callback, each entry's allow_files, the comment-line skip),
  and `test/scripts/check_naming_audit_spawn_test.dart` runs the script against a synthetic root (exit 0 for hits only
  in allow_files or the script's path list, 1 for a hit outside them, 1 naming the line for a value that does not
  decode). Gate 8 moves off `grandfathered` in the ledger.
- **F2:** the line reader's escape skip, the single-quoted `''` and an entry line with no quoted pattern were untested,
  and that last one was SKIPPED silently. It now throws naming the line; tests for each, for empty allow_files items,
  for a comment at indent 0 or 2 inside a block; the real-registry count is exact (every brace-form entry line yields
  one entry), was `>= 30`.
- **F3:** the signed-out water test passed without its `<anon>` branch (the service gave the floor anyway); it now
  seeds a 3500 ml override first.
- **F4:** the four rewritten values' line numbers are stated as pre-change.

| # | Mutant | Red |
|---|---|---|
| F1a | the scan ignores an entry's allow_files | 4 |
| F1b | Gate 8 drops its path allow-list | 1 (spawn) |
| F1c | Gate 8 does not catch the FormatException | 1 (spawn) |
| F1d | the scan reports comment lines | 1 |
| F2a | the double-quoted escape skips one character | 1 |
| F2b | the single-quoted `''` skips one character | 1 |
| F2c | an entry with no quoted pattern skipped again | 1 |
| F2d | empty allow_files items kept | 1 |
| F2e | comment lines inside a block not skipped | 1 |
| F3 | the `<anon>` branch of `waterTargetProvider` removed | 1 |

Baseline of the four files: 27 green.

## Delta seat (on the fold `af456ea0`)

Converged: no P0/P1; `scanForbiddenPatterns` is the replaced loop (order, skips, line numbers, report, exit codes);
the new throw cannot trip on the 33 entries; the spawn test uses the sibling's layout (`runSpawnAsync`). Folded:
- **DF1 (P2):** the report format was unpinned (the PASS line's file count and the 20-hit cap could change with every
  test green). The spawn test now asserts `(1 patterns checked across 2 files)` and, with 21 hits, 20 listed and
  `... and 1 more.`.
- **DF2 (P3):** the path allow-list was still two hand lists; it is now `gate8AllowedPathFragments` /
  `gate8PathAllowed` in the lib, used by the script and the mirror.
- **DF3 (P3):** stated here: Gate 50 keeps its own phase-1 loop on purpose. It strips comments (block comments too),
  compiles single-line, scans `supabase/functions` as well as `lib`, has no path list and reports one hit per file.
  Only `allow_files` is shared with Gate 8. Moving it onto the shared scan would change what it blocks; none of the
  differences is a defect today (the one pattern with `$` escapes it).

| # | Mutant | Red |
|---|---|---|
| M14 | the PASS line's file count printed as 0 | 1 (spawn) |
| M15 | the report lists 1 hit, not 20 | 1 (spawn) |
| DF2 | the shared path allow-list empty | 1 |
