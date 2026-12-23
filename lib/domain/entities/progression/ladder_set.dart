import 'package:equatable/equatable.dart';

/// A ladder's set as it was played, waiting for its reps to be confirmed.
class LadderSet extends Equatable {
  const LadderSet({
    required this.index,
    required this.movementId,
    required this.movementName,
    required this.progressionId,
    required this.levelId,
    required this.target,
    required this.reached,
  });

  /// The move's index in the played session.
  final int index;
  final int movementId;
  final String movementName;
  final int progressionId;
  final int levelId;
  final int target;

  /// Reps the audio got to: the suggestion the person confirms or corrects.
  final int reached;

  @override
  List<Object?> get props => [
        index,
        movementId,
        movementName,
        progressionId,
        levelId,
        target,
        reached
      ];
}
