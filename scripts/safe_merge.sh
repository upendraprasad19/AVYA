#!/usr/bin/env sh
# scripts/safe_merge.sh <branch> [extra git-merge args...]
#
# Wraps `git merge --no-ff` for the ONE integration step that had no wrapper
# at all before Unit 3c (discipline-tooling-hardening, 2026-08-03) --
# safe_commit.sh and safe_push.sh already guard commit/push, and
# git_safety_hook.dart actively DENIES a raw `git commit`/`git push` that
# bypasses them. Verified by reading git_safety_hook.dart directly rather
# than assuming: it has NO clause for `git merge` at all -- not a recognized-
# and-exempted integration op, just an absence of any check, so a raw
# `git merge --no-ff <branch>` in primary has always been unguarded. That is
# exactly the moment "is local main caught up with origin/main" matters most
# -- a merge onto a stale local main can silently drop or conflict with work
# that already landed on origin/main.
#
# CLAUDE.md §4.13: this IS the integration step primary exists for. Detection
# uses the SAME two git invocations as
# scripts/check_commit_from_worktree.dart (--git-dir vs --git-common-dir,
# both --path-format=absolute) and the SAME normalization before comparing
# (lowercase + backslash-to-slash + strip trailing slash -- see `_norm`
# below, a shell port of that file's `_norm()`). Round-1 review finding #12:
# an earlier version claimed this "mirrors exactly" while doing a raw
# string compare with no normalization -- true only by coincidence on this
# machine's paths. One deliberate divergence, stated rather than silently
# copied: on an UNRESOLVABLE git-dir, the Dart gate fails OPEN (never wedge
# a routine commit on a git introspection hiccup) but this script fails
# CLOSED (refuses to merge) -- landing on main is high-stakes enough here to
# warrant the stricter default, unlike a gate that runs on every commit.
#
# Concurrency: acquires the shared scripts/_git_lock.sh lock around the
# fetch-compare-merge sequence -- in primary this resolves to the shared
# common git-dir, so it also blocks a concurrent safe_commit.sh/safe_push.sh/
# safe_merge.sh integration attempt from a different session. See that
# file's header for the 2026-08-03 incident this whole unit closes.
#
# Usage: sh scripts/safe_merge.sh <branch> [extra git-merge args...]
#   Extra args pass straight through to `git merge --no-ff` (e.g. -m "custom
#   subject") -- round-1 review finding #13: this repo's dominant merge
#   convention is `Merge branch 'X' — <description>` (90 of the last 443
#   first-parent merges on main, including all of the last 20), which this
#   script could not produce without this passthrough.
#
#   Round-2 review blocking #2: the first version of this passthrough
#   collapsed extra args into ONE string (`EXTRA_ARGS="$*"`) and re-expanded
#   it UNQUOTED at the call site -- which word-splits on whitespace, so a
#   multi-word `-m` message (this repo's own dominant convention, quoted
#   above) got shredded into many separate argv tokens and git failed
#   outright ("branch - not something we can merge"). Reproduced live by the
#   round-2 reviewer; none of this script's own tests exercised the path
#   (all 4 call it with just a branch name), so it shipped broken. Fixed by
#   keeping the extra args as REAL, separate positional parameters (`shift`
#   then `"$@"`, properly quoted) instead of flattening and re-splitting
#   them -- the standard POSIX-sh-correct pattern, and simpler than the
#   broken one. safe_push.sh had the identical latent flaw (same
#   EXTRA_ARGS="$*" pattern) -- fixed there too, same commit, since its
#   typical single-token extra args (-u, --tags) happened not to trigger it
#   but the underlying bug was the same.

set -u

BRANCH="${1:-}"
if [ -z "$BRANCH" ]; then
  echo "usage: sh scripts/safe_merge.sh <branch> [extra git-merge args...]" >&2
  exit 2
fi
shift 1

REPO_ROOT="$(git rev-parse --show-toplevel)"
if [ -z "$REPO_ROOT" ]; then
  echo "[safe_merge] FAILED: git rev-parse --show-toplevel returned empty (not a git repo?)." >&2
  exit 1
