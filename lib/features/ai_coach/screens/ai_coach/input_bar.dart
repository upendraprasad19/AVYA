part of 'screen.dart';

// ────────────────────────────────────────────────────────────────
// COACH COMPOSER: the input bar with its mic / send morph and the speech
// session (plan `docs/plans/voice-input-unified.md`, D4).
//
// A PUBLIC widget (the first in a part file), extracted from the screen so
// Stop and Send can be tested alone: nothing can pump `AiCoachScreen`, and
// "Stop sends nothing, Send sends once" had no seam before. It lives in this
// file (same library as the screen) so the source pins that read the screen
// folder keep reading it.
//
// Tap the mic to start; tap Stop to keep the words in the field (edit,
// rephrase); tap Send to stop and send in one tap; tap X to discard. Stop never
// calls `onSend`; Send calls it once with the words, after writing them into
// the controller exactly as typing would have.
// ────────────────────────────────────────────────────────────────

class CoachComposer extends ConsumerStatefulWidget {
  const CoachComposer({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.isSending,
    required this.messageCount,
    required this.isPro,
    required this.onSend,
    required this.onAttach,
    required this.onListeningChanged,
    this.onHeightGrew,
  });

  /// The message field's controller (the screen owns it, so a Compass prefill
  /// and the send path see the same text).
  final TextEditingController controller;

  /// The SAME node `MeasurementChipSlot` gets: the chip hides while it has focus.
  final FocusNode focusNode;

  /// A reply is under way or a photo is uploading: one can go on typing, and
  /// nothing is sent until it is over.
  final bool isSending;
  final int messageCount;
  final bool isPro;

  /// The screen's gated send path (daily limit, paywall, then the send).
  final void Function(String text) onSend;
  final VoidCallback onAttach;

  /// True while a speech session is starting or listening. The field is not
  /// mounted then, so the screen hides the measurement chip through this.
  final ValueChanged<bool> onListeningChanged;

  /// Called once after a frame in which the composer grew taller, with the
  /// height it gained (OI-348 Landing 3e: the field grows to six lines). The
  /// screen keeps a chat that was at its bottom at its bottom. Never called for
  /// the first layout or a shrink.
  final ValueChanged<double>? onHeightGrew;

  @override
  ConsumerState<CoachComposer> createState() => _CoachComposerState();
}

class _CoachComposerState extends ConsumerState<CoachComposer> {
  late final SpeechInputController _speech;

  /// The shortest message the coach sends: typing "ok" sends today.
  static const int _minChars = 1;

  /// The bubble's inner height for ONE line: 48 minus the 1dp border top and
  /// bottom (OI-348 Landing 3e). Every button sits in a slot this tall, so an
  /// IconButton keeps the 46dp tap target the fixed 48dp bubble gave it (an M3
  /// IconButton pads itself to 48 under loose constraints, which would make a
  /// growing bubble 60 tall), and a 36dp circle stays centred in it.
  static const double _kRowHeight = 46;

  /// A button slot: [_kRowHeight] tall, child centred. Under the rows'
  /// `CrossAxisAlignment.end` the slots sit on the last line as the text grows.
  static Widget _slot(Widget child) =>
      SizedBox(height: _kRowHeight, child: Center(child: child));

  bool get _isLimitReached =>
      !widget.isPro && widget.messageCount >= AppConstants.freeAiMessagesPerDay;

  @override
  void initState() {
    super.initState();
    final service = ref.read(speechInputServiceProvider);
    _speech = SpeechInputController(
      service: service,
      onEnd: _onSpeechEnd,
      onBusyChanged: _onBusyChanged,
    );
    widget.controller.addListener(_onTextChanged);
    // Web: ask the browser whether a recognizer exists (no permission prompt).
    if (service.isWeb) unawaited(_speech.probeSupport());
  }

