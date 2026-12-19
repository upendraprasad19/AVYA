---
bug_id: 7e3b9d
date: 2026-12-14
batch: referral-whatsapp-share (founder device check of OI-686, PR 512)
status: fixed
tier: s_fix
blast_radius: feature
related_bugs: [f2d7b8]
recurrence: "Not a recurrence. f2d7b8 (2026-11-20) was a wrong Play package id in the same share text; no earlier diagnose covers a share target dropping the text."
symptom: |
  Founder, 2026-12-14, web app in Safari on an iPhone: Profile, Invite, "Share My Code", WhatsApp chosen in the share sheet. WhatsApp received only https://play.google.com/store/apps/details?id=com.icanbefitter.icanbefitter, none of the message text. The same tap with Notes or Telegram chosen delivered the whole message.
concept: referral_invite_message
sot_registry_entry: not_applicable
writers:
  - { file: lib/features/profile/screens/invite_friends_sheet.dart, method_or_widget: "_share hands referralInviteMessage to Share.share as text only (on web: navigator.share with a text field and no url field)", line: 185 }
readers:
  - { file: lib/features/profile/screens/invite_friends_sheet.dart, method_or_widget: "_shareOnWhatsApp opens referralWhatsAppUri (the reader that mattered is outside the repo: WhatsApp's iPhone share extension)", line: 192 }
hive_key_prefix: not_applicable
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/referral_unit_c_surfaces_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: nothing is stored; the message is built from the code already on screen."
forbidden_patterns_checked:
  - { pattern: "await before the launch in _shareOnWhatsApp", absent: true, scope: "lib/features/profile/screens/invite_friends_sheet.dart" }
proposed_fix: |
  The app's side is correct: the whole message leaves as plain text, and Notes and Telegram on the same iPhone show all of it. WhatsApp's iPhone share extension keeps only the link of that text (observed by the founder; not reproducible on the VPS, and whether the old three-block wording was kept by it is unknown: the call was the same). The fix does not depend on the share sheet: on web the invite sheet shows a second button, "Share on WhatsApp", that opens https://wa.me/?text=<the whole message, percent-encoded>, WhatsApp's own link for a pre-filled text. "Share My Code" stays for every other app. The Android app is unchanged (kIsWeb false): its share goes through an Android intent, a different path that this report does not touch and that nobody has measured here.
regression_test_planned: |
  test/contracts/referral_unit_c_surfaces_test.dart: on web the WhatsApp button hands the launcher a wa.me link whose text parameter equals referralInviteMessage exactly; a failed launch shows "Could not open WhatsApp."; off the web the button is absent. test/contracts/referral_invite_message_test.dart: the link round-trips a message holding &, =, #, +, %, a newline, asterisks and an emoji.
mutation_proof: |
  Rule 21, six mutants of invite_friends_sheet.dart, each applied by an exact-match replace asserted to hit once, none a compile error (the failing test names were read): no percent-encoding (1 red: the round-trip test); the link alone instead of the message (1 red); button shown off the web (2 red, one of them the older SHARE-state layout test); button never shown (2 red); the failure message removed (1 red); another WhatsApp address and parameter (2 red). File restored and compared byte for byte.
impact_analysis: |
  One product file, client only, web only. No stored value, provider, sync or server path changes. Not verified by any test here: that Safari on an iPhone opens the WhatsApp app from wa.me with the text and the asterisks intact; that is the founder's device re-check.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "invite_friends_sheet.dart _shareOnWhatsApp and referralWhatsAppUri; 32 tests green in the two files; six mutants red." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "No read or write changed." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: verified, evidence: "Founder device observation 2026-12-14: WhatsApp on iPhone kept only the link; Notes and Telegram kept the whole text." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# Referral share: WhatsApp on an iPhone kept only the link

The web app hands the invite message to the browser share sheet as plain text. Notes and Telegram on the founder's iPhone showed the whole text; WhatsApp showed only the Play link. The app cannot change what WhatsApp's share extension keeps, so on web the invite sheet now also offers "Share on WhatsApp", which opens WhatsApp's own `wa.me/?text=` link with the whole message.

**Correction, same day (diagnose `a91d4c`):** the cause named here was incomplete. The founder's re-check lost the text through `wa.me` too; the trigger is the Play listing written with `https://` inside the text. The button stays; the message and the WhatsApp address were changed there.
