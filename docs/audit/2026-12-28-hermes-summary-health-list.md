---
hermes_pass_id: 2026-12-28-hermes-summary-health-list
ran_at: 2026-12-28T06:39:00+05:30
batch_scope: branch summary-health-list (OI-764, PR 713), origin/main...8f1565a8f
lens_set: [L1, L21, L22, L23, L29, L34]
agents_dispatched: 2
findings_total: 36
findings_by_severity: { P0: 0, P1: 2, P2: 12, P3: 22 }
reviewed_commit: 8f1565a8fe3017b7754b0bd27f1f6e180d92f4e1
verdict: accepted
---

# Hermes Pass: the health facts of the nightly summary are a list that code carries over (rolling-context)

Two seats without context, **Sonnet** (the founder's standing rule), each three times: at cef369b50, at 039c509d4 and at the reviewed commit, each with all checks of GitHub green. Neither had the live database or a model. The counts are of the first look. Accepted by the author under the founder's delegation (2026-12-16): every finding is terminal. **Last look, both seats: converged**, nothing of P0 or P1; one harm that is known and accepted (below).

## Seat 1: writers and readers, two runs at once, the switch, the phone (8 findings)
- An answer of another shape means "nothing new", and the turns go (P2): **fixed**, it cannot be read; asked twice.
- Every model refuses the request for the facts, the other one answers, the turns go (P2): **fixed** for a batch that is not full. A full one goes on: see "Known and accepted".
- The switch off and on (P2): **accepted**, said in the plan with what comes back and what is missing. The switch is a way back, and it is deleted after the first nights with real chats.
- A number can end another fact (P2): **fixed**, the fact's own words are copied.
- One row whose list is none stops the user's night for ever (P3): **fixed**, passed over.
- No limit on the line, the phone drops the summary last (P3): **accepted**, a fact is never cut; said in the plan.
- The day's row is read and then written, as `daily-snapshot` does (P3, older): **accepted**, OI-233.
- Stored words were not cleaned; a changed fact can double another (P3): **fixed**, both.

## Seat 2: the two requests, the words of a user, the cases (15 findings)
- The same two as seat 1's first (P1, P1): **fixed** as above.
- A true or a list as a number (P2), no check of the fact that ends (P2): **fixed**, words instead of numbers, and cases with three facts.
- "Forget" and "never" of a food (P2): **fixed**, `other` is a reason of its own that ends nothing. A prohibition in the text had not held (asked of the model: 14 of 15).
- A medicine alone, an operation, breastfeeding, an eating disorder in neither request (P2): **fixed**, in both.
- A medicine that is stopped, a pregnancy that ends (P2): **fixed** in the text, with cases.
- Words of the user inside a fact for ever (P2): **accepted**, only their own coach reads it, as untrusted data; the case `dictated` is strict now.
- The last fact ends in a full batch and comes back (P3): **fixed**.
- An answer that can never be read (P2): **accepted**, counted in the log of every night; failed when it is everybody.
- A failed delete keeps "it hurts" without "it healed" (P3): **fixed**, it stops there.
- Broken entries of a stored list (P3): **fixed**. Both ways back bring today's faults (P3): **accepted**, that is what a way back is.
- What the runs of the model can show (P3): **accepted**, said in the plan: one in thirty is not seen.
- The coach's look for health does not read the list (P3, older): **accepted**, it reads the memories of 270 days; injuries are no part of it.

## Second look (039c509d4): 1 P2 and 4 P3; 2 P2 and 4 P3
A fact copied wrong, a reason that is none of the six, a list under another name beside one of the three: **fixed**. "None" as a fact: **fixed** for the plain words.

## Third look (deeacb621): what is left, all P3, accepted
- "No new facts" or "None noted" in the list of new facts would be stored. In the 114 answers of the model on the health facts it was not noticed.
- An object or a text (not a list) under another name; a non-empty list of notes makes the answer unreadable: neither was seen.
- A fact changed to the words of another one is passed over, so both sides can stand: the safe direction.
- The prose of a night whose turns stay is dated with the day it was stored beside.
- "Forget my allergy" ends the allergy: it is the user's to say.

## Fourth look (ff702a1be, the code holds an allergy): 1 P2 and 4 P3; 4 P3
- P2: a question of the coach that names the allergy freed it for the next reply, also for "forget the peanut chutney", the case the rule was made for. **Fixed**: only the user's own words count.
- "alerji", "aleji", "एलेर्जी" unseen, no test in capitals, "sensitive knee" taken for an allergy, no test for a turn whose reply failed, a sentence of the plan: **fixed**.
- An allergy word about somebody else frees it; a fact of an illness and an allergy is held whole: accepted, the first needs a wrong answer of the model beside it, the second loses nothing.

## Fifth look (8f1565a8f): both converged, 2 P3 and 2 P3, accepted
- "Gluten sensitive" and "reaction to shellfish" are not held: an allergy written so ends only when the model wrongly says so. It mostly writes "allergy".
- "Sensitive to cold" and "insulin sensitivity" count as an allergy word.

## Known and accepted
A full batch (28,000 characters) that every model refuses to read is deleted after it is kept in the memories; an injury or allergy told only there is in no list. The same turns would be refused every night. It is counted (`health_blocked`).
