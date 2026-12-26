#!/usr/bin/env python3
"""Writes supabase/functions/_shared/testdata/pr_value_fixture.json (OI-538 4e-i-a).

Expected values are written BY HAND from the app's Dart rules (exercise_pr_series.dart, workout_read_service.dart,
workout_repository.dart, cardio_format.dart), never computed by the port under test.
"""
import json, sys

USER = "5f0a13b2-aaaa-bbbb-cccc-dddddddddddd"  # the sync harness user (SyncHarness)
_n = [0]


def nid(prefix):
    _n[0] += 1
    return f"{prefix}-{_n[0]:04d}"


def ts(day, hh=10, mm=0):
    return f"{day}T{hh:02d}:{mm:02d}:00+05:30"


def S(day, name, ltype, set_number, reps=None, weight=None, dur=None, km=None, is_pr=False, exercise_id="__name__",
      at=(10, 0)):
    row = {
        "id": nid("s"), "user_id": USER, "workout_log_id": f"wl:{day}",
        "exercise_id": name if exercise_id == "__name__" else exercise_id,
        "exercise_name": name, "logging_type": ltype, "set_number": set_number,
        "reps": reps, "weight_kg": weight, "duration_seconds": dur, "distance_km": km,
        "is_pr": is_pr, "completed_at": ts(day, *at), "created_at": ts(day, *at), "deleted_at": None,
    }
    return row


def T(day, exid, n, w=None, r=None, d=None, km=None, at=(10, 0)):
    return {"id": nid("t"), "user_id": USER, "workout_log_id": f"wl:{day}", "exercise_id": exid, "set_number": n,
            "weight_kg": w, "reps": r, "duration_secs": d, "distance_km": km,
            "completed_at": ts(day, *at), "created_at": ts(day, *at)}


def V(value, unit, text):
    return {"value": value, "unit": unit, "text": text}


cases = []

# A. Weight: sets win over a stale summary; no set rows -> top level; all-zero set weights -> top level; an equal
#    best on two days keeps the earlier day.
cases.append({
    "name": "A weight pyramid, top-level fallbacks, equal best",
    "summaries": [
        S("2026-11-01", "Bench Press", "weight_reps", 3, reps=22, weight=90),
        S("2026-11-05", "Bench Press", "weight_reps", 2, reps=10, weight=102.5),
        S("2026-11-08", "Bench Press", "weight_reps", 2, reps=12, weight=95),
        S("2026-11-10", "Bench Press", "weight_reps", 1, reps=3, weight=102.5),
    ],
    "sets": [
        T("2026-11-01", "Bench Press", 1, w=100, r=5), T("2026-11-01", "Bench Press", 2, w=80, r=8),
        T("2026-11-01", "Bench Press", 3, w=60, r=9),
        T("2026-11-08", "Bench Press", 1, w=0, r=6), T("2026-11-08", "Bench Press", 2, w=0, r=6),
    ],
    "expect": {
        "logs": {
            "2026-11-01|bench press": V(100, "kg", "100 kg"),
            "2026-11-05|bench press": V(102.5, "kg", "102.5 kg"),
            "2026-11-08|bench press": V(95, "kg", "95 kg"),
            "2026-11-10|bench press": V(102.5, "kg", "102.5 kg"),
        },
        "pr": {"bench press": {**V(102.5, "kg", "102.5 kg"), "day": "2026-11-05"}},
    },
})

# B. weighted_bodyweight: all-zero set weights -> top level; kg rounding of the text.
cases.append({
    "name": "B weighted bodyweight and kg text",
    "summaries": [
        S("2026-11-02", "Weighted Dip", "weighted_bodyweight", 2, reps=16, weight=10),
        S("2026-11-03", "Weighted Dip", "weighted_bodyweight", 1, reps=5, weight=82.25),
        S("2026-11-04", "Weighted Dip", "weighted_bodyweight", 1, reps=5, weight=82.04),
        S("2026-11-06", "Weighted Dip", "weighted_bodyweight", 1, reps=5, weight=80),
    ],
    "sets": [
        T("2026-11-02", "Weighted Dip", 1, w=0, r=8), T("2026-11-02", "Weighted Dip", 2, w=0, r=8),
        T("2026-11-03", "Weighted Dip", 1, w=82.25, r=5),
    ],
    "expect": {
        "logs": {
            "2026-11-02|weighted dip": V(10, "kg", "10 kg"),
            "2026-11-03|weighted dip": V(82.25, "kg", "82.3 kg"),
            "2026-11-04|weighted dip": V(82.04, "kg", "82.0 kg"),
            "2026-11-06|weighted dip": V(80, "kg", "80 kg"),
        },
        "pr": {"weighted dip": {**V(82.25, "kg", "82.3 kg"), "day": "2026-11-03"}},
    },
})

