---
paths:
  - "screens/ai_coach/screen.dart"
  - "widgets/measurement_chip_slot.dart"
  - "widgets/prompt_chip.dart"
---

# The measurement chip

## What lives here

- `widgets/measurement_chip_slot.dart` (L2b Landing C, E4, behind `enable_body_measurements`, default ON since 2026-10-16) — the "Add body measurements" chip between the quick prompts and the input bar (ONE host line in `screen.dart`, no condition of its own; its `isSending` argument is `isSending || _composerListening`, because the field is unmounted while the mic is on and the focus rule alone would pop the chip in at every mic tap). The slot owns its flag, prompt, focus and sending checks: shown for the `due` and `baseline` prompts, hidden while the composer has focus (`inputFocusNode`, a `ListenableBuilder`) and while a message is sending, so it returns under every reply. ONE tap target (one `InkWell`, one screen-reader node) that opens `BodyMeasurementsSheet` and cannot send a message (the slot gets no send callback); its own X, outside that target, calls `dismiss()` (due, 7 days) or `skipBaseline()` (baseline, 28 days), the same effect as the Home banner's X. Built from `WardChip`, not `PromptChip`. The chip appears AFTER the reply landed and the chat scrolled to it (it returns when `isSending` ends) and takes its height from the chat, so the slot reports its first frame through `onShown` (once per appearance, with the height it took) and the host passes `keepBottomAfterChip(_scrollController, height)`, which scrolls a chat that was at (or within 16 dp of) its bottom back to its bottom and leaves a chat scrolled up alone. Tests `test/ai_coach/measurement_chip_slot_test.dart`; pins in `measurement_flag_off_identity_test.dart` (the host line, and the composer `TextField` bound to the same `_inputFocusNode` the slot gets).
