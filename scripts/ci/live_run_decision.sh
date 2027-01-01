#!/usr/bin/env bash
# May the live tests run for this pull request? Used by the `decide` job of .github/workflows/live-integration.yml.
# Plan: docs/plans/strict-tier-part2.md U3.
#
#   BASE=<rev> HEAD_SHA=<sha> BRANCH=<name> bash scripts/ci/live_run_decision.sh
#
# A catastrophic change is tested on GitHub before its review, and the live project must not see it before that review.
# Writes `run=true` (below catastrophic, or its accepted reviews cover the exact code) or `run=false` (they do not) to
# $GITHUB_OUTPUT. When that cannot be decided the step fails: no live run, and the red job blocks the merge.
set -euo pipefail

out="$(mktemp)"
rc=0
# Never `dart run`: it would resolve packages, and the script needs none.
dart scripts/review_binding.dart --base "$BASE" --head "$HEAD_SHA" --branch "$BRANCH" > "$out" 2> "$out.err" || rc=$?

# Names in a pull request can start with `::`, which the runner reads as a command: no line starts with their text.
cat "$out" "$out.err" | tr -d '\r' | sed 's/^/| /'

case "$rc:$(tail -n 1 "$out")" in
  "0:binding: not-strict"|"0:binding: ok") run=true ;;
  "1:binding: refused") run=false ;;
  *) echo "the review state could not be read (exit $rc): no live run"; exit 1 ;;
esac
echo "run=$run" >> "$GITHUB_OUTPUT"
echo "live run: $run"
