import 'dart:math';

import 'package:pahlevani/domain/entities/progression/progression.dart';

/// The reps of a ladder's sessions, worked out instead of stored.
///
/// The total grows by the level's percentage up to the next standard, and is
/// spread over the sets in that standard's shape: after 50·50, on the way to
/// 50·50·50, comes 38·37·37.
///
/// `scripts/progression_admin.py` has the same rules for its preview; both
/// are tested with test/fixtures/ladder_cases.json.

int totalReps(List<int> sets) => sets.fold(0, (sum, reps) => sum + reps);

/// The session after [targets], or null when the last standard is done.
List<int>? harderTargets(ProgressionLevel level, List<int> targets) {
  final total = totalReps(targets);
  for (final standard in level.standards) {
    final standardTotal = totalReps(standard);
    if (standardTotal <= total) continue;
    // Whole numbers only, so Dart and Python can't round differently.
    final grown = (total * (100 + level.growthPercent) * 2 + 100) ~/ 200;
    return _spread(min(max(grown, total + 1), standardTotal), standard);
  }
  return null;
}

/// The session before [targets]. Below the first standard it keeps shrinking
/// by the same percentage, down to a single rep.
List<int> easierTargets(ProgressionLevel level, List<int> targets) {
  final total = totalReps(targets);
  final easier =
      levelSessions(level).where((s) => totalReps(s) < total).lastOrNull;
  if (easier != null) return easier;
  final divisor = 100 + level.growthPercent;
  final shrunk = (total * 200 + divisor) ~/ (divisor * 2);
  return _spread(max(1, min(shrunk, total - 1)), level.standards.first);
}

/// Every session of a level when each one is done in full.
List<List<int>> levelSessions(ProgressionLevel level) {
  final sessions = <List<int>>[];
  for (List<int>? next = level.standards.first;
      next != null;
      next = harderTargets(level, next)) {
    sessions.add(next);
  }
  return sessions;
}

/// How many sessions, [targets] included, until the next standard is done.
int sessionsToNextStandard(ProgressionLevel level, List<int> targets) {
  final totals = level.standards.map(totalReps).toSet();
  var count = 1;
  List<int>? next = targets;
  while (next != null && !totals.contains(totalReps(next))) {
    next = harderTargets(level, next);
    if (next != null) count++;
  }
  return count;
}

/// Splits [total] in the proportions of [shape]; left-over reps go to the
/// sets that lost most to rounding, earlier sets first.
List<int> _spread(int total, List<int> shape) {
  final shapeTotal = totalReps(shape);
  final sets = [for (final reps in shape) total * reps ~/ shapeTotal];
  final byRemainder = [for (var i = 0; i < shape.length; i++) i]..sort((a, b) {
      final difference =
          (total * shape[b]) % shapeTotal - (total * shape[a]) % shapeTotal;
      return difference != 0 ? difference : a - b;
    });
  for (final i in byRemainder.take(total - totalReps(sets))) {
    sets[i]++;
  }
  return sets;
}
