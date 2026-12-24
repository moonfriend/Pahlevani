import 'package:pahlevani/data/mappers/movement_id.dart';
import 'package:pahlevani/domain/entities/skill/skill.dart';
import 'package:pahlevani/domain/entities/skill/session_run.dart';

/// JSON ↔ skills and runs. The device keeps the server's own row shapes, so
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

/// The argument of `save_session_run`, also how a run is kept on the device.
Map<String, dynamic> runToJson(SessionRun run) => {
      'session_id': run.sessionId,
      'session_title': run.sessionTitle,
      'completed_at': run.completedAt.toUtc().toIso8601String(),
      'skills': [
        for (final l in run.skills)
          {
            'skill_id': l.skillId,
            'level_id': l.levelId,
            'went_back_a_level': l.wentBackALevel,
          }
      ],
      'sets': [
        for (final s in run.sets)
          {
            'position': s.position,
            'movement_id': s.movementId,
            'skill_id': s.skillId,
            'target_reps': s.targetReps,
            'actual_reps': s.actualReps,
          }
      ],
    };

SessionRun runFromJson(Map<String, dynamic> json) =>
    _run(json, json['skills'] as List? ?? const [], json['sets'] as List);

/// A `session_run` row with its two child tables embedded.
SessionRun runFromRow(Map<String, dynamic> row) => _run(
    row,
    row['session_run_progression'] as List? ?? const [],
    row['session_run_set'] as List? ?? const []);

SessionRun _run(
        Map<String, dynamic> run, List<dynamic> skills, List<dynamic> sets) =>
    SessionRun(
      sessionId: (run['session_id'] as num?)?.toInt(),
      sessionTitle: run['session_title'] as String,
      completedAt: DateTime.parse(run['completed_at'] as String).toUtc(),
      skills: [
        for (final l in skills.cast<Map<String, dynamic>>())
          RunSkill(
            skillId: (l['skill_id'] as num).toInt(),
            levelId: (l['level_id'] as num).toInt(),
            wentBackALevel: l['went_back_a_level'] as bool? ?? false,
          )
      ],
      sets: [
        for (final s in sets.cast<Map<String, dynamic>>())
          RunSet(
            position: (s['position'] as num).toInt(),
            movementId: movementIdOf(s),
            skillId: (s['skill_id'] as num?)?.toInt(),
            targetReps: (s['target_reps'] as num).toInt(),
            actualReps: (s['actual_reps'] as num).toInt(),
          )
      ]..sort((a, b) => a.position.compareTo(b.position)),
    );
