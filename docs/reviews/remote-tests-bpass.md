---
reviewed_at: 2026-12-24T14:32:57+05:30
staged_against: 38706d0abdc3c4a994ba57f8255a5e717bca5103
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 8
verdict: accepted
---

# Code Review - remote-tests (PR 639, head 38706d0ab)

Method: read the whole diff; copy of the branch in a shared clone under the scratchpad (`bpass639/c1`, `flutter pub get` done); real Flutter 3.41.4;
the runner itself run with `--allow-here` against probe tests I wrote there; 24 mutants of my own against the branch's tests. Nothing was
started on GitHub, nothing was written to the branch or any other work tree.

## Finding 1 - P1 - guard_without_its_mirror (false `caught` from a flaky test)
- **file:line:** scripts/run_mutants_lib.dart:246-253 (the proof is "failed in the first run AND again in the second"), scripts/run_mutants.dart:274
- **claim:** `caught` does not prove the break caused the failure. A counted test that fails by chance with probability p fails twice with p squared, and it passed in the baseline and in the control with (1-p) squared, so it is counted. With p = 0.5 about a quarter of all such mutants is "caught" with no relation to the break. There is no run of the failing suite on the UNBROKEN code after the failure to show the test is not just red.
- **verification:** real Flutter, runner with `--allow-here`: one test `expect(Random().nextBool(), isTrue)`, eight mutants that change only a string constant in an unrelated `lib/` file. Result of one run: caught f1, f3, f6, f8; survived f2, f4, f5, f7 (4 of 8 "caught" for a file no test reads). A second run of the same spec ended `error: every test fails when a mere comment is added` because the control happened to fail: the same flake, hitting the other safeguard by luck. The repository has known flaky tests (memory index: "Known test/CI flakes"). With up to 90 mutants one flaky counted test is enough for a false `all-caught` to be unlikely only by luck, and the notes line names the test, but `result: all-caught` is the line people act on.
- **suggested-fix:** after a counted failure survives the second run, run the SAME failing suites on the restored (unbroken) code, twice; if the test fails there once, the verdict is `survived` with the note "fails without the break". Three runs with the identical failure message is the weaker alternative.
- **status:** fixed: the files that failed twice run once more on the restored code; a test that is red there is no proof (`survived`, with the reason). The remaining chance is stated in the plan.

## Finding 2 - P1 - guard_without_its_mirror (false `caught` from state that grows between runs)
- **file:line:** scripts/run_mutants.dart:228-275 (baseline, control, then every mutant and its second run all run in ONE checkout)
- **claim:** Anything a test leaves behind (a counter, a ledger file, a Hive or temp directory under the checkout or a fixed path, a generated file) is seen by every later run. The control is run once, early, so a test that starts failing at the third run passes baseline and control, then fails for every later mutant, and the second run fails too. The control only protects against a fault that is already there at run 2.
- **verification:** real Flutter: a test that appends a line to a ledger file and fails once the file has 3 lines. Three mutants on an unrelated file: u1 survived (run 3 passed), u2 and u3 `caught` (runs 4 to 7 failed twice). The unrelated mutants were "caught" by the 4th and 5th run.
- **suggested-fix:** same as finding 1 (rerun the failing suites on unbroken code; with leaked state it fails there too). Also cheap: run the control a second time after the last mutant and mark the whole shard `error` when it no longer matches the first control.
- **status:** fixed by the same run; e2e test with a test that starts to fail after two runs.

## Finding 3 - P2 - guard_without_its_mirror (a text pin counts as `caught`; the comment control does not detect it)
- **file:line:** scripts/run_mutants_lib.dart:208-209, docs/plans/remote-tests.md section 2 verdict table, docs/architecture/hooks.md "What counts as caught"
- **claim:** The control appends a comment at the END of the file. A test that reads the broken file as text (source pin, line-window pin, `contains('x > 5')`) passes the control and fails any mutant, so a mutant protected by presence only is `caught`. CLAUDE.md rule 21 says source-grep tests count for PRESENCE only; the tool turns them into the same word as a behavioural catch. For `.ts`, `.js` (no compile check) any `caught` can only come from a Dart test reading the text (Dart cannot run TypeScript), so every `caught` of those is a text pin, and a garbage `to` that is not valid TypeScript is also `caught`; the only sign is the note "not compiled here".
- **verification:** real Flutter: `lib/zz/probe.dart` with `int g(int x) => x * 2;` and no test calling `g`; one test `File('lib/zz/probe.dart').readAsStringSync()` `contains('x * 2')`. Mutant `x * 2` to `x * 3`: verdict `caught`, note `test/zz/pin_test.dart|source pin on g|1`. Against the unbroken behaviour nothing protects `g`.
- **suggested-fix:** when a counted failing test's file mentions the broken file's path or basename (read from the test source, plus `File(`/`readAs`), print `caught (reads the file as text)` and make `all-caught` require behavioural catches, or a separate word `caught-text`. For `.ts`/`.js` use that word always. Document in hooks.md that `caught` is "some test noticed", not "behaviour is protected".
- **status:** fixed in part, on purpose: TypeScript is refused. For Dart and shell the answer names every failing test file that mentions the broken file, and hooks.md says that `caught` means noticed. No separate verdict: a test that RUNS a script names it as well, so the word would be wrong as often as right.

