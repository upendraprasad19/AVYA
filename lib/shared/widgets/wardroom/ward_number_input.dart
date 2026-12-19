/// `WardNumberInput` — the ONE number field (plan
/// `docs/plans/number-field-3a.md`, founder 2026-12-14).
///
/// Every visual is the caller's (`style`, `decoration`, `textAlign`); the
/// behaviour is fixed here:
/// - a decimal keypad when the field takes decimals, a number pad otherwise;
/// - `NumberInputFormatter`: digits and one separator (a comma becomes a
///   dot), never stricter than the value already there, never rewritten into
///   a range;
/// - Next between fields, Done on the [last] one;
/// - the tap that FOCUSES the field selects its whole text, so one keystroke
///   replaces a value the app filled in; a tap inside a field that already
///   has focus places the caret as usual. Focus by Next or by code selects
///   all too (the SDK's `selectAllOnFocus`), and so does [autofocus], once.
///   None of this ever changes the text.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:icanbefitter/core/utils/number_input.dart';

class WardNumberInput extends StatefulWidget {
  const WardNumberInput({
    super.key,
    required this.controller,
    required this.maxIntDigits,
    required this.maxDecimals,
    this.focusNode,
    this.autofocus = false,
    this.last = false,
    this.onChanged,
    this.onEditingComplete,
    this.extraFormatters = const <TextInputFormatter>[],
    this.style,
    this.decoration = const InputDecoration(),
    this.textAlign = TextAlign.start,
    this.semanticsLabel,
    this.selectOnFocusAndTap = true,
    this.selectAllOnEveryTap = false,
    this.enabled = true,
    this.fieldKey,
  });

  final TextEditingController controller;
  final int maxIntDigits;
  final int maxDecimals;
  final FocusNode? focusNode;
  final bool autofocus;

  /// The last field of its form: Done on the keypad, and Done unfocuses.
  final bool last;
  final ValueChanged<String>? onChanged;
  /// Runs on Next / Done BEFORE this widget moves focus itself; it must not
  /// move focus (that would hop twice).
  final VoidCallback? onEditingComplete;
  final List<TextInputFormatter> extraFormatters;
  final TextStyle? style;
  final InputDecoration decoration;
  final TextAlign textAlign;

  /// Spoken label when the visible label is a separate widget. Keep it
  /// constant for the field's life: the wrapper must never come and go
  /// (a remount would drop focus and the keyboard).
  final String? semanticsLabel;

  /// Opt-out of every select-all (none of today's callers).
  final bool selectOnFocusAndTap;

  /// Every tap selects the whole text, not only the tap that focuses the
  /// field (number-field 3c-2a). The Train set row passes it for a FADED box,
  /// which holds the app's own prefill: a second tap there still selects it
  /// all, as it always did. Needs [selectOnFocusAndTap].
  final bool selectAllOnEveryTap;

  /// False makes the field read-only and unfocusable (forwarded to the
  /// inner `TextField`; number-field 3b: a locked custom food).
  final bool enabled;

  /// A key put on the inner `TextField` itself (number-field 3b), so a test
  /// that reads `tester.widget<TextField>(find.byKey(k))` finds the field.
  /// The widget's own `key` stays on this wrapper.
  final Key? fieldKey;

  @override
  State<WardNumberInput> createState() => _WardNumberInputState();
}

class _WardNumberInputState extends State<WardNumberInput> {
  FocusNode? _ownNode;
  FocusNode get _node => widget.focusNode ?? (_ownNode ??= FocusNode());

  /// Whether the field had focus when the latest pointer went down. Read by
  /// [_onTap]: false means this tap is the one that focuses the field.
  bool _focusedAtDown = false;
  bool _autofocusSelected = false;

  @override
  void initState() {
    super.initState();
    _node.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(WardNumberInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldNode = oldWidget.focusNode ?? _ownNode;
    if (oldNode != _node) {
      oldNode?.removeListener(_onFocusChange);
      _node.addListener(_onFocusChange);
    }
  }

  @override
  void dispose() {
    _node.removeListener(_onFocusChange);
    _ownNode?.dispose();
    super.dispose();
  }

  void _selectAll() {
    final text = widget.controller.text;
    widget.controller.selection =
        TextSelection(baseOffset: 0, extentOffset: text.length);
  }

  /// Autofocus is an "internal" focus change for the SDK, so its
  /// `selectAllOnFocus` does not fire: select once after the frame.
  void _onFocusChange() {
    if (!widget.selectOnFocusAndTap || !widget.autofocus) return;
    if (_autofocusSelected || !_node.hasFocus) return;
    _autofocusSelected = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _node.hasFocus) _selectAll();
    });
  }

  /// Runs after the tap's own caret placement.
  void _onTap() {
    if (widget.selectOnFocusAndTap &&
        (!_focusedAtDown || widget.selectAllOnEveryTap)) {
      _selectAll();
    }
  }

  /// A set `onEditingComplete` replaces the SDK's own Next / Done handling,
  /// so one is passed only when needed, and then does that work itself:
  /// the caller's [WardNumberInput.onEditingComplete] runs FIRST, then this
  /// widget moves focus (next field, or unfocus on [WardNumberInput.last]).
  /// A caller must therefore never move focus in its own callback, or focus
  /// hops twice.
  VoidCallback? get _editingComplete {
    if (!widget.last && widget.onEditingComplete == null) return null;
    return () {
      widget.onEditingComplete?.call();
      if (widget.last) {
        _node.unfocus();
      } else {
        _node.nextFocus();
      }
    };
  }

  @override
  Widget build(BuildContext context) {
    Widget field = Listener(
      onPointerDown: (_) => _focusedAtDown = _node.hasFocus,
      child: TextField(
        key: widget.fieldKey,
        enabled: widget.enabled,
        controller: widget.controller,
        focusNode: _node,
        autofocus: widget.autofocus,
        keyboardType:
            TextInputType.numberWithOptions(decimal: widget.maxDecimals > 0),
        textInputAction:
            widget.last ? TextInputAction.done : TextInputAction.next,
        inputFormatters: [
          NumberInputFormatter(
            maxIntDigits: widget.maxIntDigits,
            maxDecimals: widget.maxDecimals,
          ),
          ...widget.extraFormatters,
        ],
        selectAllOnFocus: widget.selectOnFocusAndTap,
        onTap: _onTap,
        onChanged: widget.onChanged,
        onEditingComplete: _editingComplete,
        style: widget.style,
        decoration: widget.decoration,
        textAlign: widget.textAlign,
      ),
    );
    final label = widget.semanticsLabel;
    if (label != null) {
      field = Semantics(label: label, textField: true, child: field);
    }
    return field;
  }
}