# C. Types read as a weight: null type (= weight_reps, sets win), an unknown type and "" (the default arm: the
#    top-level weight even when sets say more).
cases.append({
    "name": "C null, unknown and empty logging_type",
    "summaries": [
        S("2026-11-02", "Mystery Lift", None, 2, reps=10, weight=45),
        S("2026-11-02", "Odd Move", "kettle_flow", 1, reps=5, weight=30),
        S("2026-11-02", "Blank Type", "", 1, reps=5, weight=20),
    ],
    "sets": [
        T("2026-11-02", "Mystery Lift", 1, w=40, r=5), T("2026-11-02", "Mystery Lift", 2, w=50, r=5),
        T("2026-11-02", "Odd Move", 1, w=99, r=5),
    ],
    "expect": {
        "logs": {
            "2026-11-02|mystery lift": V(50, "kg", "50 kg"),
            "2026-11-02|odd move": V(30, "kg", "30 kg"),
            "2026-11-02|blank type": V(20, "kg", "20 kg"),
        },
        "pr": {
            "mystery lift": {**V(50, "kg", "50 kg"), "day": "2026-11-02"},
            "odd move": {**V(30, "kg", "30 kg"), "day": "2026-11-02"},
            "blank type": {**V(20, "kg", "20 kg"), "day": "2026-11-02"},
        },
    },
})

# D. bodyweight_reps: sets; multi-set without sets (null); single-set without sets (top level); set_number null
#    (count 1); set_number 0 with sets (all kept); every rep 0 at count 1 (top level); a rank cut of {1,2,4,5} at 3.
cases.append({
    "name": "D bodyweight reps branches",
    "summaries": [
        S("2026-10-01", "Push Up", "bodyweight_reps", 3, reps=37),
        S("2026-10-02", "Push Up", "bodyweight_reps", 3, reps=40),
        S("2026-10-03", "Push Up", "bodyweight_reps", 1, reps=18),
        S("2026-10-04", "Push Up", "bodyweight_reps", None, reps=1),
        S("2026-10-05", "Push Up", "bodyweight_reps", 0, reps=12),
        S("2026-10-06", "Push Up", "bodyweight_reps", 1, reps=9),
        S("2026-10-07", "Push Up", "bodyweight_reps", 3, reps=28),
    ],
    "sets": [
        T("2026-10-01", "Push Up", 1, r=10), T("2026-10-01", "Push Up", 2, r=15), T("2026-10-01", "Push Up", 3, r=12),
        T("2026-10-05", "Push Up", 1, r=5), T("2026-10-05", "Push Up", 2, r=7),
        T("2026-10-06", "Push Up", 1, r=0),
        T("2026-10-07", "Push Up", 1, r=8), T("2026-10-07", "Push Up", 2, r=9), T("2026-10-07", "Push Up", 4, r=11),
        T("2026-10-07", "Push Up", 5, r=30),
    ],
    "expect": {
        "logs": {
            "2026-10-01|push up": V(15, "reps", "15 reps"),
            "2026-10-02|push up": None,
            "2026-10-03|push up": V(18, "reps", "18 reps"),
            "2026-10-04|push up": V(1, "reps", "1 reps"),
            "2026-10-05|push up": V(7, "reps", "7 reps"),
            "2026-10-06|push up": V(9, "reps", "9 reps"),
            "2026-10-07|push up": V(11, "reps", "11 reps"),
        },
        "pr": {"push up": {**V(18, "reps", "18 reps"), "day": "2026-10-03"}},
    },
})