fi
cd "$REPO_ROOT" || { echo "[safe_merge] FAILED: cd \"$REPO_ROOT\" failed." >&2; exit 1; }

# Shell port of check_commit_from_worktree.dart's `_norm()`:
# p.replaceAll('\\','/').replaceAll(RegExp(r'/+$'), '').toLowerCase();
_norm() {
  printf '%s' "$1" | tr '\\' '/' | sed 's:/*$::' | tr '[:upper:]' '[:lower:]'
}

# Primary-vs-linked-worktree detection (--path-format=absolute so this is
# correct from any cwd, including a subdirectory of primary).
GIT_DIR_ABS="$(git rev-parse --path-format=absolute --git-dir 2>/dev/null)"
GIT_COMMON_DIR_ABS="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
if [ -z "$GIT_DIR_ABS" ] || [ -z "$GIT_COMMON_DIR_ABS" ]; then
  echo "[safe_merge] FAILED: could not resolve git-dir/git-common-dir." >&2
  exit 1
fi
if [ "$(_norm "$GIT_DIR_ABS")" != "$(_norm "$GIT_COMMON_DIR_ABS")" ]; then
  echo "[safe_merge] FAILED: this is a LINKED worktree, not primary." >&2
  echo "  safe_merge.sh is the integration step -- CLAUDE.md §4.13 reserves" >&2
  echo "  merging into main for the PRIMARY worktree (the shared main folder)," >&2
  echo "  not a linked worktree. Run this from:" >&2
  echo "    cd \"$REPO_ROOT\"" >&2
  exit 1
fi

. "$REPO_ROOT/scripts/_git_lock.sh"
git_lock_acquire "safe_merge" || exit 1

CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")"
if [ "$CURRENT_BRANCH" != "main" ]; then
  echo "[safe_merge] FAILED: current branch is '$CURRENT_BRANCH', not 'main'." >&2
  echo "  safe_merge.sh only merges INTO main. Checkout main first:" >&2
  echo "    git checkout main" >&2
  exit 1
fi

echo "[safe_merge] fetching origin/main..."
if ! git fetch origin main --quiet; then
  echo "[safe_merge] FAILED: git fetch origin main failed -- refusing to merge" >&2
  echo "  onto a base that could not be freshness-checked." >&2
  exit 1
fi

LOCAL_MAIN_SHA="$(git rev-parse main)"
REMOTE_MAIN_SHA="$(git rev-parse origin/main)"
if [ "$LOCAL_MAIN_SHA" != "$REMOTE_MAIN_SHA" ]; then
  BEHIND_COUNT="$(git rev-list --count main..origin/main 2>/dev/null || echo "?")"
  AHEAD_COUNT="$(git rev-list --count origin/main..main 2>/dev/null || echo "?")"
  if [ "$BEHIND_COUNT" != "0" ]; then
    echo "[safe_merge] FAILED: local main is behind origin/main by $BEHIND_COUNT commit(s)." >&2
    echo "  local  main = $LOCAL_MAIN_SHA" >&2
    echo "  remote main = $REMOTE_MAIN_SHA" >&2
    echo "  Merging onto a stale base risks silently dropping or conflicting with" >&2
    echo "  work that already landed on origin/main. Pull first:" >&2
    echo "    git pull origin main" >&2
    exit 1
  fi
  echo "[safe_merge] NOTE: local main differs from origin/main (ahead=$AHEAD_COUNT, behind=0) -- not stale, proceeding."
fi

