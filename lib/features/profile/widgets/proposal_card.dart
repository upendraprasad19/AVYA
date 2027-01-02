// AS3a: one proposal, as the user sees it in each of its places (Home, the
// Captain's Log; the coach from AS6b). Plan
// docs/plans/athlete-state-as3a-proposals.md, D4. It never writes: a tap goes
// to [onDecide].

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';

import '../services/proposal_catalogue.dart';
import '../services/proposal_engine.dart';

/// True when the decision was recorded; false (signed out, another owner)
/// lets the user tap again. A Future only where the accept first
/// changes something (T1 the plan, T2 the profile): the card waits for it.
typedef ProposalDecide = FutureOr<bool> Function(
    ProposalCode code, String key, ProposalDecisionKind kind,
    {ProposalVariant? variant});

class ProposalCard extends StatefulWidget {
  const ProposalCard({
    super.key,
    required this.proposal,
    required this.onDecide,
    this.runningLabel = ProposalCopy.saving,
    this.variant = WardCardVariant.standard,
  });

  final Proposal proposal;
  final ProposalDecide onDecide;

  /// The button's word while an accept is being carried out.
  final String runningLabel;
  final WardCardVariant variant;

  @override
  State<ProposalCard> createState() => _ProposalCardState();
}

class _ProposalCardState extends State<ProposalCard> {
  Proposal get _p => widget.proposal;

  /// One decision per card: a second tap before the card is rebuilt away
  /// (code review of PR 595, finding 2) is not a second decision.
  bool _decided = false;

  /// An accept is being carried out: no button answers.
  bool _running = false;

  void _decide(ProposalDecisionKind kind, {ProposalVariant? variant}) {
    if (_decided || _running) return;
    final answer = widget.onDecide(_p.code, _p.key, kind, variant: variant);
    if (answer is bool) {
      _decided = answer;
    } else {
      unawaited(_wait(answer));
    }
  }

  Future<void> _wait(Future<bool> answer) async {
    setState(() => _running = true);
    var done = false;
    try {
      done = await answer;
    } finally {
      _decided = done;
      if (mounted) setState(() => _running = false);
    }
  }

  void _accept(ProposalVariant v) =>
      _decide(ProposalDecisionKind.accepted, variant: v);

  Future<void> _notNow() async {
    if (_decided || _running) return;
    final kind = await showModalBottomSheet<ProposalDecisionKind>(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
      ),
      builder: (_) => const ProposalReasonSheet(),
    );
    // Closed without a reason: no decision. Gone meanwhile: nothing.
    if (kind == null || !mounted) return;
    _decide(kind);
  }

  Widget _button(String label, Key key, WardButtonVariant variant,
          VoidCallback onPressed) =>
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: WardButton(
              key: key,
              label: label,
              variant: variant,
              onPressed: _running ? null : onPressed),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final gentle = _p.gentleChange;
    final ask = _p.askLabel;
    final text = AppTypography.body.copyWith(color: AppColors.textPrimary);
    return WardCard(
      variant: widget.variant,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(ProposalCopy.title,
              style: AppTypography.mono
                  .copyWith(color: AppColors.accent, letterSpacing: 2)),
          const SizedBox(height: 6),
          Text(_p.reason, style: text),
          const SizedBox(height: 8),
          Text(ask == null ? ProposalCopy.fullLine(_p.fullChange) : _p.fullChange,
              style: text.copyWith(color: AppColors.textDim)),
          if (gentle != null)
            Text(ProposalCopy.gentleLine(gentle),
                style: text.copyWith(color: AppColors.textDim)),
          if (_p.note case final note?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(note,
                  key: const Key('proposal_note'),
                  style: AppTypography.bodySm
                      .copyWith(color: AppColors.textDim)),
            ),
          const SizedBox(height: 4),
          // Full and Gentle weigh the same (decision 20): both outline.
          _button(
              _running ? widget.runningLabel : ask ?? ProposalCopy.full,
              const Key('proposal_full'),
              WardButtonVariant.outline, () => _accept(ProposalVariant.full)),
          if (gentle != null)
            _button(
                ProposalCopy.gentle,
                const Key('proposal_gentle'),
                WardButtonVariant.outline,
                () => _accept(ProposalVariant.gentle)),
          _button(ProposalCopy.notNow, const Key('proposal_not_now'),
              WardButtonVariant.ghost, _notNow),
        ],
      ),
    );
  }
}

/// One tap, no typing: pops the chosen reason.
class ProposalReasonSheet extends StatelessWidget {
  const ProposalReasonSheet({super.key});

  static const reasons = [
    (ProposalDecisionKind.notNow, ProposalCopy.reasonNotNow),
    (ProposalDecisionKind.tooMuch, ProposalCopy.reasonTooMuch),
    (ProposalDecisionKind.stop, ProposalCopy.reasonStop),
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SheetFrame(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: Text(ProposalCopy.reasonTitle,
                    style: AppTypography.titleS
                        .copyWith(color: AppColors.textPrimary)),
              ),
              const SizedBox(height: 8),
              for (final (kind, label) in reasons)
                Semantics(
                  button: true,
                  child: InkWell(
                    key: Key('proposal_reason_${kind.name}'),
                    onTap: () => Navigator.of(context).pop(kind),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(label,
                                style: AppTypography.body
                                    .copyWith(color: AppColors.textPrimary)),
                          ),
                          const Icon(Icons.chevron_right,
                              color: AppColors.textDim, size: 20),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