# E. timed: the Xm Ys text; multi-set without sets (null); a set row with no duration at count 1 (top level).
cases.append({
    "name": "E timed",
    "summaries": [
        S("2026-10-10", "Plank", "timed", 2, dur=150),
        S("2026-10-11", "Plank", "timed", 1, dur=120),
        S("2026-10-12", "Plank", "timed", 1, dur=45),
        S("2026-10-13", "Plank", "timed", 1, dur=59),
        S("2026-10-14", "Plank", "timed", 1, dur=60),
        S("2026-10-15", "Plank", "timed", 3, dur=300),
        S("2026-10-16", "Plank", "timed", 1, dur=75),
    ],
    "sets": [
        T("2026-10-10", "Plank", 1, d=90), T("2026-10-10", "Plank", 2, d=60),
        T("2026-10-11", "Plank", 1, d=120), T("2026-10-12", "Plank", 1, d=45),
        T("2026-10-13", "Plank", 1, d=59), T("2026-10-14", "Plank", 1, d=60),
        T("2026-10-16", "Plank", 1),
    ],
    "expect": {
        "logs": {
            "2026-10-10|plank": V(90, "sec", "1m 30s"),
            "2026-10-11|plank": V(120, "sec", "2m"),
            "2026-10-12|plank": V(45, "sec", "45s"),
            "2026-10-13|plank": V(59, "sec", "59s"),
            "2026-10-14|plank": V(60, "sec", "1m"),
            "2026-10-15|plank": None,
            "2026-10-16|plank": V(75, "sec", "1m 15s"),
        },
        "pr": {"plank": {**V(120, "sec", "2m"), "day": "2026-10-11"}},
    },
})

# F. cardio with km on one day: every cardio log of the name is in km; a FLAGGED seconds-only day is null; per-set
#    km 0 with a top level; 0.1 + 0.2; a trailing-space name is the same key.
cases.append({
    "name": "F cardio with km",
    "summaries": [
        S("2026-09-01", "Treadmill", "cardio", 2, dur=1800, km=5.0),
        S("2026-09-02", "Treadmill", "cardio", 1, dur=1800, is_pr=True),
        S("2026-09-03", "Treadmill", "cardio", 1, dur=600, km=3.2),
        S("2026-09-04", "Treadmill", "cardio", 2, dur=600, km=0.3),
        S("2026-09-05", "treadmill ", "cardio", 1, dur=900),
    ],
    "sets": [
        T("2026-09-01", "Treadmill", 1, d=900, km=2.5), T("2026-09-01", "Treadmill", 2, d=900, km=2.5),
        T("2026-09-02", "Treadmill", 1, d=1800),
        T("2026-09-03", "Treadmill", 1, d=600, km=0),
        T("2026-09-04", "Treadmill", 1, d=300, km=0.1), T("2026-09-04", "Treadmill", 2, d=300, km=0.2),
        T("2026-09-05", "treadmill ", 1, d=900),
    ],
    "expect": {
        "logs": {
            "2026-09-01|treadmill": V(5, "km", "5.0 km"),
            "2026-09-02|treadmill": None,
            "2026-09-03|treadmill": V(3.2, "km", "3.2 km"),
            "2026-09-04|treadmill": V(0.3, "km", "300 m"),
            "2026-09-05|treadmill": None,
        },
        "pr": {"treadmill": {**V(5, "km", "5.0 km"), "day": "2026-09-01"}},
    },
})

# G. seconds-only cardio: decimal minutes; multi-set without sets (null). A distance-typed row with km under the same
#    name does not make it a km exercise (only cardio rows count); the PR is in the latest row's unit (OI-761).
cases.append({
    "name": "G seconds-only cardio and a distance row of the same name",
    "summaries": [
        S("2026-08-01", "Rower", "cardio", 1, dur=750),
        S("2026-08-02", "Rower", "distance", 1, km=2.0),
        S("2026-08-03", "Rower", "cardio", 1, dur=735),
        S("2026-08-04", "Rower", "cardio", 1, dur=3597),
        S("2026-08-05", "Rower", "cardio", 1, dur=45),
        S("2026-08-06", "Rower", "cardio", 2, dur=1200),
    ],
    "sets": [
        T("2026-08-01", "Rower", 1, d=750), T("2026-08-02", "Rower", 1, km=2.0),
        T("2026-08-03", "Rower", 1, d=735), T("2026-08-04", "Rower", 1, d=3597),
        T("2026-08-05", "Rower", 1, d=45),
    ],
    "expect": {
        "logs": {
            "2026-08-01|rower": V(750, "sec", "12.5 min"),
            "2026-08-02|rower": V(2, "km", "2.0 km"),
            "2026-08-03|rower": V(735, "sec", "12.3 min"),
            "2026-08-04|rower": V(3597, "sec", "60 min"),
            "2026-08-05|rower": V(45, "sec", "45s"),
            "2026-08-06|rower": None,
        },
        "pr": {"rower": {**V(3597, "sec", "60 min"), "day": "2026-08-04"}},
    },
})

