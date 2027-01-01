import 'package:flutter/widgets.dart';

final Set<_UnsavedWorkState> _marks = <_UnsavedWorkState>{};

/// Whether anything in the app would be lost with the page right now.
bool anyUnsavedWork() => _marks.any((m) => m.widget.isUnsaved());

/// Marks work that only its own screen knows about (an upload, a dictation), so
/// that a refresh of the web page asks first. Text in a field needs no mark.
class UnsavedWork extends StatefulWidget {
  const UnsavedWork({super.key, required this.isUnsaved, required this.child});

  /// Read when somebody asks, not when this builds.
  final bool Function() isUnsaved;
  final Widget child;

  @override
  State<UnsavedWork> createState() => _UnsavedWorkState();
}

class _UnsavedWorkState extends State<UnsavedWork> {
  @override
  void initState() {
    super.initState();
    _marks.add(this);
  }

  @override
  void dispose() {
    _marks.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