  @override
  void didUpdateWidget(CoachComposer old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
    // A turn started while the mic was on (a quick prompt, say): keep the words
    // in the field and leave the bar. Deferred: this runs during build, and the
    // end notifies the screen.
    if (!old.isSending && widget.isSending && _speech.isBusy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isSending) _speech.endForHidden();
      });
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    final wasBusy = _speech.isBusy;
    final onListeningChanged = widget.onListeningChanged;
    _speech.dispose(); // no host callback for `disposed`: tell the screen after
    if (wasBusy) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => onListeningChanged(false));
    }
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  /// `true` reaches the screen at once. `false` is deferred past the frame in
  /// which a Stop commit asks for the keyboard: the screen hides the
  /// measurement chip while the field has focus, and telling it earlier showed
  /// the chip for one frame between the field mounting and the focus landing
  /// (B-pass 2026-11-14). The callback is captured now: this State may be gone
  /// by then, and the screen guards its own `mounted`.
  void _onBusyChanged(bool busy) {
    final notify = widget.onListeningChanged;
    if (busy) {
      notify(true);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => notify(false));
  }

  // -- speech ---------------------------------------------------------------

  Future<void> _onMicTap() async {
    if (_isLimitReached || widget.isSending) return; // inert, as today
    await _speech.toggle();
  }

  /// The prefix is read at COMMIT time, never at start: `_doSend` can clear the
  /// controller while the field is unmounted, and a prefix captured at start
  /// would resurrect text that was already sent.
  String _join(String words) {
    final typed = widget.controller.text.trim();
    final spoken = words.trim();
    if (typed.isEmpty) return spoken;
    if (spoken.isEmpty) return typed;
    return '$typed $spoken';
  }

  void _writeField(String text) {
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _onSpeechEnd(SpeechSessionEnd end) {
    if (!mounted) return;
    final combined = _join(end.transcript);
    final action = decideSpeechEnd(
      SpeechSessionEnd(
        transcript: combined,
        reason: end.reason,
        failure: end.failure,
        empty: end.empty,
      ),
      minChars: _minChars,
    );
    switch (action) {
      case SpeechEndAction.commit:
        // Stop: the words stay in the field to edit or rephrase. Nothing sent.
        _writeField(combined);
        if (speechEndWantsFocus(end)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.focusNode.requestFocus();
          });
        }
      case SpeechEndAction.send:
        // Write first, then send, exactly as typing; the screen's gate clears
        // the field on a real send and shows the paywall at the limit.
        _writeField(combined);
        widget.onSend(combined);
      case SpeechEndAction.tooShort:
        _writeField(combined);
      case SpeechEndAction.discard:
      case SpeechEndAction.none:
        break;
    }
    final message = SpeechInputCopy.messageFor(end);
    if (message != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: AppTypography.body.copyWith(color: AppColors.textPrimary),
          ),
          backgroundColor: AppColors.card,
        ),
      );
    }
  }

  // -- send / prefill ---------------------------------------------------------

  void _maybeSendText() {
    final text = widget.controller.text.trim();
    if (text.isEmpty || widget.isSending) return;
    // Reuse the screen's gated send path (handles trial + daily cap + paywall).
    widget.onSend(text);
  }

  /// B4 — inserts a composed Compass prefill into the composer and focuses
  /// it (the exact behaviour the compass onSelect previously inlined).
  void _applyPrefill(String prefill) {
    widget.controller.text = prefill;
    widget.controller.selection = TextSelection.collapsed(
      offset: prefill.length,
    );
    widget.focusNode.requestFocus();
  }

  // -- build ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final isLimitReached = _isLimitReached;
    final isWarning = !widget.isPro &&
        widget.messageCount >= AppConstants.freeAiMessagesPerDay - 3;

    return SpeechInputLifecycle(
      controller: _speech,
      child: ListenableBuilder(
        listenable: _speech,
        builder: (context, _) {
          final busy = _speech.isBusy;
          return _HeightReporter(
            onGrew: widget.onHeightGrew,
            child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Only the last messages of a free day are counted out loud.
                if (isWarning) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: CoachGround(
                      radius: AppRadius.sharp,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Text(
                                messagesLeftToday(
                                    AppConstants.freeAiMessagesPerDay -
                                        widget.messageCount),
                                style:
                                    AppTypography.body.copyWith(fontSize: 13),
                              ),
                            ),
                            // FC8: the tappable GO PRO link stays AT the limit
                            // too. ADR-0022: no link in a binary that sells
                            // nothing.
                            if (showsUpgradeAffordance()) ...[
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => showPaywallSheet(context,
                                    feature: 'Higher daily AI coach limit'),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 4, vertical: 6),
                                  child: Text(
                                    'GO PRO',
                                    style: AppTypography.mono.copyWith(
                                      color: AppColors.accent,
                                      letterSpacing: 1.2,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                // F12 · Rounded bubble, 48dp for one line — +, field, mic and send
                // in one box. It grows with the field / live words up to
                // kDictationFieldMaxLines lines (OI-348 Landing 3e). One line is
                // a _kRowHeight row + the 1dp border top and bottom.
                Container(
                  key: const ValueKey('coach_composer_bubble'),
                  constraints: const BoxConstraints(minHeight: 48),
                  decoration: BoxDecoration(
                    color: busy
                        ? Color.alphaBlend(
                            AppColors.bad.withValues(alpha: 0.08), AppColors.bg)
                        : AppColors.input,
                    border: Border.all(
                      color: busy
                          ? AppColors.bad
                          : AppColors.accent.withValues(alpha: 0.27),
                    ),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 0),
                  child: busy ? _buildListeningBar() : _buildIdleRow(isLimitReached),
                ),

              ],
            ),
          ),
          );
        },
      ),
    );
  }

  Widget _buildIdleRow(bool isLimitReached) {
    final isSending = widget.isSending;
    final hasText = widget.controller.text.trim().isNotEmpty;
    final micAvailable = _speech.supported;
    final canMic = micAvailable && !isLimitReached && !isSending;

    // FC8 — composer field hoisted so the limit-reached state can wrap it in a
    // paywall tap target without duplicating the field.
    // OI-348 Landing 3e: the field grows to kDictationFieldMaxLines lines, then
    // scrolls. `TextInputType.text` keeps the `done` action (only `multiline`
    // gets `newline`), so the action key still sends and inserts no newline.
    final composerField = TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      enabled: !isLimitReached,
      minLines: 1,
      maxLines: kDictationFieldMaxLines,
      keyboardType: TextInputType.text,
      // With maxLines 1 the SDK stripped every newline (singleLineFormatter);
      // a multi-line field no longer adds it, so a pasted line break would now
      // reach the coach. Keep today's one-line text (B-pass 3e, seat A F1).
      inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
      strutStyle: kDictationStrut,
      decoration: InputDecoration(
        hintMaxLines: 1,
        hintText: isLimitReached
            ? (showsUpgradeAffordance()
                ? 'Daily limit reached — Go PRO'
                : PurchaseCopy.dailyLimitReached)
            : 'Message',
        hintStyle: AppTypography.body.copyWith(
          fontSize: 14,
          color: isLimitReached ? AppColors.proGold : AppColors.textDim,
        ),
        contentPadding: EdgeInsets.zero,
        isCollapsed: true,
      ).bare,
      style: AppTypography.body.copyWith(fontSize: 14),
      onSubmitted: (_) => _maybeSendText(),
      // While a reply is under way Enter sends nothing and keeps the keyboard.
      onEditingComplete: isSending ? () {} : null,
    );
    // One line stays centred against the button slots; a taller field grows
    // upward and the buttons sit on its last line (the Row aligns to `end`).
    final fieldBox = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _kRowHeight),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: composerField, // a TextField fills the width (T4e: off-text tap)
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // One + for everything the coach can do: photo, log, swap, orders.
        _slot(IconButton(
          icon: Icon(
            Icons.add,
            color: AppColors.accent.withValues(alpha: isSending ? 0.4 : 1),
            size: 24,
          ),
          tooltip: CompassToolsSheet.title,
          onPressed: isSending
              ? null
              : () => CompassToolsSheet.show(
                    context,
                    isPro: widget.isPro,
                    onSelect: (prefill, action) {
                      switch (action) {
                        case CompassAction.photo:
                          widget.onAttach();
                          break;
                        case CompassAction.logWorkout:
                          showLogWorkoutSheet(context, ref);
                          break;
                        case CompassAction.swap:
                          showCoachSwapSheet(context, ref);
                          break;
                        case CompassAction.injuryForm:
                        case CompassAction.scheduleForm:
                        case CompassAction.switchForm:
                        case CompassAction.historyForm:
                          showCompassFormSheet(context, action,
                              onCompose: _applyPrefill);
                          break;
                        case CompassAction.logMeal:
                        case CompassAction.prefill:
                          _applyPrefill(prefill);
                          break;
                      }
                    },
                  ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 40, minHeight: 36),
        )),
        Expanded(
          // FC8: at the daily limit the composer TextField is disabled;
          // wrap it so a tap opens the paywall (the gold "Go PRO" hint the
          // user actually taps). Below the limit it's the plain field, so
          // typing/focus behave exactly as before.
          child: isLimitReached
              ? GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showPaywallSheet(context,
                      feature: 'Higher daily AI coach limit'),
                  child: fieldBox,
                )
              : fieldBox,
        ),
        // The mic stays inside the box; dictating onto typed words appends.
        if (micAvailable)
          _slot(Semantics(
            button: true,
            enabled: canMic,
            label: SpeechInputCopy.semanticsStart,
            child: IconButton(
              icon: Icon(Icons.mic,
                  color: AppColors.accent.withValues(alpha: canMic ? 1 : 0.4),
                  size: 22),
              tooltip: SpeechInputCopy.tapToSpeak,
              onPressed: canMic ? _onMicTap : null,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 36),
            ),
          )),
        // The send arrow joins when there is something to send (200 ms).
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (child, anim) =>
              FadeTransition(opacity: anim, child: child),
          child: hasText || !micAvailable
              ? KeyedSubtree(
                  key: const ValueKey('coach_send'),
                  child: _slot(Semantics(
                  button: true,
                  enabled: hasText && !isSending && !isLimitReached,
                  label: SpeechInputCopy.semanticsSend,
                  child: GestureDetector(
                    onTap: () {
                      if (isLimitReached) return;
                      _maybeSendText();
                    },
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(
                            alpha: hasText && !isSending && !isLimitReached
                                ? 1
                                : 0.35),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.arrow_upward,
                          color: AppColors.bg, size: 20),
                    ),
                  ),
                )))
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  /// The bar while a session runs: Cancel (X) on the left, the live words with
  /// the NEWEST in view, Stop and Send on the right. In `starting` only Cancel
  /// is live (Stop and Send sit where the mic was, and a double tap on the mic
  /// must not end the session it just started).
  Widget _buildListeningBar() {
    final listening = _speech.state == SpeechInputState.listening;
    final words = _speech.liveText.trim();
    final canSend = listening && words.length >= _minChars;

    // The Row aligns to `end` so the buttons sit on the last line of wrapped
    // words (OI-348 Landing 3e); the dot and the clock live in a slot-high box
    // so they stay centred against the X button.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _slot(Semantics(
          button: true,
          label: SpeechInputCopy.semanticsCancel,
          child: IconButton(
            icon: const Icon(Icons.close, color: AppColors.textDim, size: 20),
            tooltip: SpeechInputCopy.cancel,
            onPressed: _speech.cancel,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          ),
        )),
        SizedBox(
          height: _kRowHeight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                key: const ValueKey('coach_listening_dot'),
                width: 9,
                height: 9,
                decoration: const BoxDecoration(
                  color: AppColors.bad,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<Duration>(
                valueListenable: _speech.elapsed,
                builder: (context, elapsed, _) {
                  final secs = elapsed.inSeconds;
                  final clock =
                      '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
                  return Text(
                    clock,
                    key: const ValueKey('coach_listening_clock'),
                    style: AppTypography.mono.copyWith(
                      fontSize: 13,
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _LiveWords(
            text: words,
            hint: SpeechInputCopy.listeningHint,
            minHeight: _kRowHeight,
          ),
        ),
        const SizedBox(width: 6),
        _slot(Semantics(
          button: true,
          enabled: listening,
          label: SpeechInputCopy.semanticsStop,
          child: GestureDetector(
            onTap: listening ? _speech.stop : null,
            child: AnimatedOpacity(
              opacity: listening ? 1.0 : 0.35,
              duration: const Duration(milliseconds: 200),
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.bad, width: 2),
                ),
                child: const Icon(Icons.stop, color: AppColors.bad, size: 18),
              ),
            ),
          ),
        )),
        const SizedBox(width: 6),
        _slot(Semantics(
          button: true,
          enabled: canSend,
          label: SpeechInputCopy.semanticsSend,
          child: GestureDetector(
            onTap: canSend ? _speech.send : null,
            child: AnimatedOpacity(
              opacity: canSend ? 1.0 : 0.35,
              duration: const Duration(milliseconds: 200),
              child: Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: AppColors.accent,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.arrow_upward,
                    color: AppColors.bg, size: 18),
              ),
            ),
          ),
        )),
      ],
    );
  }
}

