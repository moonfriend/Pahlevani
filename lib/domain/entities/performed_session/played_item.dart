import 'package:equatable/equatable.dart';

/// An item as the player played it, before anything is saved.
class PlayedItem extends Equatable {
  const PlayedItem({
    required this.index,
    required this.movementId,
    required this.movementName,
    required this.asked,
    required this.done,
    this.skillLevelId,
    this.needsConfirming = false,
  });

  /// The item's index in the played session.
  final int index;
  final int movementId;
  final String movementName;
  final int? skillLevelId;
  final int asked;

  /// How far the player got; 0 for an item that wasn't reached.
  final int done;

  /// A counted move: the person confirms or corrects [done] at the end.
  final bool needsConfirming;

  PlayedItem withDone(int done) => PlayedItem(
        index: index,
        movementId: movementId,
        movementName: movementName,
        asked: asked,
        done: done,
        skillLevelId: skillLevelId,
        needsConfirming: needsConfirming,
      );

  @override
  List<Object?> get props => [
        index,
        movementId,
        movementName,
        skillLevelId,
        asked,
        done,
        needsConfirming,
      ];
}
