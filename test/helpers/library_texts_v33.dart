// Seed v33 (docs/plans/seven-exercise-texts.md, OI-766): `default_reps` of seven rows says what the row is counted in. A test that
// rebuilds a bundle shipped before v33 passes each row through [beforeV33] in its digest. Id -> (text at v32, text at v33), by hand.
const textsV33 = <String, (String, String)>{
  'E055': ('8-10 each', '30-60 sec'), // Dead Bug
  'E067': ('30 sec', '20-30'), // Mountain Climber, the one counted in reps
  'E083': ('5-8 reps each side', '30-60 sec each'), // World's Greatest Stretch
  'E085': ('10-15 reps', '30-60 sec'), // Cat-Cow Stretch
  'E135': ('20 meters', '30-60 sec'), // Bear Crawl
  'E136': ('20 meters', '30-60 sec'), // Crab Walk
  'G1368': ('10 each direction each foot', '20-30 sec each'), // Ankle Circles
};

/// [row] as it shipped at v32; every other row as given.
Map<String, dynamic> beforeV33(Map<String, dynamic> row) {
  final t = textsV33[row['id']];
  return t == null ? row : {for (final e in row.entries) e.key: e.key == 'default_reps' ? t.$1 : e.value};
}
