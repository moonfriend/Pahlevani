import 'package:pahlevani/core/release_features.dart';
import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/training_session/session_assignment.dart';
import 'package:pahlevani/domain/entities/training_session/session_details.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/domain/repositories/learnt_movements_repository.dart';
import 'package:pahlevani/domain/repositories/skill_repository.dart';
import 'package:pahlevani/domain/repositories/performed_session_repository.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/domain/usecases/skill/skill_position.dart';
import 'package:pahlevani/domain/usecases/skill/resolve_session_items.dart';

/// Hands out sessions as this person does them today: the stored sessions
/// with their skills worked out (see [resolveSessionItems]).
///
/// A decorator, so the list, preview, downloads and player all read the same
/// result without knowing that skills exist. With [enabled] off, sessions
/// that need the feature are hidden — their fallback reps would never adapt.
class DynamicSessionRepository implements TrainingSessionRepository {
  DynamicSessionRepository({
    required TrainingSessionRepository stored,
    required SkillRepository skills,
    required PerformedSessionRepository performed,
    required LearntMovementsRepository learnt,
    this.enabled = ReleaseFeatures.skill,
  })  : _stored = stored,
        _skills = skills,
        _performed = performed,
        _learnt = learnt;

  final TrainingSessionRepository _stored;
  final SkillRepository _skills;
  final PerformedSessionRepository _performed;
  final LearntMovementsRepository _learnt;
  final bool enabled;

  @override
  Future<DomainSnapshot> getTrainingSessions({bool refresh = false}) async {
    if (refresh) return syncFromRemote();
    return _resolve(await _stored.getTrainingSessions());
  }

  @override
  Future<DomainSnapshot> syncFromRemote() async {
    final (stored, _, _) = await (
      _stored.syncFromRemote(),
      enabled ? _skills.sync() : Future<void>.value(),
      enabled ? _performed.sync() : Future<void>.value(),
    ).wait;
    return _resolve(stored);
  }

  Future<DomainSnapshot> _resolve(DomainSnapshot stored) async {
    if (!enabled) return _withoutDynamicSessions(stored);
    final skills = await _skills.getSkills();
    final performed = await _performed.getSessions();
    final learnt = await _learnt.getLearntMovementIds();
    // A level whose exercise isn't here can't be played; its fallback can.
    final playable = {
      for (final skill in skills.values)
        if (skill.levels.isNotEmpty &&
            skill.levels
                .every((l) => stored.movementsById.containsKey(l.movementId)))
          skill.id: skill,
    };
    final steps = {
      for (final skill in playable.values)
        skill.id: skillStep(skill, performed),
    };
    return DomainSnapshot(
      sessionsById: {...stored.sessionsById},
      itemsBySessionId: {
        for (final MapEntry(key: id, value: items)
            in stored.itemsBySessionId.entries)
          id: resolveSessionItems(
              items: items,
              skills: playable,
              steps: steps,
              learntMovementIds: learnt),
      },
      movementsById: stored.movementsById,
      skillsById: playable,
      skillSteps: steps,
    );
  }

  static DomainSnapshot _withoutDynamicSessions(DomainSnapshot stored) {
    bool needsFeature(List<TrainingItem> items) =>
        items.any((i) => i.isLearn || i.isSkillSet);
    final hidden = {
      for (final MapEntry(key: id, value: items)
          in stored.itemsBySessionId.entries)
        if (needsFeature(items)) id,
    };
    if (hidden.isEmpty) return stored;
    return DomainSnapshot(
      sessionsById: {...stored.sessionsById}
        ..removeWhere((id, _) => hidden.contains(id)),
      itemsBySessionId: {...stored.itemsBySessionId}
        ..removeWhere((id, _) => hidden.contains(id)),
      movementsById: stored.movementsById,
    );
  }

  @override
  Future<TrainingSession> saveTrainingSession(TrainingSession session,
          {List<ItemDetail>? items}) =>
      _stored.saveTrainingSession(session, items: items);

  @override
  Future<void> updateTrainingSession(TrainingSession session,
          {List<ItemDetail>? items}) =>
      _stored.updateTrainingSession(session, items: items);

  @override
  Future<void> deleteTrainingSession(int sessionId) =>
      _stored.deleteTrainingSession(sessionId);

  @override
  Future<TrainingSession> saveOwnedSession({
    required TrainingSession session,
    required List<ItemDetail> items,
  }) =>
      _stored.saveOwnedSession(session: session, items: items);

  @override
  Future<void> assignSessionToTrainee({
    required int sessionId,
    required String traineeUserId,
  }) =>
      _stored.assignSessionToTrainee(
          sessionId: sessionId, traineeUserId: traineeUserId);

  @override
  Future<List<SessionAssignment>> listAssignments(int sessionId) =>
      _stored.listAssignments(sessionId);
}
