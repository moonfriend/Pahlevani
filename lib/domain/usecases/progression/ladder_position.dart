import 'package:pahlevani/domain/entities/progression/progression.dart';
import 'package:pahlevani/domain/entities/progression/session_run.dart';
import 'package:pahlevani/domain/usecases/progression/next_targets.dart';

/// Below this share of the total, the first session of a level offers the
/// way back to the previous one.
const previousLevelBelowPercent = 70;

/// The next session on [ladder] (which has at least one level), worked out
/// from the latest counted run. Nothing about the position is stored, so it
/// can't disagree with what was actually done.
LadderStep ladderStep(Progression ladder, Iterable<SessionRun> runs) {
  final start =
      LadderStep(levelIndex: 0, targets: ladder.levels.first.standards.first);
  final run = _latestCountedRun(ladder.id, runs);
  if (run == null) return start;
  final at = run.ladder(ladder.id)!;
  final levelIndex = ladder.levels.indexWhere((l) => l.id == at.levelId);
  final targets = [for (final s in run.setsOf(ladder.id)) s.targetReps];
  if (levelIndex < 0 || totalReps(targets) == 0) return start;

  final level = ladder.levels[levelIndex];
  final actual = [for (final s in run.setsOf(ladder.id)) s.actualReps];
  final same = LadderStep(levelIndex: levelIndex, targets: targets);

  switch (_outcome(level, targets, actual)) {
    case _Outcome.repeat:
      return same;
    case _Outcome.up:
      final harder = harderTargets(level, targets);
      if (harder != null) {
        return LadderStep(levelIndex: levelIndex, targets: harder);
      }
      if (levelIndex + 1 < ladder.levels.length) {
        return LadderStep(
            levelIndex: levelIndex + 1,
            targets: ladder.levels[levelIndex + 1].standards.first);
      }
      return LadderStep(
          levelIndex: levelIndex, targets: targets, goalReached: true);
    case _Outcome.down:
      if (levelIndex > 0 && _isLevelStart(level, targets)) {
        return at.wentBackALevel
            ? LadderStep(
                levelIndex: levelIndex - 1,
                targets: ladder.levels[levelIndex - 1].standards.last)
            : same;
      }
      return LadderStep(
          levelIndex: levelIndex, targets: easierTargets(level, targets));
  }
}

/// Whether to ask the person if they want to return to the previous level:
/// only after a big failure in a level's first session.
bool offersPreviousLevel(
    Progression ladder, int levelIndex, List<int> targets, List<int> actual) {
  if (levelIndex <= 0) return false;
  return _isLevelStart(ladder.levels[levelIndex], targets) &&
      totalReps(actual) * 100 < totalReps(targets) * previousLevelBelowPercent;
}

/// Whether a run finished at [when] would be the day's first on this ladder
/// — only that one moves the ladder.
bool isFirstRunOfDay(
        int progressionId, Iterable<SessionRun> runs, DateTime when) =>
    !runs.any((r) =>
        r.ladder(progressionId) != null &&
        _day(r.completedAt) == _day(when) &&
        r.completedAt.isBefore(when));

enum _Outcome { up, repeat, down }

_Outcome _outcome(ProgressionLevel level, List<int> targets, List<int> actual) {
  var allFull = true;
  var aSetFailed = false;
  for (final (i, target) in targets.indexed) {
    if (actual[i] < target) allFull = false;
    if (actual[i] * 100 < target * level.regressBelowSetPercent) {
      aSetFailed = true;
    }
  }
  if (allFull) return _Outcome.up;
  final totalFailed =
      totalReps(actual) * 100 < totalReps(targets) * level.regressBelowPercent;
  return totalFailed || aSetFailed ? _Outcome.down : _Outcome.repeat;
}

bool _isLevelStart(ProgressionLevel level, List<int> targets) =>
    totalReps(targets) <= totalReps(level.standards.first);

SessionRun? _latestCountedRun(int progressionId, Iterable<SessionRun> runs) {
  final own = runs.where((r) => r.ladder(progressionId) != null).toList()
    ..sort((a, b) => a.completedAt.compareTo(b.completedAt));
  if (own.isEmpty) return null;
  final lastDay = _day(own.last.completedAt);
  return own.firstWhere((r) => _day(r.completedAt) == lastDay);
}

/// The person's own calendar day, not UTC's.
(int, int, int) _day(DateTime time) {
  final local = time.toLocal();
  return (local.year, local.month, local.day);
}