## Finding 4 - P2 - blast_radius_mismatch (a red mutants run on the head commit holds the merge for good; docs say it never blocks)
- **file:line:** scripts/run_mutants.dart:67 (`exit(... ? 0 : 4)`), .github/workflows/mutants.yml:98-99, scripts/safe_pr_merge_lib.dart:223-257, docs/architecture/hooks.md ("A finished run is green whatever its verdicts, so it never blocks"), docs/plans/remote-tests.md section 2
- **claim:** A dispatch run attaches its check-runs to the branch head commit. A shard that ends `error` (baseline test red or flaky, a missing file, `from` no longer once) exits 4, the job is red, and `safe_pr_merge` refuses on any other red check. It judges the latest check of each NAME: the names contain the shard count (`Mutants shard 3/6`), so a later run with a different spec size does not replace the red one; only a re-run of the same size, or a new commit, clears it. A `cancelled` run (job limit, a person) is "not a result" and also holds. The documented "it never blocks" is false for the failure case.
- **verification:** read `_namedJobs`/latest-per-name logic (safe_pr_merge_lib.dart:215-262) and `plan` step names in the workflow. Not run against GitHub.
- **suggested-fix:** either make the shard job green on a runner `error` (write the error into the report and `exit 0`; `check` already turns it into `result: error`), or document the red-check rule and the way out (new commit) in hooks.md.
- **status:** fixed: a shard that could not work is green and says why in its report; `result: error` is the answer. hooks.md states what still holds a merge back and the way out.

## Finding 5 - P2 - function_exception_swallow (the time budget counts from process start, not from job start)
- **file:line:** scripts/run_mutants.dart:27,116,250
- **claim:** `clock` starts when the runner process starts, after checkout, flutter set-up, `pub get`, index build and artifact download (a cold Flutter cache can take 5 to 10 minutes). The start test `clock.elapsed + 2*limit + 3 min > 55` assumes the job begins at minute 0, so a last mutant can be started with only 60 - 55 - setup minutes of margin, and the margin is 3 minutes plus 5 minus setup. With a cold cache and two long runs the job limit (60) can be hit: GitHub then cancels the job; the report is kept (written after every mutant, upload `if: always()`), so the answer is `error` and a cancelled check is left on the head commit (finding 4).
- **verification:** read; I did not make the real runner exceed 60 minutes.
- **suggested-fix:** give the runner the job start (`GITHUB_RUN_STARTED`-like env or the step start time written by a first step) or lower `_jobMinutes` to 45; `--job-ms` already exists as the seam.
- **status:** fixed: the first step of the job notes the time and the runner counts from there.

## Finding 6 - P3 - writer_reader_drift (the wait loop does not bind the reports to the final attempt)
- **file:line:** scripts/remote_mutants.dart:140-165
- **claim:** `runs/<id>` reports the latest attempt; `gh run download` takes artifacts of the run, which after "re-run failed jobs" can contain reports of an earlier attempt next to the new one (same commit, same spec, so the answer is still right) but `run_attempt` is never read, and `head_sha` is the only binding. If upload-artifact refuses the second upload of the same name, the older report of a red shard would be judged under a green final conclusion; `runProblem` catches a report with `error` set and a missing name, so this stays a P3.
- **verification:** read; not run.
- **suggested-fix:** print and require `run_attempt` equal to 1 (or record it), refuse otherwise.
- **status:** fixed: a second attempt overwrites the report of the first.

## Finding 7 - P3 - guard_without_its_mirror (compile check for shell scripts uses `sh -n`, not the script's own shell)
- **file:line:** scripts/run_mutants.dart:181
- **claim:** two scripts in `scripts/` have a bash shebang. `sh -n` is dash on the runner: a break that is invalid bash but valid dash is `caught` by a spawning test (not `didNotCompile`), and bash syntax that dash rejects makes every mutant of that file `didNotCompile` (fail-safe, but useless). Today `sh -n` accepts both bash scripts, so only the first case is open.
- **verification:** `head -1 scripts/*.sh | sort | uniq -c` (2 bash, 21 sh); `sh -n` on the two is clean. Not mutated.
- **suggested-fix:** read the shebang and use `bash -n` for bash.
- **status:** fixed: a script whose first line names bash is read by bash.