# H. distance: metres; sub-metre boundaries on SET rows (the summary column is numeric(8,3)); sets over the top
#    level; a set km of 0 beside positive ones; the top-level fallback.
cases.append({
    "name": "H distance",
    "summaries": [
        S("2026-07-01", "Farmer Walk", "distance", 1, weight=40, km=0.04),
        S("2026-07-02", "Farmer Walk", "distance", 1, weight=40, km=1.0),
        S("2026-07-03", "Farmer Walk", "distance", 1, weight=40, km=1.0),
        S("2026-07-04", "Farmer Walk", "distance", 1, weight=40, km=5.0),
        S("2026-07-05", "Farmer Walk", "distance", 3, weight=40, km=2.0),
    ],
    "sets": [
        T("2026-07-01", "Farmer Walk", 1, w=40, km=0.04),
        T("2026-07-02", "Farmer Walk", 1, w=40, km=0.9996),
        T("2026-07-03", "Farmer Walk", 1, w=40, km=0.9994),
        T("2026-07-05", "Farmer Walk", 1, w=40, km=0.5), T("2026-07-05", "Farmer Walk", 2, w=40, km=0),
        T("2026-07-05", "Farmer Walk", 3, w=40, km=0.7),
    ],
    "expect": {
        "logs": {
            "2026-07-01|farmer walk": V(0.04, "km", "40 m"),
            "2026-07-02|farmer walk": V(1.0, "km", "1.0 km"),
            "2026-07-03|farmer walk": V(0.999, "km", "999 m"),
            "2026-07-04|farmer walk": V(5.0, "km", "5.0 km"),
            "2026-07-05|farmer walk": V(1.2, "km", "1.2 km"),
        },
        "pr": {"farmer walk": {**V(5.0, "km", "5.0 km"), "day": "2026-07-04"}},
    },
})

# I. Two live rows of one day whose exercise_id differs only by case: the restore keeps the first in its read order
#    (completed_at desc), so the later one is the app's.
cases.append({
    "name": "I case-variant rows of one day",
    "summaries": [
        S("2026-06-01", "Squat", "weight_reps", 3, reps=15, weight=120, at=(18, 0)),
        S("2026-06-01", "squat", "weight_reps", 2, reps=10, weight=140, at=(9, 0)),
    ],
    "sets": [
        T("2026-06-01", "Squat", 1, w=120, r=5, at=(18, 0)), T("2026-06-01", "squat", 1, w=140, r=5, at=(9, 0)),
    ],
    # The app's row is the 18:00 "Squat" (the first in the restore's read order): named by hand for `meta`.
    "winner": {"2026-06-01|squat": 0},
    "expect": {
        "logs": {"2026-06-01|squat": V(120, "kg", "120 kg")},
        "pr": {"squat": {**V(120, "kg", "120 kg"), "day": "2026-06-01"}},
    },
})

# J. A summary with a null exercise_id: the set join falls back to the name.
cases.append({
    "name": "J null exercise_id joins by name",
    "summaries": [S("2026-05-01", "Lunge", "weight_reps", 2, reps=20, weight=30, exercise_id=None)],
    "sets": [T("2026-05-01", "Lunge", 1, w=40, r=10), T("2026-05-01", "Lunge", 2, w=35, r=10)],
    "expect": {
        "logs": {"2026-05-01|lunge": V(40, "kg", "40 kg")},
        "pr": {"lunge": {**V(40, "kg", "40 kg"), "day": "2026-05-01"}},
    },
})

# K. An equal best on two days: the earlier day is the PR's date, whatever the read order.
cases.append({
    "name": "K equal best keeps the earlier day",
    "summaries": [
        S("2026-04-10", "Deadlift", "weight_reps", 1, reps=3, weight=150),
        S("2026-04-03", "Deadlift", "weight_reps", 1, reps=3, weight=150),
        S("2026-04-01", "Deadlift", "weight_reps", 1, reps=3, weight=140),
    ],
    "sets": [],
    "expect": {
        "logs": {
            "2026-04-10|deadlift": V(150, "kg", "150 kg"),
            "2026-04-03|deadlift": V(150, "kg", "150 kg"),
            "2026-04-01|deadlift": V(140, "kg", "140 kg"),
        },
        "pr": {"deadlift": {**V(150, "kg", "150 kg"), "day": "2026-04-03"}},
    },
})

