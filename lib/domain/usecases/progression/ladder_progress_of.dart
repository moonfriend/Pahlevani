import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/progression/ladder_progress.dart';
import 'package:pahlevani/domain/entities/progression/progression.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/usecases/progression/next_targets.dart';

/// One entry per ladder used in the session, in the order they appear.
List<LadderProgress> sessionLadderProgress(int sessionId, DomainSnapshot snap) {
  final ids = {
    for (final item
        in snap.itemsBySessionId[sessionId] ?? const <TrainingItem>[])
      item.progressionId
  };
  return [
    for (final id in ids)
      if ((snap.laddersById[id], snap.ladderSteps[id])
          case (final ladder?, final step?))
        ladderProgressOf(ladder, step)
  ];
}

LadderProgress ladderProgressOf(Progression ladder, LadderStep step) {
  final level = ladder.levels[step.levelIndex];
  final total =
      ladder.levels.fold<int>(0, (sum, l) => sum + l.standards.length);
  final earlierLevels = ladder.levels
      .take(step.levelIndex)
      .fold<int>(0, (sum, l) => sum + l.standards.length);
  final upcoming = totalReps(step.targets);
  final inThisLevel =
      level.standards.where((s) => totalReps(s) < upcoming).length;
  return LadderProgress(
    goal: ladder.goal,
    standardsDone: step.goalReached ? total : earlierLevels + inThisLevel,
    standardsTotal: total,
    sessionsToNextStandard: sessionsToNextStandard(level, step.targets),
    goalReached: step.goalReached,
  );
}
