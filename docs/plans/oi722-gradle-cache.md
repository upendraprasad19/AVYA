# The app build on GitHub keeps the files of a new plugin (OI-722)

Status: v4, 2026-12-25, after two plan reviews, the trial on GitHub (last three sections) and the code review (`docs/reviews/a2e568d0c-review.md`). Tier M by path (`.github/workflows/test.yml`, `platform`). One CI job; no app code, no server, no migration.

## What is wrong
`Build Check (APK)` is a job every merge waits for. On 2026-12-24 and 25 it ran 66 times and failed 4 times (6 in 100), each time with the same line: `Could not GET 'https://repo.maven.apache.org/maven2/io/ktor/ktor-bom/3.2.2/ktor-bom-3.2.2.pom'. Received status code 429`. Nothing in the app had changed; a rerun passes. Each costs about 8 minutes, a rerun and somebody who looks.

- **Writer of the stored copy:** `actions/setup-java@v6` with `cache: 'gradle'`. Its key is the hash of the repository's own Gradle files; it saves only when no copy has that key. The copy in use was saved on 2026-11-21 04:50 UTC (3,014 MB).
- **What the copy lacks:** `patrol` 4.11.0 reached `main` eighteen minutes later (05:08 UTC) and asks for `io.ktor:ktor-bom:3.2.2` in its own Gradle file, which lies in the pub cache. No Gradle file of this repository changed, so the key stayed and the copy was never made again. Every run fetches those files, and Maven Central refuses now and then. Measured on GitHub (section "The trial"): 130 files are not in that copy, and the log of a build that starts from it has 197 lines of downloads and "not here" answers that a build from a complete copy does not have.
- **Why not only a new key** (the open issue's own fix, `cache-dependency-path` with `pubspec.lock`): setup-java starts a new key from nothing ("No restoreKeys is set"). The first run would then fetch the whole graph, 3 GB from the same servers that refuse a run now over a handful of files, and every later change of `pubspec.lock` again.

## The change
In the job `build-check`:
1. `setup-java` loses `cache: 'gradle'`; two steps of `actions/cache/restore@v6` take its place, one for `/home/runner/.gradle/caches`, one for `/home/runner/.gradle/wrapper`.
2. The key of the downloads holds the versions of Flutter and Java and the hash of the Gradle files, the Gradle properties AND `pubspec.lock`. With no copy under that key it starts from the newest copy under `gradle-caches-`; the first time from the one setup-java saved (GitHub matches a copy by key prefix and by the path, taken relative to the job's folder, so the path is the one setup-java used). So a plugin bump fetches the new files only.
3. **`main` alone saves**, on a push, after a green build, and only when its exact key was not there. GitHub holds 10 GB for the repository (9.5 GB in use when this was planned, 5.9 GB at the second review, about 9 GB with the new copy) and a copy saved by a pull request can be read by that pull request only: five Dependabot pull requests would push out what everybody uses.

Not changed: the build itself, its 20 minutes, its name (a required check), the other jobs. A missing or refused copy costs time and never fails the job, as before.

**What stays:** the run on `main` after a plugin bump still fetches the new files and can meet a 429; a pull request with a bump fetches them on each of its runs until it is merged. How a copy that is carried on grows over many bumps is not measured: in the trial it became smaller (3,014 to 2,646 MB with 130 files more), probably because Gradle clears old files at the end of a build. The way to start clean is another prefix than `gradle-caches-`. If that clearing still runs while the copy is packed, the save can fail; that is a warning, no copy is saved, and the next run on `main` does it again.

## Proof
- `test/contracts/ci_gradle_cache_test.dart`: the key's files and its two versions (read from the job's own steps), every older copy it may start from, the same path and key in both steps, main alone saves and only after the build, nothing that would fail the job over a missing copy or let a failed build reach the save, setup-java without a cache of its own. The older pin in `ci_workflow_concurrency_test.dart` asks for the new steps.
- **On GitHub, before the merge:** the trial, below. It cannot show the words that ship (another prefix, no condition on `main`): the test holds those, and the first two runs on `main` show them.
- After the merge: the run on `main` says "Cache saved with key: gradle-caches-flutter..."; the run after it finds the exact key.
- Breaks of the test, 14 at the end, each reddens it: a third cache step, the restores before the checkout, `enableCrossOsArchive`, another machine, `GRADLE_USER_HOME`, a save on another event, `lookup-only`, and: `pubspec.lock` out of the key; another Flutter in the key than in the job; each of the older copies gone; `fail-on-cache-miss`; `continue-on-error` on the build; another path in one of the steps; the save without the condition on `main`; without the condition on the hit; before the build; `cache: 'gradle'` back.

## The way back
Revert the commit: setup-java finds its own copy again as long as GitHub still holds it (a copy nobody reads for 7 days goes), else it makes a new one.

## Plan review 1 (one seat without context, read only): needs-changes, 0 P0, 0 P1, 2 P2, 8 P3
It measured what the first run depends on: the hash GitHub makes of the path is the one both stored copies carry, the older key is a true prefix of the live one, and a pull request may read main's copies.
- **P2**, the key did not see the Flutter version, so a Flutter bump could bring the same fault back: Flutter and Java stand in the key, and the test compares them with the job's own steps.
- **P2**, the test held the first older copy only: it holds all four now, and that nothing fails the job over a missing copy or lets a failed build reach the save.
- **P3**: the wrapper starts from its own older copies first; two wrong words in a comment; the trial got its third run. The key no longer hashes `*.versions.toml`, `versions.properties` and `buildSrc`, which setup-java did: this repository has none. The open issue says the push needs a permission this server lacks; it has had it since 2026-12-24. The save runs while Gradle's helper processes may still live, as setup-java's did. How far Gradle itself clears old files out of a copy that is carried on was not measured; the prefix is the way to start clean.

## The trial (2026-12-25, runs 51756856457 and 51757860809 of this pull request, taken out again)
One build with the prefix `gradle-try-` and saving allowed on the pull request; a temporary workflow then ran the same build once from each copy, each under a key that no copy has.

| Starts from | Lines about the network in the build's log | Files that were not in the copy | Build |
|---|---|---|---|
| setup-java's copy of 2026-11-21 | 197 different ones. The log shows the first 120: 59 times "not here" (the other servers are asked first), 61 downloads, all 61 from `repo.maven.apache.org` | 130, in 56 modules: `io.ktor` 3.2.2 (`ktor-bom` among them), `kotlinx-serialization`, `kotlinx-io`, `slf4j`, `uiautomator` | green |
| the copy that the first trial build saved from it | 0 | 0 | green |

So a new key starts from an older copy, setup-java's included; what is missing is fetched once and saved; and the next build needs no server at all. The old copy holds 19 other `io.ktor` folders, so "is there an `io.ktor`?" was the wrong question; the file that failed four times, `ktor-bom-3.2.2.pom`, is not in it. Not run: a build under an exact key (the same action and the same files as the second line).

## Plan review 2 (another seat, read only, after the trial): converged, 0 P0, 0 P1, 0 P2, 7 P3
It read the code of the actions and the logs of the trial: nothing in the new steps turns a green build red, two saves at once cannot happen (runs on `main` queue), and `main` is never left without a copy. **Taken:** the size of a copy and the save that can fail, the numbers of the store, what GitHub matches, 197 lines and not requests, `lookup-only` in the test and a word there on when its pins change. **Not taken:** the runner's system in the key: the job runs on `ubuntu-latest` alone, and setup-java's copy carries `Linux-x64` in its name. The Flutter version in the key is outside `check_ci_flutter_version.dart`; the new test compares it with the job's own step, so a bump that forgets it is red.
