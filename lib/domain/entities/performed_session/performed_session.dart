import 'package:equatable/equatable.dart';

/// What one person did in a session: complete by itself, without looking
/// back at the class (`TrainingSession`) it came from, which may have changed.
///
/// It has no id of its own: a person can't start two sessions at the same
/// moment, so [startedAt] identifies it and the database hands out the id.
class PerformedSession extends Equatable {
  const PerformedSession({
    required this.sessionId,
    required this.startedAt,
    required this.items,
    this.pathNodeId,
    this.completedAt,
  });

  /// The class it was; null for one the server doesn't know.
  final int? sessionId;

  /// The stop on the Path it was started from; null from Home or the Library.
  final int? pathNodeId;
  final DateTime startedAt;

  /// Null when left in the middle. Such a session is kept because the person
  /// wanted to, but counts for nothing.
  final DateTime? completedAt;

  /// In playing order.
  final List<PerformedItem> items;

  bool get isCompleted => completedAt != null;

  @override
  List<Object?> get props =>
      [sessionId, pathNodeId, startedAt, completedAt, items];
}

/// One item of a session: what was asked and what was done, in the class
/// item's own unit — reps where it is counted, else repeats of the recording.
/// A learning video is 1.
class PerformedItem extends Equatable {
  const PerformedItem({
    required this.position,
    required this.movementId,
    required this.asked,
    required this.done,
    this.skillLevelId,
  });

  final int position;
  final int movementId;

  /// The skill level it was a set of; the level tells the skill.
  final int? skillLevelId;
  final int asked;
  final int done;

  @override
  List<Object?> get props => [position, movementId, skillLevelId, asked, done];
}
