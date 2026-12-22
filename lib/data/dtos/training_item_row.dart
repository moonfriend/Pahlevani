class TrainingItemRow {
  final int trainingSessionId; // FK → training_session.id
  final int exerciseId; // FK → exercise.id
  final int position; // order within session
  final int repsToDo; // integer NOT NULL DEFAULT 1
  final bool isTracked; // boolean NOT NULL DEFAULT false, see migration 0017

  final String? kind; // 'exercise' | 'learn', see migration 0055
  final int? progressionId; // FK → progression.id, see migration 0055

  TrainingItemRow({
    required this.trainingSessionId,
    required this.exerciseId,
    required this.position,
    required this.repsToDo,
    this.isTracked = false,
    this.kind,
    this.progressionId,
  });

  factory TrainingItemRow.fromJson(Map<String, dynamic> json) =>
      TrainingItemRow(
        trainingSessionId: (json['training_session_id'] as num).toInt(),
        exerciseId: (json['exercise_id'] as num).toInt(),
        position: (json['position'] as num).toInt(),
        repsToDo: (json['reps_to_do'] as num?)?.toInt() ?? 1,
        isTracked: json['is_tracked'] as bool? ?? false,
        kind: json['kind'] as String?,
        progressionId: (json['progression_id'] as num?)?.toInt(),
      );
}
