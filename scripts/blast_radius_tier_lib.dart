// scripts/blast_radius_tier_lib.dart
//
// The tier of a path under docs/blast_radius.yaml: default tier, globs in declaration order, FIRST match wins.
// Moved out of scripts/check_plan_review_record_exists.dart (docs/plans/strict-tier-ci-first.md) so that the gate and
// scripts/review_binding_lib.dart decide "is this strict?" with one function. Pure: no File, no Process.
library;

const List<String> blastTierOrder = ['feature', 'account', 'platform', 'catastrophic'];

/// -1 for a name that is not a tier. Callers must refuse it, never rank it.
int blastTierRank(String t) => blastTierOrder.indexOf(t);

String maxBlastTier(String a, String b) => blastTierRank(a) >= blastTierRank(b) ? a : b;

class BlastTierRule {
  BlastTierRule(this.glob, this.tier);

  final String glob;
  final String tier;
}

typedef BlastRegistry = ({String defaultTier, List<BlastTierRule> rules});

BlastRegistry parseBlastRegistry(String content) {
  final rules = <BlastTierRule>[];
  var defaultTier = 'feature';
  for (final raw in content.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('default_tier:')) {
      final m = RegExp(r'default_tier:\s*([a-z]+)').firstMatch(line);
      if (m != null) defaultTier = m.group(1)!;
      continue;
    }
    if (!line.startsWith('-')) continue;
    final g = RegExp(r'glob:\s*"([^"]+)"').firstMatch(line);
    final t = RegExp(r'tier:\s*([a-z]+)').firstMatch(line);
    if (g != null && t != null) rules.add(BlastTierRule(g.group(1)!, t.group(1)!));
  }
  return (defaultTier: defaultTier, rules: rules);
}

RegExp blastGlobToRegExp(String glob) {
  final buf = StringBuffer('^');
  var i = 0;
  while (i < glob.length) {
    final ch = glob[i];
    if (ch == '*' && i + 1 < glob.length && glob[i + 1] == '*') {
      buf.write('.*');
      i += 2;
      if (i < glob.length && glob[i] == '/') i += 1;
    } else if (ch == '*') {
      buf.write('[^/]*');
      i += 1;
    } else if (ch == '?') {
      buf.write('.');
      i += 1;
    } else if ('.()[]{}+^\$|\\'.contains(ch)) {
      buf.write('\\$ch');
      i += 1;
    } else {
      buf.write(ch);
      i += 1;
    }
  }
  buf.write(r'$');
  // dotAll: `**` and `?` compile to `.`, which does not match a line terminator, so a file named
  // `lib/features/auth/re<LF>set.dart` matched no rule and fell to default_tier. The path lists are
  // NUL-separated, so the name arrives verbatim and the matcher must take it verbatim too.
  return RegExp(buf.toString(), dotAll: true);
}

String blastTierFor(String path, BlastRegistry reg) {
  for (final rule in reg.rules) {
    if (blastGlobToRegExp(rule.glob).hasMatch(path)) return rule.tier;
  }
  return reg.defaultTier;
}