## Finding 8 - P3 - guard_without_its_mirror (the workflow shape test does not pin the verdict job's `if:` or the `|| true`)
- **file:line:** test/contracts/mutants_workflow_shape_test.dart, .github/workflows/mutants.yml:119,134
- **claim:** removing `!cancelled() &&` from the verdict job's `if:` (mutant p4) and removing `|| true` after the `cp` (mutant p5) reddened 0 tests. Both are close to harmless (the run is red anyway), so P3; but the plan counts every guard as mutated.
- **verification:** mutants p4 and p5 below.
- **suggested-fix:** add the two lines to the shape test, or drop the guards.
- **status:** fixed: both are pinned and red when removed.

## Checked and found sound (so the next reader does not redo it)
- Report parsing with the real Flutter 3.41.4, a test file with: `retry: 2` (one testStart, final result), `print('{"type":"done",...}')` and `stdout.writeln` of JSON (print events are wrapped; stdout never reaches the file), a failure in `tearDown` (counted as failed), a test that times out (failed), group names (in the name), two tests with one name (indexes 1 and 2). All gave the expected keys through `parseReport`.
- Injection: the spec reaches the runner through `env` and a file only, the matrix is built from numbers, `file` is limited to `[A-Za-z0-9_./+-]` under three roots without `..`, the runner and its lib are excluded by prefix, permissions are `contents: read`, no secret, `persist-credentials: false`. A fork pull request runs with a read-only token and no secret; it can change the runner, as it can change `test.yml`.
- Restore: bytes written with flush, read back and compared, restored again in `finally` of `go`; CRLF, BOM-less decode and exit handling are covered by the e2e test. A job killed by GitHub leaves a dirty runner only.
- Time of each test run and the process-group kill: read, the stub-based e2e test shows the grandchild dies; I did not re-probe `setsid` on a runner whose step is a group leader (the caller of `setsid` is never the leader here).
- `check_ci_flutter_version.dart`: reads every `.yml`/`.yaml`, strips full-line comments, requires set-ups equal to single-quoted pins; mutants p1 and p2 reddened tests; `build-apk.md` pins both `gh run list` calls and the `.opencode` mirror carries the same text (grep).

## My mutants (24, none taken from plan section 8 on purpose; each confirmed applied by a single exact match; "red" is the number of tests that failed)
Library tests (`run_mutants_lib_test`): m1 skipped counted as passed: 2 red. m2 "no test ran" ignores passed tests: 1. m3 counted set = union instead of intersection: 2. m4 shard assignment `<=`: 2. m5 overlap-allowing duplicate check in applyMutant: 1. m6 `from == to` check removed: 1. m7 second run ignored: 2. m8 name list not sorted: 1. m9 relative `loading` path alternative removed: 0 (the alternative is not reachable with real Flutter paths; equivalent). m10 `startsWith('{')` guard replaced: 0 (equivalent, jsonDecode already skips). m11 no line end before the control: 1. m12 `maxShards` 60: 0 (equivalent, 90/15 = 6).
Runner and CLI (`run_mutants_e2e_test`, `remote_mutants_e2e_test`): n1 importers not read: 1. n2 analyze only the broken file: 1. n3 second run replaced by the first report: 1. n4 `return code ?? 0`: 0 (equivalent, `code` is never null there). n5 `head_sha` check removed: 1. n6 `conclusion` check removed: 1. n7 public-repository check removed: 1.
Gate and workflow: p1 set-ups not counted: 3. p2 tolerance of one set-up without a pin: 3. p3 job limit 60 to 50: 1. p4 `!cancelled()` removed: 0 (finding 8). p5 `|| true` removed: 0 (finding 8).
Real-Flutter false-`caught` attempts: findings 1, 2 and 3 (three of three succeeded).

## What I did NOT check
- Nothing ran on GitHub: the real runner image, `setsid` as a non-leader in an Actions step, `actions/*@v7/v8` versions, artifact layout of `download-artifact` without a name, `workflow_run_id` in the dispatch answer (`return_run_details`), `--pattern` of `gh run download`, upload-artifact name clash on a re-run, and how GitHub treats `always()` steps after a job timeout.
- A wide run (many test files, a 10 minute limit, 60 minute job). No mutant of mine used a real repository test suite beyond the six test files of this branch.
- `part`/generated files under the compile check beyond reading the regex; analyzer errors that exist already (read: fail-safe, `didNotCompile`).
- Disk-full and read-only checkout during restore.
- `test/scripts/remote_mutants_e2e_test.dart` line by line, the `.opencode` mirror test, `docs/naming_conventions.md`, `spawn_env_manifest` registration.
- Whether `gh repo view` without `-R` can pick another remote than `origin` in a session with several remotes.

## Founder triage notes
Triaged by the session that owns the branch, 2026-12-24: all eight taken; 17 new mutants on the fixes, all red.

## Tuning entry
- **2026-12-24** - blast-radius platform - 8 findings; 0 false_alarm; tuning: none (new class for this skill: a mutation tool's `caught` needs a negative control that is repeated after the failure, on the unbroken code, because a flaky or state-growing test passes a one-time control).
