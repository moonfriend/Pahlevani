import 'package:pahlevani/data/mappers/movement_id.dart';
import 'package:pahlevani/domain/entities/skill/skill.dart';
import 'package:pahlevani/domain/entities/performed_session/performed_session.dart';

/// JSON ↔ skills and performed sessions. The device keeps the server's own row shapes, so
/// one mapping serves both.

Skill skillFromRow(Map<String, dynamic> row) {
  final levels = [
    for (final l in row['skill_level'] as List? ?? const [])
      l as Map<String, dynamic>
  ]..sort((a, b) => (a['position'] as num).compareTo(b['position'] as num));
  return Skill(
    id: (row['id'] as num).toInt(),
    name: row['name'] as String,
    goal: row['goal'] as String,
    levels: [
      for (final l in levels)
        SkillLevel(
          id: (l['id'] as num).toInt(),
          movementId: movementIdOf(l),
          standards: [
            for (final standard in l['standards'] as List)
              [for (final reps in standard as List) (reps as num).toInt()]
          ],
          growthPercent: (l['growth_percent'] as num).toInt(),
          regressBelowPercent: (l['regress_below_percent'] as num).toInt(),
          regressBelowSetPercent:
              (l['regress_below_set_percent'] as num).toInt(),
        ),
    ],
  );
}

/// The argument of `save_performed_session`, also how a session is kept on
/// the device.
Map<String, dynamic> performedSessionToJson(PerformedSession session) => {
      'training_session_id': session.sessionId,
      'path_node_id': session.pathNodeId,
      'started_at': session.startedAt.toUtc().toIso8601String(),
      'completed_at': session.completedAt?.toUtc().toIso8601String(),
      'items': [
        for (final i in session.items)
          {
            'position': i.position,
            'movement_id': i.movementId,
            'skill_level_id': i.skillLevelId,
            'asked': i.asked,
            'done': i.done,
          }
      ],
    };

PerformedSession performedSessionFromJson(Map<String, dynamic> json) =>
    _performedSession(json, json['items'] as List);

/// A `performed_session` row with its items embedded.
PerformedSession performedSessionFromRow(Map<String, dynamic> row) =>
    _performedSession(row, row['performed_session_item'] as List);

PerformedSession _performedSession(
    Map<String, dynamic> session, List<dynamic> items) {
  final completedAt = session['completed_at'] as String?;
  return PerformedSession(
    sessionId: (session['training_session_id'] as num?)?.toInt(),
    pathNodeId: (session['path_node_id'] as num?)?.toInt(),
    startedAt: DateTime.parse(session['started_at'] as String).toUtc(),
    completedAt:
        completedAt == null ? null : DateTime.parse(completedAt).toUtc(),
    items: [
      for (final i in items.cast<Map<String, dynamic>>())
        PerformedItem(
          position: (i['position'] as num).toInt(),
          movementId: movementIdOf(i),
          skillLevelId: (i['skill_level_id'] as num?)?.toInt(),
          asked: (i['asked'] as num).toInt(),
          done: (i['done'] as num).toInt(),
        )
    ]..sort((a, b) => a.position.compareTo(b.position)),
  );
}
