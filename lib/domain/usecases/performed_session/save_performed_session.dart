import 'package:pahlevani/domain/entities/performed_session/performed_session.dart';
import 'package:pahlevani/domain/entities/performed_session/played_item.dart';
import 'package:pahlevani/domain/entities/skill/skill_progress.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/domain/repositories/performed_session_repository.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/domain/usecases/skill/skill_progress_of.dart';

/// Keeps what was done and tells where that leaves the person's skills.
class SavePerformedSession {
  const SavePerformedSession({
    required TrainingSessionRepository sessions,
    required PerformedSessionRepository performed,
  })  : _sessions = sessions,
        _performed = performed;

  final TrainingSessionRepository _sessions;
  final PerformedSessionRepository _performed;

  static PerformedSession sessionOf({
    required TrainingSession session,
    required List<PlayedItem> items,
    required DateTime startedAt,
    DateTime? completedAt,
    int? pathNodeId,
  }) =>
      PerformedSession(
        // The server doesn't know sessions made on this phone.
        sessionId: session.isUserCreated ? null : session.id,
        pathNodeId: pathNodeId,
        startedAt: startedAt,
        completedAt: completedAt,
        items: [
          for (final item in items)
            PerformedItem(
              position: item.index + 1,
              movementId: item.movementId,
              skillLevelId: item.skillLevelId,
              asked: item.asked,
              done: item.done,
            ),
        ],
      );

  Future<List<SkillProgress>> call(PerformedSession session) async {
    await _performed.save(session);
    final levelIds = {for (final i in session.items) i.skillLevelId};
    final snapshot = await _sessions.getTrainingSessions();
    return [
      for (final skill in snapshot.skillsById.values)
        if (skill.levels.any((l) => levelIds.contains(l.id)))
          if (snapshot.skillSteps[skill.id] case final step?)
            skillProgressOf(skill, step),
    ];
  }
}
