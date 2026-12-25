---
paths:
  - "screens/delete_account_screen.dart"
  - "screens/profile/danger_zone.dart"
  - "screens/submissions_screen.dart"
---

# Account deletion and community submissions

## What lives here

- `delete_account_screen.dart` — DPDP §17 hard-delete.
- `submissions_screen.dart` — user-contributed exercise / food submissions.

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
