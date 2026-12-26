/// OI-538 Landing 3d-ii (B-pass seat C): the ONE label both swap cards show
/// for the target, from the row the swap write itself resolves
/// (`SwapService.targetRow`, given the typed value verbatim, as the write is).
/// A target the write refuses says so before APPLY; a found row with no name
/// shows the typed value, which is what the write stores as the name then.
String swapTargetLabel(Map<String, dynamic>? target, String typed) {
  if (target == null) return 'Not in your exercise library: $typed';
  return target['name']?.toString() ?? typed;
}
