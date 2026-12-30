// What people call an exercise, and the name the library has for it (web check
// O8, plan docs/plans/web-check-coach-food-home.md, C2): the coach sends the
// words the user typed ("running", "barbell row"), and no library row says them.
//
// Not `name_aliases` of the library: those are searched by the pickers and copied
// to the cloud, so one more would need a new library version and a migration.
// Asked LAST, after every real name and alias (`SwapService.coachExerciseByName`),
// so an entry never hides one: common_exercise_names_test.dart holds that, and
// that every target exists. A plural of a library name needs no
// entry (`singularExerciseKey`).

import '../utils/exercise_name_identity.dart';

const Map<String, List<String>> kCommonExerciseNames = {
  'Running (Treadmill)': [
    'running',
    'run',
    'treadmill',
    'treadmill run',
    'treadmill running',
    'jog',
    'jogging',
  ],
  'Cycling (Stationary)': [
    'cycling',
    'stationary bike',
    'exercise bike',
    'spin bike',
    'stationary cycling',
    'indoor cycling',
  ],
  'Jump Rope': [
    'skipping',
    'skipping rope',
    'rope skipping',
    'rope jumping',
    'jump roping',
  ],
  'Rowing Machine': [
    'rowing',
    'row machine',
    'rower',
    'indoor rowing',
    'erg',
  ],
  'Burpee': [
    'burpees',
  ],
  'Box Jump': [
    'box jumps',
  ],
  'Mountain Climber': [
    'mountain climbers',
  ],
  'Elliptical Trainer': [
    'elliptical',
    'cross trainer',
  ],
  'Stairmaster (Time)': [
    'stairmaster',
    'stair climber',
  ],
  'Barbell Bench Press': [
    'bench press',
    'barbell bench',
    'bench',
    'flat bench press',
    'flat bench',
    'chest press barbell',
    'flat barbell bench press',
  ],
  'Dumbbell Bench Press': [
    'dumbbell bench',
    'flat dumbbell press',
    'dumbbell chest press',
    'dumbbell press flat',
  ],
  'Incline Barbell Bench Press': [
    'incline bench press',
    'incline bench',
    'incline barbell press',
  ],
  'Incline Dumbbell Press': [
    'incline dumbbell bench press',
    'dumbbell incline press',
    'dumbbell incline bench press',
  ],
  'Decline Barbell Bench Press': [
    'decline bench press',
    'decline bench',
  ],
  'Push Up': [
    'push ups',
    'pushup',
    'pushups',
    'press up',
    'press ups',
  ],
  'Dumbbell Fly': [
    'dumbbell flys',
    'dumbbell flyes',
    'chest fly',
    'chest flys',
    'dumbbell flies',
  ],
  'Cable Fly': [
    'cable flys',
    'cable flyes',
  ],
  'Chest Dip': [
    'dips',
    'dip',
    'chest dips',
    'parallel bar dips',
  ],
  'Machine Chest Press': [
    'chest press machine',
    'machine press',
    'chest press',
  ],
  'Pike Push Up': [
    'pike push ups',
    'pike pushup',
    'pike pushups',
  ],
  'Barbell Overhead Press': [
    'overhead press',
    'ohp',
    'military press',
    'shoulder press barbell',
    'barbell shoulder press',
    'standing press',
    'strict press',
  ],
  'Dumbbell Shoulder Press': [
    'shoulder press',
    'dumbbell overhead press',
    'seated dumbbell press',
    'dumbbell shoulder presses',
  ],
  'Lateral Raise': [
    'lateral raises',
    'side raise',
    'side raises',
    'side lateral raise',
    'dumbbell lateral raise',
  ],
  'Face Pull': [
    'face pulls',
  ],
  'Front Raise': [
    'front raises',
    'dumbbell front raise',
  ],
  'Close Grip Bench Press': [
    'close grip bench',
  ],
  'Tricep Pushdown (Cable)': [
    'tricep pushdown',
    'triceps pushdown',
    'tricep pushdowns',
    'triceps pushdowns',
    'pushdown',
    'cable pushdown',
  ],
  'Cable Rope Pushdown': [
    'rope pushdown',
    'tricep rope pushdown',
    'rope pushdowns',
  ],
  'Skull Crusher': [
    'skull crushers',
    'skullcrusher',
    'skullcrushers',
    'lying tricep extension',
  ],
  'Overhead Tricep Extension': [
    'tricep extension',
    'overhead triceps extension',
    'tricep extensions',
  ],
  'Diamond Push Up': [
    'diamond push ups',
    'diamond pushup',
    'diamond pushups',
  ],
  'Deadlift': [
    'deadlifts',
    'conventional deadlift',
    'barbell deadlift',
  ],
  'Pull Up': [
    'pull ups',
    'pullup',
    'pullups',
  ],
  'Chin Up': [
    'chin ups',
    'chinup',
    'chinups',
  ],
  'Barbell Bent Over Row': [
    'barbell row',
    'barbell rows',
    'bent over row',
    'bent over rows',
    'bent over barbell row',
  ],
  'Dumbbell Row': [
    'dumbbell rows',
    'one arm dumbbell row',
    'single arm dumbbell row',
    'one arm row',
  ],
  'Lat Pulldown': [
    'lat pulldowns',
    'lat pull down',
    'lat pull downs',
    'pulldown',
    'pulldowns',
  ],
  'Seated Cable Row': [
    'cable row',
    'cable rows',
    'seated row',
    'seated rows',
    'seated cable rows',
  ],
  'T-Bar Row': [
    't bar rows',
  ],
  'Chest Supported Row': [
    'chest supported rows',
  ],
  'Barbell Curl': [
    'barbell curls',
    'barbell bicep curl',
  ],
  'Dumbbell Curl': [
    'bicep curl',
    'bicep curls',
    'biceps curl',
    'biceps curls',
    'dumbbell curls',
    'dumbbell bicep curl',
  ],
  'Hammer Curl': [
    'hammer curls',
    'dumbbell hammer curl',
  ],
  'Concentration Curl': [
    'concentration curls',
  ],
  'Cable Curl': [
    'cable curls',
    'cable bicep curl',
  ],
  'Preacher Curl': [
    'preacher curls',
  ],
  'Barbell Back Squat': [
    'squat',
    'squats',
    'back squat',
    'back squats',
    'barbell squat',
    'barbell squats',
  ],
  'Front Squat': [
    'front squats',
  ],
  'Goblet Squat': [
    'goblet squats',
  ],
  'Leg Press': [
    'leg presses',
    'leg press machine',
  ],
  'Hack Squat': [
    'hack squats',
  ],
  'Bulgarian Split Squat': [
    'bulgarian split squats',
    'bulgarian squat',
    'bulgarian squats',
  ],
  'Bodyweight Squat': [
    'bodyweight squats',
    'air squat',
    'air squats',
  ],
  'Walking Lunge': [
    'lunge',
    'lunges',
    'walking lunges',
  ],
  'Leg Extension': [
    'leg extensions',
    'knee extension',
  ],
  'Step Up': [
    'step ups',
    'stepup',
    'stepups',
  ],
  'Romanian Deadlift': [
    'rdl',
    'rdls',
    'romanian deadlifts',
    'barbell rdl',
  ],
  'Hip Thrust': [
    'hip thrusts',
    'barbell hip thrust',
  ],
  'Glute Bridge': [
    'glute bridges',
  ],
  'Leg Curl (Lying)': [
    'leg curl',
    'leg curls',
    'hamstring curl',
    'hamstring curls',
    'lying leg curl',
    'lying leg curls',
  ],
  'Machine Seated Leg Curl': [
    'seated leg curl',
    'seated leg curls',
  ],
  'Sumo Deadlift': [
    'sumo deadlifts',
  ],
  'Standing Calf Raise': [
    'calf raise',
    'calf raises',
    'standing calf raises',
  ],
  'Seated Calf Raise': [
    'seated calf raises',
  ],
  'Plank': [
    'planks',
    'front plank',
  ],
  'Dead Bug': [
    'dead bugs',
  ],
  'Cable Crunch': [
    'cable crunches',
  ],
  'Hanging Leg Raise': [
    'hanging leg raises',
  ],
  'Ab Wheel Rollout': [
    'ab wheel',
    'ab roller',
    'ab rollout',
  ],
  'Russian Twist': [
    'russian twists',
  ],
  'Reverse Crunch': [
    'reverse crunches',
  ],
  'Crunches': [
    'crunch',
    'ab crunch',
  ],
  'Bicycle Crunch': [
    'bicycle crunches',
  ],
  'Surya Namaskar': [
    'sun salutation',
    'sun salutations',
    'surya namaskars',
  ],
  'Power Clean': [
    'power cleans',
  ],
  'Trap Bar Deadlift': [
    'trap bar deadlifts',
    'hex bar deadlift',
  ],
  'Farmers Carry': [
    'farmer carry',
    'farmer\'s carry',
  ],
  'Farmers Walk': [
    'farmers walks',
    'farmer walk',
    'farmer\'s walk',
  ],
  'Arnold Press': [
    'arnold presses',
  ],
  'Shrug': [
    'shrugs',
    'dumbbell shrug',
  ],
  'Hip Abduction Machine': [
    'hip abduction',
    'hip abductor',
  ],
  'Inverted Row': [
    'inverted rows',
  ],
  'Wall Sit': [
    'wall sits',
  ],
  'Bench Dips': [
    'bench dip',
  ],
  'Battle Ropes': [
    'battle rope',
    'battling ropes',
  ],
  'Hollow Body Hold': [
    'hollow hold',
  ],
  'Cable Crossover': [
    'cable crossovers',
  ],
};

