import 'package:pahlevani/core/release_features.dart';
import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/training_session/session_assignment.dart';
import 'package:pahlevani/domain/entities/training_session/session_details.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/domain/repositories/learnt_exercises_repository.dart';
import 'package:pahlevani/domain/repositories/progression_repository.dart';
import 'package:pahlevani/domain/repositories/session_run_repository.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/domain/usecases/progression/ladder_position.dart';
import 'package:pahlevani/domain/usecases/progression/resolve_session_items.dart';

/// Hands out sessions as this person does them today: the stored sessions
/// with their ladders worked out (see [resolveSessionItems]).
///
/// A decorator, so the list, preview, downloads and player all read the same
/// result without knowing that ladders exist. With [enabled] off, sessions
/// that need the feature are hidden — their fallback reps would never adapt.
class DynamicSessionRepository implements TrainingSessionRepository {
  DynamicSessionRepository({
    required TrainingSessionRepository stored,
    required ProgressionRepository ladders,
    required SessionRunRepository runs,
    required LearntExercisesRepository learnt,
    this.enabled = ReleaseFeatures.progression,
  })  : _stored = stored,
        _ladders = ladders,
        _runs = runs,
        _learnt = learnt;

  final TrainingSessionRepository _stored;
  final ProgressionRepository _ladders;
  final SessionRunRepository _runs;
  final LearntExercisesRepository _learnt;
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
      enabled ? _ladders.sync() : Future<void>.value(),
      enabled ? _runs.sync() : Future<void>.value(),
    ).wait;
    return _resolve(stored);
  }

  Future<DomainSnapshot> _resolve(DomainSnapshot stored) async {
    if (!enabled) return _withoutDynamicSessions(stored);
    final ladders = await _ladders.getLadders();
    final runs = await _runs.getRuns();
    final learnt = await _learnt.getLearntExerciseIds();
    // A level whose exercise isn't here can't be played; its fallback can.
    final playable = {
      for (final ladder in ladders.values)
        if (ladder.levels.isNotEmpty &&
            ladder.levels
                .every((l) => stored.exercisesById.containsKey(l.exerciseId)))
          ladder.id: ladder,
    };
    final steps = {
      for (final ladder in playable.values) ladder.id: ladderStep(ladder, runs),
    };
    return DomainSnapshot(
      sessionsById: {...stored.sessionsById},
      itemsBySessionId: {
        for (final MapEntry(key: id, value: items)
            in stored.itemsBySessionId.entries)
          id: resolveSessionItems(
              items: items,
              ladders: playable,
              steps: steps,
              learntExerciseIds: learnt),
      },
      exercisesById: stored.exercisesById,
      laddersById: playable,
      ladderSteps: steps,
    );
  }

  static DomainSnapshot _withoutDynamicSessions(DomainSnapshot stored) {
    bool needsFeature(List<TrainingItem> items) =>
        items.any((i) => i.isLearn || i.isLadderSet);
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
      exercisesById: stored.exercisesById,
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
