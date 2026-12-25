# The app build on GitHub keeps the files of a new plugin (OI-722)

Status: v1, 2026-12-25. Tier M by path (`.github/workflows/test.yml`, `platform`). One CI job; no app code, no server, no migration.

## What is wrong
`Build Check (APK)` is a job every merge waits for. On 2026-12-24 and 25 it ran 66 times and failed 4 times (6 in 100), each time with the same line: `Could not GET 'https://repo.maven.apache.org/maven2/io/ktor/ktor-bom/3.2.2/ktor-bom-3.2.2.pom'. Received status code 429`. Nothing in the app had changed; a rerun passes. Each costs about 8 minutes, a rerun and somebody who looks.

- **Writer of the stored copy:** `actions/setup-java@v6` with `cache: 'gradle'`. Its key is the hash of the repository's own Gradle files; it saves only when no copy has that key. The copy in use was saved on 2026-11-21 04:50 UTC (3,014 MB).
- **What the copy lacks:** `patrol` 4.11.0 reached `main` eighteen minutes later (05:08 UTC) and asks for `io.ktor:ktor-bom:3.2.2` in its own Gradle file, which lies in the pub cache. No Gradle file of this repository changed, so the key stayed and the copy was never made again. Every run fetches those files, and Maven Central refuses now and then.
- **Why not only a new key** (the open issue's own fix, `cache-dependency-path` with `pubspec.lock`): setup-java starts a new key from nothing ("No restoreKeys is set"). The first run would then fetch the whole graph, 3 GB from the same servers that refuse a run now over a handful of files, and every later change of `pubspec.lock` again.

## The change
In the job `build-check`:
1. `setup-java` loses `cache: 'gradle'`; two steps of `actions/cache/restore@v6` take its place, one for `/home/runner/.gradle/caches`, one for `/home/runner/.gradle/wrapper`.
2. The key of the downloads is the hash of the Gradle files, the Gradle properties AND `pubspec.lock`. With no copy under that key it starts from the newest copy under `gradle-caches-`; the first time from the one setup-java saved (GitHub matches a copy by key prefix and by the path as written, so the path is the one setup-java used). So a plugin bump fetches the new files only.
3. **`main` alone saves**, after a green build, and only when its exact key was not there. GitHub holds 10 GB for the repository (9.5 GB in use) and a copy saved by a pull request can be read by that pull request only: five Dependabot pull requests would push out what everybody uses.

Not changed: the build itself, its 20 minutes, its name (a required check), the other jobs. A missing or refused copy costs time and never fails the job, as before.

**What stays:** the run on `main` after a plugin bump still fetches the new files and can meet a 429; a pull request with a bump fetches them on each of its runs until it is merged. A copy grows a little with each bump, because old files stay in it; the way to start clean is another prefix than `gradle-caches-`.

## Proof
- `test/contracts/ci_gradle_cache_test.dart`: the key's files, the start from an older copy, the same path and key in both steps, main alone saves and only after the build, setup-java without a cache of its own. The older pin in `ci_workflow_concurrency_test.dart` asks for the new steps.
- **On GitHub, before the merge**, with one commit on this branch that is taken back afterwards: prefix `gradle-try-`, saving allowed on the pull request, and a line that lists `io.ktor` in the restored copy. Run 1: starts from setup-java's copy (its key is printed), no `io.ktor` in it, green, saves. Run 2: exact key, `io.ktor` there, green. Then the commit is reverted and the two trial copies are deleted.
- After the merge: the run on `main` saves; the run after it finds the exact key.
- Breaks of the test, each must redden: `pubspec.lock` out of the key; the restore key gone; another path in one of the steps; the save without the condition on `main`; without the condition on the hit; before the build; `cache: 'gradle'` back.

## The way back
Revert the commit: setup-java finds its own copy again as long as GitHub still holds it (a copy nobody reads for 7 days goes), else it makes a new one.