final Map<String, String> _libraryNameOf = {
  for (final MapEntry(key: name, value: said) in kCommonExerciseNames.entries)
    for (final s in said) commonNameKey(s): name,
};

/// [exerciseDuplicateKey] with a hyphen read as a space and the three short
/// forms written out. For this table alone: the shared key guards against two
/// exercises of one name and stays strict.
String commonNameKey(String name) {
  const short = {'db': 'dumbbell', 'bb': 'barbell', 'kb': 'kettlebell'};
  return exerciseDuplicateKey(name.replaceAll('-', ' '))
      .split(' ')
      .map((w) => short[w] ?? w)
      .join(' ');
}

/// [key] with its last word in the singular ("dumbbell lunges"), or null when
/// that is no other word ("bench press").
String? singularExerciseKey(String key) {
  if (key.endsWith('presses') || key.endsWith('ches')) {
    return key.substring(0, key.length - 2);
  }
  final last = key.split(' ').last;
  return (last.length > 3 || last == 'ups') && last.endsWith('s') && !last.endsWith('ss')
      ? key.substring(0, key.length - 1)
      : null;
}

/// The library's name for what the user calls it, or null.
String? libraryNameForCommon(String said) => _libraryNameOf[commonNameKey(said)];

/// Words that are in too many names to say what an exercise is.
const _anyGear = {
  'barbell', 'dumbbell', 'cable', 'machine', 'band', 'kettlebell', 'smith', //
  'the', 'on', 'with', 'and', 'of', 'to', 'a', 'single', 'arm', 'leg',
};

