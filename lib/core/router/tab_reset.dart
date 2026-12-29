/// What a tap on the bottom bar closes (plan `docs/plans/tab-bar-home.md`).
///
/// A tab shows its first screen, except where that would lose something. Only
/// what is MARKED view-only is closed on the way into a tab: closing a route
/// runs its "dismissed" code, and for some sheets that code does something (the
/// readiness check-in starts the workout). An unmarked route is left as it was.
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

final Expando<bool> _viewOnly = Expando<bool>('viewOnlyRoute');

/// Marks the route around [child] as view-only: nothing is typed there, nothing
/// is in flight, and closing it runs no side effect. Put it inside the builder
/// of the page, pushed route or sheet.
class ViewOnlyRoute extends StatelessWidget {
  const ViewOnlyRoute({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route != null) _viewOnly[route] = true;
    return child;
  }
}

bool isViewOnlyRoute(Route<dynamic> route) => _viewOnly[route] ?? false;

final Set<_UnsavedChangesState> _holders = <_UnsavedChangesState>{};

/// A form page that asks before a tap on its own tab discards what was changed.
/// [isUnsaved] is read at tap time.
class UnsavedChanges extends StatefulWidget {
  const UnsavedChanges({
    super.key,
    required this.isUnsaved,
    required this.child,
  });

  final bool Function() isUnsaved;
  final Widget child;

  @override
  State<UnsavedChanges> createState() => _UnsavedChangesState();
}

class _UnsavedChangesState extends State<UnsavedChanges> {
  @override
  void initState() {
    super.initState();
    _holders.add(this);
  }

  @override
  void dispose() {
    _holders.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

bool _hasUnsavedChanges(NavigatorState navigator) => _holders.any((holder) =>
    holder.mounted &&
    Navigator.of(holder.context) == navigator &&
    holder.widget.isUnsaved());

void _closeViewOnly(NavigatorState? navigator) =>
    navigator?.popUntil((route) => route.isFirst || !isViewOnlyRoute(route));

/// The bottom bar's handler. One per shell.
class TabTapHandler {
  TabTapHandler(this.branchKeys);

  /// The navigator key of each tab, in tab order.
  final List<GlobalKey<NavigatorState>> branchKeys;

  /// The last tap, so a quick second tap cancels the first one's closing.
  int _tap = 0;

  Future<void> onSelected(
    BuildContext context,
    StatefulNavigationShell shell,
    int index,
  ) async {
    final tap = ++_tap;
    if (index != shell.currentIndex) {
      // Switch FIRST. Popping a page of a tab that is not shown leaves it in
      // go_router's saved list: its button then does nothing.
      shell.goBranch(index);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (tap == _tap) _closeViewOnly(branchKeys[index].currentState);
      });
      return;
    }
    final navigator = branchKeys[index].currentState;
    if (navigator != null && _hasUnsavedChanges(navigator)) {
      if (!await confirmDiscardChanges(context)) return;
      if (!context.mounted || tap != _tap) return;
    }
    _closeViewOnly(navigator);
    shell.goBranch(index, initialLocation: true);
  }
}

/// True when the user chose to discard.
Future<bool> confirmDiscardChanges(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('What you changed on this screen is not saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    ) ??
    false;