/// The live words, wrapped (OI-348 Landing 3e, reversing voice-input-unified
/// D4's single line). Up to [kDictationFieldMaxLines] lines every word shows;
/// past that the box stays at that height and shows the NEWEST lines (a
/// reversed vertical scroll holds offset 0 at the end). One line stays
/// centred in the [minHeight] row.
class _LiveWords extends StatelessWidget {
  const _LiveWords({
    required this.text,
    required this.hint,
    required this.minHeight,
  });

  final String text;
  final String hint;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final empty = text.isEmpty;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: dictationMaxHeight(context)),
          child: SingleChildScrollView(
            key: const ValueKey('coach_live_words_viewport'),
            reverse: true,
            physics: const NeverScrollableScrollPhysics(),
            child: SizedBox(
              width: double.infinity,
              child: Text(
                empty ? hint : text,
                key: const ValueKey('coach_live_words'),
                softWrap: true,
                strutStyle: kDictationStrut,
                style: AppTypography.body.copyWith(
                  fontSize: 14,
                  color: empty ? AppColors.textDim : AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reports, once after the frame, how much taller its child grew in a layout
/// (OI-348 Landing 3e, plan C4). The first layout only records the height; the
/// height is recorded on EVERY layout (a shrink included) before anything is
/// scheduled, so only a step that grows reports, by exactly that step.
class _HeightReporter extends SingleChildRenderObjectWidget {
  const _HeightReporter({required this.onGrew, required super.child});

  final ValueChanged<double>? onGrew;

  @override
  _RenderHeightReporter createRenderObject(BuildContext context) =>
      _RenderHeightReporter(onGrew);

  @override
  void updateRenderObject(
      BuildContext context, _RenderHeightReporter renderObject) {
    renderObject.onGrew = onGrew;
  }
}

class _RenderHeightReporter extends RenderProxyBox {
  _RenderHeightReporter(this.onGrew);

  ValueChanged<double>? onGrew;
  double? _lastHeight;

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    final previous = _lastHeight;
    _lastHeight = height;
    if (previous == null) return; // first layout: record only
    final delta = height - previous;
    if (delta <= 0 || onGrew == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!attached) return;
      onGrew?.call(delta);
    });
  }
}

/// What a free account reads over the text box for its last messages.
String messagesLeftToday(int left) => switch (left) {
      <= 0 => 'No messages left today',
      1 => '1 message left today',
      _ => '$left messages left today',
    };
