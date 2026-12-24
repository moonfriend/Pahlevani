import 'package:pahlevani/domain/entities/performed_session/performed_session.dart';
import 'package:pahlevani/domain/entities/skill/skill.dart';
import 'package:pahlevani/domain/usecases/skill/next_targets.dart';

/// The next session on [skill] (which has at least one level), worked out
/// from what was done. Nothing about the position is stored, so it can't
/// disagree with that.
///
/// The latest completed session decides. One exception: a skill whose last
/// standard was done in full once is finished, stays finished, and keeps
/// asking for that standard.
SkillStep skillStep(Skill skill, Iterable<PerformedSession> sessions) {
  final levelIds = {for (final level in skill.levels) level.id};
  final results = [
    for (final session in sessions)
      if (session.isCompleted)
        if (_SkillResult.of(session, levelIds) case final result?) result
  ]..sort((a, b) => a.startedAt.compareTo(b.startedAt));

  final last = skill.levels.last;
  if (results.any((r) =>
      r.levelId == last.id &&
      r.isFull &&
      harderTargets(last, r.targets) == null)) {
    return SkillStep(
        levelIndex: skill.levels.length - 1,
        targets: last.standards.last,
        goalReached: true);
  }

  if (results.isEmpty) return _startOf(skill, 0);
  final latest = results.last;
  final levelIndex = skill.levels.indexWhere((l) => l.id == latest.levelId);
  final level = skill.levels[levelIndex];
  if (latest.isFull) {
    final harder = harderTargets(level, latest.targets);
    return harder == null
        ? _startOf(skill, levelIndex + 1)
        : SkillStep(levelIndex: levelIndex, targets: harder);
  }
  // A later level's first session is never made easier: it comes again.
  final isLevelStart = levelIndex > 0 &&
      totalReps(latest.targets) <= totalReps(level.standards.first);
  return SkillStep(
      levelIndex: levelIndex,
      targets: latest.isFailed(level) && !isLevelStart
          ? easierTargets(level, latest.targets)
          : latest.targets);
}

SkillStep _startOf(Skill skill, int levelIndex) => SkillStep(
    levelIndex: levelIndex, targets: skill.levels[levelIndex].standards.first);

/// One session's sets of one skill.
class _SkillResult {
  const _SkillResult(this.startedAt, this.levelId, this.targets, this.actual);

  /// Null when [session] had no sets of the skill with these [levelIds].
  static _SkillResult? of(PerformedSession session, Set<int> levelIds) {
    final sets = [
      for (final item in session.items)
        if (levelIds.contains(item.skillLevelId)) item
    ];
    final targets = [for (final s in sets) s.asked];
    if (totalReps(targets) == 0) return null;
    return _SkillResult(session.startedAt, sets.first.skillLevelId!, targets,
        [for (final s in sets) s.done]);
  }

  final DateTime startedAt;
  final int levelId;
  final List<int> targets;
  final List<int> actual;

  bool get isFull => targets.indexed.every((t) => actual[t.$1] >= t.$2);

  bool isFailed(SkillLevel level) =>
      totalReps(actual) * 100 <
          totalReps(targets) * level.regressBelowPercent ||
      targets.indexed
          .any((t) => actual[t.$1] * 100 < t.$2 * level.regressBelowSetPercent);
}
