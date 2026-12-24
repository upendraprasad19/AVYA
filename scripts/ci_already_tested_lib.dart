// scripts/ci_already_tested_lib.dart
//
// Did the pull request already test, green, exactly the content that was just pushed to `main`? Pure core of
// scripts/ci_already_tested.dart; the rule and its proof: docs/plans/main-tested-once.md section 2.
//
// A wrong `true` leaves `main` green although a test never ran on its content, so every missing or unexpected answer is
// `false` with a reason, and "green" is not defined here: it is `evaluateCheckRuns`, the judgement that allowed the merge.

import 'land_pr_lib.dart' show sweepLegNamePrefix, sweepsRan;
import 'safe_pr_merge_lib.dart' show evaluateCheckRuns;

class Tested {
  /// The unit-test matrix ran green on this content.
  final bool core;

  /// The plan-generator sweeps did too. Never true without [core].
  final bool sweeps;
  final String reason;
  const Tested.no(this.reason)
      : core = false,
        sweeps = false;
  const Tested.yes({required this.sweeps, required this.reason}) : core = true;
}

/// What git says about the pushed commit.
class PushedCommit {
  final String sha;
  final List<String> parents;
  final String tree;
  final String? secondParentTree;
  final bool firstIsAncestorOfSecond;
  const PushedCommit(
      {required this.sha,
      required this.parents,
      required this.tree,
      required this.secondParentTree,
      required this.firstIsAncestorOfSecond});
}

/// Rules 1 and 2. Null when the content is the pull request head's content, else why not.
String? contentProblem(PushedCommit c, {required String before}) {
  if (c.parents.length != 2) return 'the pushed commit has ${c.parents.length} parent(s), not the two of a merge';
  if (before != c.parents.first) return 'more than one commit was pushed, or main was moved';
  if (!c.firstIsAncestorOfSecond) return 'the pull request did not hold the latest main when it was merged';
  if (c.tree.isEmpty || c.tree != c.secondParentTree) return "the merge's content is not the pull request head's content";
  return null;
}

/// Rule 3, over `GET repos/{repo}/commits/{sha}/pulls`. Null when the one pull request merged as [c] into `main`.
String? pullProblem(Object? pulls, PushedCommit c, {required String repo}) {
  if (pulls is! List) return 'GitHub did not say which pull request this is';
  if (pulls.length != 1) return '${pulls.length} pull requests are listed for this commit, not 1';
  final p = pulls.single;
  if (p is! Map) return 'the pull request could not be read';
  final base = p['base'], head = p['head'];
  if (p['merged_at'] == null || p['merge_commit_sha'] != c.sha) return 'the pull request was not merged as this commit';
  if (base is! Map || base['ref'] != 'main') return 'the pull request was not into main';
  if (head is! Map || head['sha'] != c.parents[1]) return 'the pull request had another head';
  final from = head['repo'];
  if (from is! Map || from['full_name'] != repo) return 'the pull request came from another repository';
  return null;
}

/// Every leg 1..N of the sweep matrix has a check run, N being the total its own name states (`... shard 2/5`).
bool allSweepLegsPresent(List<Map<String, dynamic>> checkRuns) {
  final seen = <int>{};
  final totals = <int>{};
  for (final r in checkRuns) {
    final name = '${r['name']}';
    if (!name.startsWith(sweepLegNamePrefix)) continue;
    final m = RegExp(r'(\d+)/(\d+)$').firstMatch(name);
    if (m == null) return false;
    seen.add(int.parse(m.group(1)!));
    totals.add(int.parse(m.group(2)!));
  }
  return totals.length == 1 && seen.length == totals.single && seen.every((n) => n >= 1 && n <= totals.single);
}

/// Rule 4 and the sweeps. [checkRuns] are the check runs of the pull request's head; [sweeps] is `sweepsWord` over its legs.
Tested decideTested({required List<Map<String, dynamic>>? checkRuns, required String sweeps}) {
  final green = evaluateCheckRuns(checkRuns);
  if (!green.ok) return Tested.no("the pull request's checks are not green now: ${green.reasons.join('; ')}");
  return sweeps == sweepsRan && allSweepLegsPresent(checkRuns!)
      ? const Tested.yes(sweeps: true, reason: 'the pull request tested this content, sweeps included')
      : Tested.yes(sweeps: false, reason: 'the pull request tested this content; its sweeps: $sweeps');
}
