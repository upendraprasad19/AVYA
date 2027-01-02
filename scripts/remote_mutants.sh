#!/usr/bin/env sh
# scripts/remote_mutants.sh <spec.json>
#
# Runs deliberate breaks ("mutants") of the CURRENT branch's pushed code on GitHub's machines and prints which ones a test
# noticed (docs/plans/remote-tests.md; the spec format is in scripts/run_mutants_lib.dart). Nothing is edited here and
# nothing uncommitted is sent, so commit and push first. The spec and the log are public, like the branch.
#
# The work is scripts/remote_mutants.dart; this wrapper finds Dart, runs it and owns the LAST stdout line (`result: ...`)
# for every exit the CLI cannot make. Exit: 0 all-caught, 1 not-all-caught, 2 refused (nothing started), 4 error.
# Never pipe it. It takes as long as the run (minutes): start it in the background.

set -u

refuse() {
  echo "remote_mutants: refused: $1"
  echo "result: refused"
  exit 2
}

[ "$#" -eq 1 ] || refuse "usage: sh scripts/remote_mutants.sh <spec.json>"
case "$1" in
  ''|-*) refuse "\"$1\" is not a spec file (usage: sh scripts/remote_mutants.sh <spec.json>)" ;;
esac

self=$(printf '%s' "$0" | tr '\\' '/')
case "$self" in
  */*) here=$(dirname "$self") ;;
  *) here=. ;;
esac
here=$(cd "$here" 2>/dev/null && pwd) || refuse "cannot locate the scripts directory next to $0"

[ -f "$here/remote_mutants.dart" ] || refuse "$here/remote_mutants.dart is missing"
[ -f "$here/_dart_bin.sh" ] || refuse "$here/_dart_bin.sh is missing"
# shellcheck disable=SC1091
. "$here/_dart_bin.sh"
DART_BIN="$(resolve_dart_bin)"
if [ "$DART_BIN" = "dart" ] && ! command -v dart >/dev/null 2>&1; then
  refuse "no dart on the PATH"
fi

run_dart_cli "$DART_BIN" "$here/remote_mutants.dart" "$1"
rc=$?

case "$rc" in
  0|1|2|4) exit "$rc" ;;
esac
echo "remote_mutants: the CLI ended with status $rc"
echo "result: error"
exit 4
