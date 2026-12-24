import 'package:equatable/equatable.dart';

/// A skill's set as it was played, waiting for its reps to be confirmed.
class SkillSet extends Equatable {
  const SkillSet({
    required this.index,
    required this.movementId,
    required this.movementName,
    required this.skillId,
    required this.levelId,
    required this.target,
    required this.reached,
  });

  /// The move's index in the played session.
  final int index;
  final int movementId;
  final String movementName;
  final int skillId;
  final int levelId;
  final int target;

  /// Reps the audio got to: the suggestion the person confirms or corrects.
  final int reached;

  @override
  List<Object?> get props =>
      [index, movementId, movementName, skillId, levelId, target, reached];
}