# L. OI-761: an own exercise whose type was changed. The PR is in the latest row's unit; a row in another unit is
#    none, even with the greater number. The rows are read newest first here.
cases.append({
    "name": "L a changed type: the latest unit counts",
    "summaries": [
        S("2026-03-20", "My Row", "weight_reps", 1, reps=8, weight=22.5),
        S("2026-03-15", "My Row", "weight_reps", 1, reps=8, weight=20),
        S("2026-03-08", "My Row", "bodyweight_reps", 1, reps=30),
        S("2026-03-01", "My Row", "bodyweight_reps", 1, reps=15),
    ],
    "sets": [],
    "expect": {
        "logs": {
            "2026-03-20|my row": V(22.5, "kg", "22.5 kg"),
            "2026-03-15|my row": V(20, "kg", "20 kg"),
            "2026-03-08|my row": V(30, "reps", "30 reps"),
            "2026-03-01|my row": V(15, "reps", "15 reps"),
        },
        "pr": {"my row": {**V(22.5, "kg", "22.5 kg"), "day": "2026-03-20"}},
    },
})

# M. OI-761: changed there and back, each exercise by itself; the latest row has no value (0 kg), so the latest row
#    WITH one decides; kg and kg of two types is one unit.
cases.append({
    "name": "M changed back; a row without a value does not decide",
    "summaries": [
        S("2026-02-01", "My Hold", "timed", 1, dur=40),
        S("2026-02-05", "My Hold", "bodyweight_reps", 1, reps=90),
        S("2026-02-09", "My Hold", "timed", 1, dur=35),
        S("2026-02-12", "My Hold", "weight_reps", 1, reps=5, weight=0),
        S("2026-02-02", "My Dip", "weighted_bodyweight", 1, reps=5, weight=15),
        S("2026-02-06", "My Dip", "weight_reps", 1, reps=5, weight=10),
    ],
    "sets": [],
    "expect": {
        "logs": {
            "2026-02-01|my hold": V(40, "sec", "40s"),
            "2026-02-05|my hold": V(90, "reps", "90 reps"),
            "2026-02-09|my hold": V(35, "sec", "35s"),
            "2026-02-12|my hold": None,
            "2026-02-02|my dip": V(15, "kg", "15 kg"),
            "2026-02-06|my dip": V(10, "kg", "10 kg"),
        },
        "pr": {
            "my hold": {**V(40, "sec", "40s"), "day": "2026-02-01"},
            "my dip": {**V(15, "kg", "15 kg"), "day": "2026-02-02"},
        },
    },
})

# B-pass A3: the restored row's own fields the readers sort and filter by (is_pr, created_at = the winner's
# completed_at, set_number), from the ONE summary each log comes from. A key with several live candidates names its
# winner by hand (`winner`, an index into `summaries`); otherwise exactly one candidate is required.
def _day_of(row):
    wl = row.get("workout_log_id")
    return wl[3:] if isinstance(wl, str) and wl.startswith("wl:") else row["completed_at"][:10]


for c in cases:
    meta = {}
    for key in c["expect"]["logs"]:
        day, name = key.split("|", 1)
        if key in c.get("winner", {}):
            w = c["summaries"][c["winner"][key]]
        else:
            cand = [r for r in c["summaries"] if r["deleted_at"] is None and _day_of(r) == day
                    and (r["exercise_name"] or "").strip().lower() == name]
            assert len(cand) == 1, (c["name"], key, len(cand))
            w = cand[0]
        meta[key] = {"is_pr": w["is_pr"], "created_at": w["completed_at"], "set_number": w["set_number"]}
    c["expect"]["meta"] = meta
    c.pop("winner", None)

out = {
    "_note": "OI-538 Landing 4e-i-a (diagnose 4e1a7c). Expected values written by hand from the app's Dart rules; "
             "run by _shared/pr_value_test.ts and test/contracts/server_pr_value_parity_test.dart. "
             "Regenerate with testdata/gen_pr_value_fixture.py (hand-written expectations), never from the port.",
    "today": "2026-12-02",
    "cases": cases,
}
json.dump(out, open(sys.argv[1], "w"), indent=1)
print("cases", len(cases))
