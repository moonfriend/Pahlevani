import 'package:pahlevani/domain/entities/skill/skill.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';

/// Turns a session as the trainer wrote it into what this person does today.
/// Everything after this — preview, downloads, player — only sees the result,
/// so another source of items (generated sessions) can take its place.
///
/// - The skill's first item is its set 1, the second its set 2, and so on;
///   each takes exercise and reps from the skill's step.
/// - A set the step doesn't have (0 reps) is left out.
/// - A Learn item is left out once its exercise is learnt.
/// - A skill this device doesn't know plays the item's own fallback.
List<TrainingItem> resolveSessionItems({
  required List<TrainingItem> items,
  required Map<int, Skill> skills,
  required Map<int, SkillStep> steps,
  required Set<int> learntMovementIds,
}) {
  final setsSeen = <int, int>{};
  final resolved = <TrainingItem>[];
  for (final item in items) {
    if (item.isLearn) {
      if (!learntMovementIds.contains(item.movementId)) resolved.add(item);
      continue;
    }
    final skill = skills[item.skillId];
    final step = steps[item.skillId];
    if (skill == null || step == null) {
      resolved.add(item);
      continue;
    }
    final set = setsSeen.update(skill.id, (n) => n + 1, ifAbsent: () => 0);
    final reps = set < step.targets.length ? step.targets[set] : 0;
    if (reps == 0) continue;
    resolved.add(TrainingItem(
      id: item.id,
      sessionId: item.sessionId,
      movementId: skill.levels[step.levelIndex].movementId,
      position: item.position,
      prescription: RepsPresc(reps),
      // The player counts a skill's reps instead of showing the time.
      isTracked: true,
      skillId: item.skillId,
    ));
  }
  return resolved;
}
