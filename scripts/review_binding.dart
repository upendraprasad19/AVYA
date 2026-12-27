// scripts/review_binding.dart -- do the accepted reviews of a strict change cover the exact code that lands?
//
//   dart scripts/review_binding.dart --base <rev> --head <rev> --branch <name> [--landed <merge commit>]
//
// The rule is in scripts/review_binding_lib.dart (plan: docs/plans/strict-tier-ci-first.md). The last line of stdout is
// `binding: not-strict | ok | refused | unreadable`. Exit 0 = not-strict or ok, 1 = refused, 2 = unreadable or bad usage.
// The name has no `check_` prefix on purpose: it needs arguments, so the gate loops of pre-commit and CI must not run it.
import 'dart:io';

import 'review_binding_lib.dart';

void main(List<String> args) {
  final o = <String, String>{};
  for (var i = 0; i < args.length; i += 2) {
    final k = args[i];
    if (!const {'--base', '--head', '--branch', '--landed'}.contains(k) || o.containsKey(k) || i + 1 >= args.length || args[i + 1].isEmpty) {
      o.clear();
      break;
    }
    o[k] = args[i + 1];
  }
  if (o['--base'] == null || o['--head'] == null || o['--branch'] == null) {
    stderr.writeln('usage: dart scripts/review_binding.dart --base <rev> --head <rev> --branch <name> [--landed <merge commit>]');
    stdout.writeln('binding: unreadable');
    exit(2);
  }
  final r = checkReviewBinding(reviewBindingGit(),
      base: o['--base']!, head: o['--head']!, branch: o['--branch']!, landed: o['--landed']);
  if (r.tier != null) stdout.writeln('tier: ${r.tier}');
  for (final why in r.reasons) {
    stdout.writeln('  - $why');
  }
  stdout.writeln('binding: ${r.word.word}');
  exit(r.allowsMerge ? 0 : (r.word == BindingWord.refused ? 1 : 2));
}
