import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/skill/skill_progress.dart';
import 'package:pahlevani/domain/entities/skill/skill.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/usecases/skill/next_targets.dart';

/// One entry per skill used in the session, in the order they appear.
List<SkillProgress> sessionSkillProgress(int sessionId, DomainSnapshot snap) {
  final ids = {
    for (final item
        in snap.itemsBySessionId[sessionId] ?? const <TrainingItem>[])
      item.skillId
  };
  return [
    for (final id in ids)
      if ((snap.skillsById[id], snap.skillSteps[id])
          case (final skill?, final step?))
        skillProgressOf(skill, step)
  ];
}

SkillProgress skillProgressOf(Skill skill, SkillStep step) {
  final level = skill.levels[step.levelIndex];
  final total = skill.levels.fold<int>(0, (sum, l) => sum + l.standards.length);
  final earlierLevels = skill.levels
      .take(step.levelIndex)
      .fold<int>(0, (sum, l) => sum + l.standards.length);
  final upcoming = totalReps(step.targets);
  final inThisLevel =
      level.standards.where((s) => totalReps(s) < upcoming).length;
  return SkillProgress(
    name: skill.name,
    goal: skill.goal,
    standardsDone: step.goalReached ? total : earlierLevels + inThisLevel,
    standardsTotal: total,
    sessionsToNextStandard: sessionsToNextStandard(level, step.targets),
    towardsNext: step.goalReached ? 0 : _towardsNext(level, step.targets),
    goalReached: step.goalReached,
  );
}

/// Counted in sessions, so the bar moves by the same amount every time.
double _towardsNext(SkillLevel level, List<int> targets) {
  final passed = level.standards
      .where((s) => totalReps(s) < totalReps(targets))
      .lastOrNull;
  final firstAfter = passed == null ? null : harderTargets(level, passed);
  if (firstAfter == null) return 0;
  final all = sessionsToNextStandard(level, firstAfter);
  return ((all - sessionsToNextStandard(level, targets)) / all).clamp(0.0, 1.0);
}
