import 'package:pahlevani/domain/entities/training_session/prescription.dart';

/// What a session item is.
enum TrainingItemKind {
  /// A move with reps.
  exercise,

  /// The exercise's learning video, played inside the player until learnt.
  learn;

  static TrainingItemKind parse(String? name) =>
      values.asNameMap()[name] ?? exercise;
}

/// Stands in for the id of an item that only exists on this phone. Unique
/// within its session, and negative so it can't pass for a database id.
int unsavedItemId(int position) => -1 - position;

class TrainingItem {
  /// The database's id, or [unsavedItemId] for an item it doesn't hold.
  final int id;
  final int sessionId;
  final int movementId;
  final int position;
  final Prescription prescription;

  /// Set by the trainer when designing the session (admin.py's Session
  /// Builder) — a plain "count this item's reps toward movement history"
  /// toggle. Never authored inside the Flutter app.
  final bool isTracked;

  final TrainingItemKind kind;

  /// The ladder this item is a set of; null for fixed reps. Its exercise and
  /// reps then come from the ladder (see resolveSessionItems) and the ones
  /// stored here are only a fallback.
  final int? progressionId;

  const TrainingItem({
    required this.id,
    required this.sessionId,
    required this.movementId,
    required this.position,
    required this.prescription,
    this.isTracked = false,
    this.kind = TrainingItemKind.exercise,
    this.progressionId,
  });

  bool get isLearn => kind == TrainingItemKind.learn;
  bool get isLadderSet => progressionId != null;
}
