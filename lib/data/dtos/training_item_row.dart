import 'package:pahlevani/data/mappers/movement_id.dart';

class TrainingItemRow {
  final int? id; // null on a database without migration 0057
  final int trainingSessionId; // FK → training_session.id
  final int movementId; // FK → movement.id
  final int position; // order within session
  final int repsToDo; // integer NOT NULL DEFAULT 1
  final bool isTracked; // boolean NOT NULL DEFAULT false, see migration 0017

  final String? kind; // 'exercise' | 'learn', see migration 0055
  final int? progressionId; // FK → progression.id, see migration 0055

  TrainingItemRow({
    this.id,
    required this.trainingSessionId,
    required this.movementId,
    required this.position,
    required this.repsToDo,
    this.isTracked = false,
    this.kind,
    this.progressionId,
  });

  factory TrainingItemRow.fromJson(Map<String, dynamic> json) =>
      TrainingItemRow(
        trainingSessionId: (json['training_session_id'] as num).toInt(),
        id: (json['id'] as num?)?.toInt(),
        movementId: movementIdOf(json),
        position: (json['position'] as num).toInt(),
        repsToDo: (json['reps_to_do'] as num?)?.toInt() ?? 1,
        isTracked: json['is_tracked'] as bool? ?? false,
        kind: json['kind'] as String?,
        progressionId: (json['progression_id'] as num?)?.toInt(),
      );
}
