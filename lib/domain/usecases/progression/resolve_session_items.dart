import 'package:pahlevani/domain/entities/progression/progression.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';

/// Turns a session as the trainer wrote it into what this person does today.
/// Everything after this — preview, downloads, player — only sees the result,
/// so another source of items (generated sessions) can take its place.
///
/// - The ladder's first item is its set 1, the second its set 2, and so on;
///   each takes exercise and reps from the ladder's step.
/// - A set the step doesn't have (0 reps) is left out.
/// - A Learn item is left out once its exercise is learnt.
/// - A ladder this device doesn't know plays the item's own fallback.
List<TrainingItem> resolveSessionItems({
  required List<TrainingItem> items,
  required Map<int, Progression> ladders,
  required Map<int, LadderStep> steps,
  required Set<int> learntExerciseIds,
}) {
  final setsSeen = <int, int>{};
  final resolved = <TrainingItem>[];
  for (final item in items) {
    if (item.isLearn) {
      if (!learntExerciseIds.contains(item.exerciseId)) resolved.add(item);
      continue;
    }
    final ladder = ladders[item.progressionId];
    final step = steps[item.progressionId];
    if (ladder == null || step == null) {
      resolved.add(item);
      continue;
    }
    final set = setsSeen.update(ladder.id, (n) => n + 1, ifAbsent: () => 0);
    final reps = set < step.targets.length ? step.targets[set] : 0;
    if (reps == 0) continue;
    resolved.add(TrainingItem(
      id: item.id,
      sessionId: item.sessionId,
      exerciseId: ladder.levels[step.levelIndex].exerciseId,
      position: item.position,
      prescription: RepsPresc(reps),
      // The player counts a ladder's reps instead of showing the time.
      isTracked: true,
      progressionId: item.progressionId,
    ));
  }
  return resolved;
}