# ---------------------------------------------------------------------------
# PRE-MERGE bpass-verdict PRECHECK (2026-08-30) -- ADVISORY, never blocking.
#
# `check_plan_review_record_exists.dart` reads the plan-review record's
# `bpass_review:` file AT THE MERGE COMMIT and hard-fails CI when its verdict
# is not `accepted`. That means a `verdict: pending` review is unfixable by any
# LATER commit -- the merge commit's content is what CI reads -- so the repair
# is a full merge unwind (`git reset --hard` to the pre-merge sha, fix on the
# branch, re-merge). That happened on 2026-08-30 and cost exactly that.
#
# The existing precheck in git_safety_hook.dart is push-shaped, so it fires
# only AFTER the merge, when the cheap fix has already become the expensive
# one. This runs the same question one step earlier, where the fix is a
# one-line edit on the branch.
#
# ADVISORY BY CONSTRUCTION, deliberately matching the hook's own reasoning
# (round-2 N1 there): this must never wedge the one path that lands work on
# main. Every failure mode below -- unreadable record, missing field, absent
# file, no record at all -- falls through silently. CI remains the
# authoritative gate. It only ever prints.
#
# ⚠ READS THE BRANCH'S TREE, NOT THE WORKING DIRECTORY (B-pass finding 1).
# The first version used `[ -r "docs/plan-reviews/$BRANCH.md" ]`, a working-tree
# read -- and this script runs ON MAIN, BEFORE the merge, where that file does
# not exist yet: the record is authored and committed on the FEATURE BRANCH.
# Confirmed against real history: `git cat-file -e a7a254b8^1:docs/plan-reviews/
# profile-phase-fixes.md` -> absent from main's side, present only via the
# branch parent. So the check silently matched nothing on every real
# invocation -- a no-op shipped as a guard against no-ops. Its own three tests
# passed only because their fixture committed the record onto MAIN, a shape the
# real workflow never produces. `git show "$BRANCH:<path>"` is the same
# read-from-a-rev pattern the gate already uses (`readAt` in its `_validateRecord`,
# and `gitBlobAt` in scripts/version_bump_git_lib.dart), and is the reason that gate
# does not have this bug.
#
# ⚠ SLUG, NOT RAW BRANCH NAME (B-pass finding 3). The record filename is
# `plan_review_record_lib.dart`'s `recordSlug()`: strip a leading `origin/`,
# then map every `/` -> `-`. A raw `$BRANCH` interpolation asks for
# `docs/plan-reviews/claude/foo.md`, which exists under no workflow, so the
# check would stay inert for every slash-containing branch -- and `claude/*` is
# a live convention here. Shell port below, matching this file's own precedent
# of porting `_norm()` from the Dart side.
# The three shapes below MIRROR the CI gate's own three rejections
# (the anti-fabrication block of the gate's `_validateRecord`), and that parity is the
# point: a precheck that covers fewer shapes than the gate it previews is
# silent exactly where a merge is about to fail. Round-1 review confirmed
# empirically that the first version warned on ONLY the third shape --
# the one requiring someone to have gotten the linkage RIGHT and merely left
# the verdict unset -- while staying silent on the two likelier operator
# errors (no `bpass_review:` field at all; a field naming a file that was
# never committed). Both merged with zero output.
#
# `refs/heads/` is explicit (round-1 finding 4): a TAG sharing the branch's
# name otherwise wins git's ref precedence silently. That ambiguity also
# affects the pre-existing `git merge --no-ff "$BRANCH"` below, which is out
# of this change's scope and left alone deliberately rather than widened into
# an unreviewed behaviour change to the merge itself.
_warn_bpass() {
  echo "[safe_merge] WARNING: $_REC claims 'bpass: accepted' but $1" >&2
  echo "  CI reads that record AT THE MERGE COMMIT, so merging now means the" >&2
  echo "  only repair is unwinding this merge. Fix it on '$BRANCH' FIRST." >&2
  echo "  (Advisory only -- proceeding. CI is the authoritative gate.)" >&2
}

