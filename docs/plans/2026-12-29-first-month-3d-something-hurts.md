# First month, piece 3d: something hurts

Tier L (profile, plan rebuild). Inline, on top of 3c in the pull request of piece 3 (`fm-missed-workout`). Agreed by the
founder 2026-12-28. No migration of its own.

## What the person sees

Missed-workout card, "Another reason", "Sick or hurt", "Something hurts": "Where?" Knee / Lower Back / Shoulder /
Somewhere else (Hip, Wrist, Ankle, Elbow, Neck, Hamstring). "Work around it from now?", what it does, "If it's sharp,
swollen or not getting better, see a doctor before you train.", "Yes, do it" / "Not now".

Every week Home asks "Is your {part} still sore?": "Still sore" (asked again in seven days) / "It's fine now". Under the
sick-day card's place, one part at a time, never on sick days.

## How it works

- "Yes": the part joins the profile's `injuries` like one ticked in Edit Profile (`InjuryVocab.toggleChip`), locked against
  the coach's own extraction, and the plan is built again (`changePlanProfile`, 3c) from the MISSED day on, so the missed
  workout is worked around too before it moves to the free day, as 3a moves it. When the rebuilt week has no workout on
  the missed day or no rest on the free one, nothing moves.
- What was said here is kept as `sore: {part: day last spoken of}` beside the sick days (`SickDaysStore.sore`), so the
  question follows to another phone. Only parts that are here AND in the profile are asked about: an injury saved in Edit
  Profile never is, and one taken out there is not either.
- "It's fine now" takes it out of the profile and builds the plan from tomorrow on: today's workout may have begun.
- A part the profile already holds is offered all the same; "Yes" then changes no plan and starts the weekly question.

## Risk

No switch of its own: the entry goes with `disable_missed_question`; with `disable_sick_days` only "Something hurts" is
left behind "Sick or hurt". The rebuild is Edit Profile's own, so days swapped by hand from the missed day on follow the
plan again, as after a change there.

## Tests

`test/home/sore_part_card_test.dart`: real library and generator, each step, the week's edges, Edit Profile's own
injuries, sick days first, the lock call. Breaks of each rule.
