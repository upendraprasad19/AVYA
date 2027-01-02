---
paths:
  - "screens/delete_account_screen.dart"
  - "providers/leaving_facts_provider.dart"
  - "screens/profile/danger_zone.dart"
  - "screens/submissions_screen.dart"
  - "services/account_deletion.dart"
  - "services/leaving_words.dart"
  - "widgets/billing_choice.dart"
  - "widgets/leaving_section.dart"
---

# Account deletion and community submissions

## What lives here

- `delete_account_screen.dart` — DPDP §17 hard-delete.
- `widgets/leaving_section.dart` + `services/leaving_words.dart` + `providers/leaving_facts_provider.dart` (founder 2026-12-31, plan `docs/plans/leaving-the-service.md`): the end of Profile, "Leaving the service?". "Delete account" shows while it is closed too. A rank or a count that is not known (the record is not back, a read failed) is left out, never said as the first rank or as zero, so these read the stored values and not the getters with a default. Nobody with a safety flag of the Progress Review, or while the flags are unknown, is asked about their physique (`leavingBodyTalkProvider`). `proLossWords` says what ends of PRO, that a Google Play renewal is stopped and that a web plan does not renew; a granted plan hears nothing of a payment. A renewal the server could not stop: `widgets/billing_choice.dart` asks what now (`docs/architecture/payment.md`). The coach names this place (`_shared/forget_rule.ts`). Tests `test/profile/leaving_words_test.dart`, `test/profile/leaving_section_test.dart`.
- `services/account_deletion.dart` — the course of it, from the server's answer to a cleared device, and the sentence for each case (OI-753, `c753b1`). An answer that says nothing about the account (a dropped line, the time limit, a 401) is no failure yet: the sign-in service is asked, and `user_not_found` means it went through (OI-431). Only `auth_delete_failed` says that the account is still there; every other 500 says nothing. Once the account is gone every step on the device runs whatever became of the one before, the push, shop and crash-report identities first. The screen only hands in the steps. Test `test/features/profile/account_deletion_test.dart`.
- `submissions_screen.dart` — user-contributed exercise / food submissions. The line of an exercise under review is `customExerciseReviewSubtitle` (plain words, `lib/core/utils/exercise_words.dart`, O19).

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `submissions` | `SubmissionsRepository` (custom exercise + custom food submission queue) | `submissions_screen.dart`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| Delete account leaves orphan rows | `delete_account_screen` → `delete-account` Edge Function executes the DPDP §17 hard-delete + pseudonymization. Migration 049 set ON DELETE SET NULL on `user_custom_exercises`, `user_custom_foods`, `community_reviews.reviewer_id`, `food_corrections`, `promo_code_uses`. **Read consumers MUST tolerate `user_id = NULL`** ("deleted user" preserved for community signal). | `supabase/migrations/CLAUDE.md` |
| Community review vote refused by the server (`submissions_screen.dart` `_vote`) | The database refuses the owner's own vote (42501, 'their own item') and a vote on an item that does not exist or has no owner (23503, 'the item does not exist'); migration 203 (OI-624). `_vote` drops such an item without a put-back (`isCommunityVoteItemRefusal`, LOW event `community_vote_item_refused`); every other failure still puts the item back for a retry. A client never UPDATEs a vote (the privilege is revoked): vote writes are `.insert(` only. | `test/contracts/community_vote_item_refusal_test.dart`, `test/contracts/community_vote_integrity_migration_pin_test.dart` |

## Tests pinning the rules here

- `test/contracts/delete_account_safety_contract_test.dart`