# ⚠ The `bpass:` capture below is `\([a-z_]*\)`, while the CI gate's `field()`
# captures `(.+)` and trims (round-2 review P3). Both agree on `accepted`, the
# only value this repo uses. They could diverge on a hedge containing a
# character outside `[a-z_]` (`accepted-ish`): the shell reads `accepted` and
# proceeds, the gate reads the whole string and rejects. Left as-is rather than
# widened, because the divergence is SAFE in the only direction it can go —
# this precheck is advisory, so the worst case is a spuriously silent preview
# of a record CI will reject anyway, never a merge that CI would have passed.
# Recorded so the next reader does not have to re-derive that it is harmless.
_REC_SLUG="$(printf '%s' "$BRANCH" | sed 's#^origin/##' | tr '/' '-')"
_REC="docs/plan-reviews/${_REC_SLUG}.md"
_REC_CONTENT="$(git show "refs/heads/${BRANCH}:${_REC}" 2>/dev/null || true)"
if [ -n "${_REC_CONTENT:-}" ]; then
  _BPASS_CLAIM="$(printf '%s\n' "$_REC_CONTENT" | sed -n 's/^bpass:[[:space:]]*\([a-z_]*\).*/\1/p' | head -1)"
  if [ "${_BPASS_CLAIM:-}" = "accepted" ]; then
    _BPASS_FILE="$(printf '%s\n' "$_REC_CONTENT" | sed -n 's/^bpass_review:[[:space:]]*\([^[:space:]]*\).*/\1/p' | head -1)"
    if [ -z "${_BPASS_FILE:-}" ]; then
      # Shape 1 (gate: "requires a bpass_review: field naming a file").
      _warn_bpass "names no 'bpass_review:' file."
    else
      _BPASS_CONTENT="$(git show "refs/heads/${BRANCH}:${_BPASS_FILE}" 2>/dev/null || true)"
      if [ -z "${_BPASS_CONTENT:-}" ]; then
        # Shape 2 (gate: "<path> does not exist at <rev>"). Typo, or the
        # review file was written but never committed on this branch.
        _warn_bpass "its 'bpass_review: $_BPASS_FILE' does not exist on '$BRANCH'."
      elif ! printf '%s\n' "$_BPASS_CONTENT" | grep -qE '^verdict:[[:space:]]*accepted[[:space:]]*$'; then
        # Shape 3 (gate: "does not contain `verdict: accepted` (line-anchored)").
        # The anchors are load-bearing and mirror the gate's own multiLine
        # `^verdict:\s*accepted\s*$`: unanchored, a hedged value such as
        # `accepted_pending_signoff` would read as clean acceptance -- the
        # "fabricated acceptance" the gate exists to block.
        _warn_bpass "$_BPASS_FILE does not carry a line-anchored 'verdict: accepted'."
      fi
    fi
  fi
