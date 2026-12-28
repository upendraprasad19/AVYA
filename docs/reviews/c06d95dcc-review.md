---
reviewed_at: 2026-12-29T02:20:00+05:30
staged_against: c06d95dcc1a2770424b122fb9439f0a11902abfc
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 4
verdict: accepted
---

# Code review: first month 1a, share card (PR 728)

Context-blind Sonnet reviewer over the branch diff. No P0, P1 or P2. It pumped the real sheet at
several small sizes and large text scales: the share and dismiss buttons stayed reachable in all; one
0.6 px horizontal overflow at 320 px wide and 3x text, row not traced. The shared image is still the
whole card.

## Finding 1 — P3 — stale registry line ranges
- **status:** fixed (five receipt cites and the Edit button cite re-anchored)

## Finding 2 — P3 — diagnose tier and blast radius wrong
- **status:** fixed (slim tier removed, radius platform, reader line)

## Finding 3 — P3 — two comments still say the chips are used by the Train expanded view
- **status:** fixed

## Finding 4 — P3 — a volume under half a kilo would print "0 kg"
- **status:** fixed (both the card and Home print from 0.5 kg)

## Tuning entry
- **2026-12-29** - blast-radius platform - 4 findings; 0 false_alarm; tuning: none.
