#!/usr/bin/env python3
"""Fail a test run that proved nothing (OI-632, OI-105).

Until 2026-08-10 the integration job ran zero tests and reported green. The tests skip themselves when a
setting is missing, so "no failure" says little. This reads `flutter test --file-reporter json:<file>`.

Usage: check_test_report.py <report.json> <least number of tests that must pass>
Exit 0 only when the run finished, nothing failed, NOTHING was skipped, and enough tests passed.
"""
import json
import pathlib
import sys


def judge(lines, least):
    names, passed, problems, done = {}, 0, [], None
    for line in lines:
        if not line.strip():
            continue
        event = json.loads(line)
        kind = event.get("type")
        if kind == "testStart":
            names[event["test"]["id"]] = event["test"]["name"]
        elif kind == "testDone" and not event.get("hidden"):
            name = names.get(event["testID"], "?")
            if event.get("skipped"):
                problems.append(f"skipped: {name}")
            elif event.get("result") != "success":
                problems.append(f"{event.get('result')}: {name}")
            else:
                passed += 1
        elif kind == "done":
            done = event.get("success")
    if done is not True:
        problems.append("the run did not finish with success")
    if passed < least:
        problems.append(f"only {passed} tests passed, at least {least} must")
    return passed, problems


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    report = pathlib.Path(sys.argv[1])
    if not report.exists():
        print("no test report: the tests did not run")
        return 1
    passed, problems = judge(report.read_text("utf-8").splitlines(), int(sys.argv[2]))
    for problem in problems:
        print("PROBLEM", problem)
    print(f"{passed} tests passed")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