fi
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# ABSENT-RECORD PRECHECK (OI-181, 2026-09-19) -- ADVISORY; every failure path
# stays silent. The bpass precheck above opens with `[ -n "$_REC_CONTENT" ]`,
# so a branch with NO record at all was the one shape it could never see --
# and that is the shape that has cost a merge unwind three times (2026-08-30;
# dcb94a93 on 2026-09-10; 0768a0ce on 2026-09-19, whose repair 8ffe28fb
# authored the record after the fact).
#
# Mirrors check_plan_review_record_exists.dart (the merge loop's `tier < account`
# skip and the "has no plan-review record" rejection in `_validateRecord`): a record is
# required iff the branch's blast-radius is >= account. Three-dot (merge-base)
# because the merge commit does not exist yet; refs/heads/ on BOTH sides
# because a same-named tag resolves first (see the tag test in
# test/scripts/safe_merge_test.dart); --no-renames mirrors the gate's diff flag, and
# quotePath=false keeps non-ASCII names readable for the tier classifier (this is an
# ADVISORY tier estimate; the gate itself now reads NUL-separated paths, `diffPathsBetween`
# in scripts/version_bump_git_lib.dart, diagnose 34e764). The gate's bare-VERSION-BUMP exemption IS
# mirrored since OI-275 batch B2 (2026-10-11): a branch whose merge-base..tip change
# is a bare bump is told it needs no record, via scripts/version_bump_range.dart
# (the same rangeIsVersionBump the gate runs). Before B2 this block warned a bump
# branch about a record the gate did not exempt it from either (0768a0ce was a
# version bump and the gate failed it: OI-222); the gate now exempts it and this
# advisory agrees. The DEPENDABOT manifest-only exemption is still deliberately
# NOT mirrored (bot branches do not go through safe_merge.sh).
#
# Residues, stated: this fires only on the safe_merge.sh path (`gh pr merge`
# and a raw `git merge` bypass it); an `origin/foo` spelling is silent (same
# as the bpass precheck -- refs/heads/origin/foo does not exist); and the
# classifier's SECURITY DEFINER content rule reads the WORKING TREE
# (blast_radius_content_rules_lib.dart:58-62), so pre-merge a branch's
# SECURITY DEFINER migration classifies `platform`, not `catastrophic` --
# still >= account, the warning fires, but the tier it prints can understate.
if [ -z "${_REC_CONTENT:-}" ] \
   && git rev-parse --verify --quiet "refs/heads/${BRANCH}" >/dev/null 2>&1 \
   && [ -r "$REPO_ROOT/scripts/blast_radius_from_diff.dart" ] \
   && [ -r "$REPO_ROOT/docs/blast_radius.yaml" ]; then
  _PRE_DART="dart"
  if [ -r "$REPO_ROOT/scripts/_dart_bin.sh" ] && sh -n "$REPO_ROOT/scripts/_dart_bin.sh" 2>/dev/null; then
    . "$REPO_ROOT/scripts/_dart_bin.sh" || true
    _PRE_DART="$(resolve_dart_bin 2>/dev/null || echo dart)"
    # OI-483: both sites below retry the dart run native-assets race, silently (they discard stderr).
    DART_BIN="$_PRE_DART"; type use_dart_race_retry >/dev/null 2>&1 && use_dart_race_retry || true; _PRE_DART="$DART_BIN"
  fi
  # --ignore-submodules=none: plain `git diff` honours a `.gitmodules` `ignore = all` the branch itself
  # may carry and would drop a gitlink move from this list (B-pass F1 of OI-275 B2, diagnose 34e764
  # instance 5) - the same flag the gate's own path reader passes (version_bump_git_lib.dart).
  _PRE_PATHS="$(git -c core.quotePath=false diff --no-renames --ignore-submodules=none --name-only "refs/heads/main...refs/heads/${BRANCH}" 2>/dev/null || true)"
  _PRE_TIER=""
  if [ -n "$_PRE_PATHS" ]; then
    # Same preamble-tolerant extraction as the TIER pipeline in pre-push.sh: `dart run` may
    # prepend a "Running build hooks..." banner on the SAME line, so match the
    # token anywhere (-oE), never anchored.
    _PRE_TIER="$(printf '%s\n' "$_PRE_PATHS" \
      | "$_PRE_DART" run scripts/blast_radius_from_diff.dart - 2>/dev/null \
      | grep -oE 'Blast-radius: (feature|account|platform|catastrophic)' \
      | tail -1 | awk '{print $2}' || true)"
    if [ -z "${_PRE_TIER:-}" ]; then
      # Bad news vs no news: paths changed but the classifier produced nothing.
      echo "[safe_merge] NOTE: could not classify '$BRANCH' (classifier produced no tier) -- the absent-record precheck is inconclusive, not clean." >&2
    fi
  fi
  case "${_PRE_TIER:-}" in
    account|platform|catastrophic)
      # OI-275 batch B2 (mirrors OI-222): CI's keystone gate EXEMPTS a merge whose net change
      # is a bare version bump (scripts/version_bump_git_lib.dart rangeIsVersionBump), so
      # warning a bump branch that it needs a record is noise that trains the reader to skim
      # past the real warning. Three-dot like the classification above: merge-base..branch is
      # what the merge would bring. Every failure path falls through to the warning (fail
      # closed): a missing CLI, an unresolvable merge base, a non-bump, or an erroring dart
      # all leave `_PRE_BUMP` empty. Exit 0 of the CLI is the ONLY thing that silences it.
      # Plain `dart <file>`, not `dart run`: the CLI has only relative imports, and `dart run`
      # fails in a checkout whose pubspec.yaml lacks an SDK lower bound (verified).
      _PRE_BUMP=""
      _PRE_BASE="$(git merge-base "refs/heads/main" "refs/heads/${BRANCH}" 2>/dev/null || true)"
      if [ -n "$_PRE_BASE" ] && [ -r "$REPO_ROOT/scripts/version_bump_range.dart" ] \
         && "$_PRE_DART" scripts/version_bump_range.dart "$_PRE_BASE" "refs/heads/${BRANCH}" >/dev/null 2>&1; then
        _PRE_BUMP=1
      fi
      if [ -n "$_PRE_BUMP" ]; then
        # Wording is deliberately conditional: this asks about merge-base..tip (the branch's own net
        # change), the gate asks about <merge>^1..<merge> (the net change against main's tip AT THE
        # MERGE, including anything the merge itself writes resolving a conflict). They agree unless
        # the merge writes content of its own (B-pass F6 of OI-275 B2).
        echo "[safe_merge] NOTE: '$BRANCH' is a bare version bump (blast-radius=$_PRE_TIER) -- CI's keystone gate exempts a bare bump by content, so no plan-review record is needed, unless the merge itself writes content (a conflict resolution): the gate judges the merge commit's net change against main." >&2
      else
        echo "[safe_merge] WARNING: '$BRANCH' is blast-radius=$_PRE_TIER (>= account) but has NO plan-review record at $_REC on that branch." >&2
        echo "  CI's keystone gate reads the record AT THE MERGE COMMIT, so merging now means the" >&2
        echo "  only repair is unwinding this merge (it cost exactly that on 2026-08-30, 2026-09-10 and 2026-09-19)." >&2
        echo "  Write docs/plan-reviews/${_REC_SLUG}.md on '$BRANCH' FIRST (CLAUDE.md §4.12.3)." >&2
        echo "  (Advisory only -- proceeding. CI is the authoritative gate.)" >&2
      fi
      ;;
  esac