Set<String> _wordsOf(String name) => {
      for (final w in commonNameKey(name).split(RegExp('[^a-z0-9]+')))
        if (w.isNotEmpty) w.length > 3 && w.endsWith('s') ? w.substring(0, w.length - 1) : w,
    };

/// Up to three names of [rows] that share a telling word with [said], the best
/// first: for "did you mean", never to pick one.
List<String> closestExerciseNames(String said, Iterable<Map> rows) {
  final typed = _wordsOf(said);
  final telling = typed.difference(_anyGear);
  if (telling.isEmpty) return const [];
  final found = <({String name, int telling, int shared, bool core, int extra})>[];
  for (final row in rows) {
    final name = row['name'];
    if (name is! String || name.trim().isEmpty) continue;
    final words = _wordsOf(name);
    final hits = words.intersection(telling).length;
    if (hits == 0) continue;
    found.add((
      name: name,
      telling: hits,
      shared: words.intersection(typed).length,
      core: row['is_foundational'] == true,
      extra: words.length,
    ));
  }
  found.sort((a, b) {
    for (final d in [
      b.telling - a.telling,
      b.shared - a.shared,
      (b.core ? 1 : 0) - (a.core ? 1 : 0),
      a.extra - b.extra,
    ]) {
      if (d != 0) return d;
    }
    return a.name.compareTo(b.name);
  });
  return {for (final f in found) f.name}.take(3).toList();
}

/// "Did you mean A, B or C?", or null for no names.
String? didYouMean(List<String> names) => switch (names) {
      [] => null,
      [final one] => 'Did you mean $one?',
      [...final rest, final last] => 'Did you mean ${rest.join(', ')} or $last?',
    };