fi
# ---------------------------------------------------------------------------

# STRICT CHANGES (docs/plans/strict-tier-ci-first.md) -- BLOCKING, unlike the two prechecks above. A catastrophic branch
# merges only when its accepted code review and Hermes report cover its exact code; what cannot be judged is refused. The
# branch is judged as git would merge it; extra arguments (-s, -X) can make another merge, and safe_push.sh judges the
# merge commit itself before it leaves this machine. A strict branch that conflicts with main is synced in its own worktree first.
_BIND_DART="dart"
if [ -r "$REPO_ROOT/scripts/_dart_bin.sh" ] && sh -n "$REPO_ROOT/scripts/_dart_bin.sh" 2>/dev/null; then
  . "$REPO_ROOT/scripts/_dart_bin.sh" || true
  _BIND_DART="$(resolve_dart_bin 2>/dev/null || echo dart)"
fi
if ! "$_BIND_DART" "$REPO_ROOT/scripts/review_binding.dart" --base HEAD --head "$BRANCH" --branch "${BRANCH#origin/}" >&2; then
  echo "[safe_merge] REFUSED: '$BRANCH' is a strict change without accepted reviews of its exact code, or that could not be judged (see above)." >&2
  exit 1
fi

echo "[safe_merge] main is caught up with origin/main ($LOCAL_MAIN_SHA). Merging '$BRANCH'..."

LOG="$(mktemp 2>/dev/null || echo "/tmp/safe_merge_$$.log")"
BEFORE_HEAD="$(git rev-parse HEAD 2>/dev/null || echo "")"

# Redirect, never pipe -- $? below is git's own exit code (feedback_git_
# landing_verification.md's masked-exit-code class, same as safe_commit.sh).
# "$@" (not a flattened/re-split string) preserves each extra arg as its own
# token -- see the round-2 fix note in this file's header.
git merge --no-ff "$BRANCH" "$@" > "$LOG" 2>&1
GIT_EXIT=$?

cat "$LOG"

AFTER_HEAD="$(git rev-parse HEAD 2>/dev/null || echo "")"

if [ "$GIT_EXIT" -ne 0 ]; then
  echo "" >&2
  echo "[safe_merge] FAILED (git exit $GIT_EXIT) -- see output above. HEAD unchanged ($BEFORE_HEAD)." >&2
  rm -f "$LOG"
  exit "$GIT_EXIT"
fi

if [ "$AFTER_HEAD" = "$BEFORE_HEAD" ]; then
  echo "" >&2
  echo "[safe_merge] FAILED: git reported exit 0 but HEAD did NOT advance ($BEFORE_HEAD)." >&2
  echo "  Possibly an already-up-to-date merge (branch fully contained in main)." >&2
  rm -f "$LOG"
  exit 1
fi

echo ""
echo "[safe_merge] OK -- HEAD advanced $BEFORE_HEAD -> $AFTER_HEAD."
git log -1 --oneline
rm -f "$LOG"
exit 0
