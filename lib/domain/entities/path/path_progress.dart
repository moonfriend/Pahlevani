import 'package:equatable/equatable.dart';
import 'package:pahlevani/domain/entities/path/path_item.dart';

/// How often the user has done each path item, by `path_node_item.id`.
///
/// Counts rather than done/not-done flags, because a session item asks for
/// a session N times. An item missing from the map has a count of 0.
class PathProgress extends Equatable {
  /// Copied into an unmodifiable map, so a caller's map can't change it.
  PathProgress(Map<int, int> doneCounts)
      : doneCounts = Map.unmodifiable(doneCounts);

  const PathProgress._empty() : doneCounts = const {};

  static const PathProgress empty = PathProgress._empty();

  final Map<int, int> doneCounts;

  int doneCount(int itemId) => doneCounts[itemId] ?? 0;

  bool isItemDone(PathItem item) => doneCount(item.id) >= item.requiredCount;

  /// A copy with [itemId]'s count set to [count].
  PathProgress withCount(int itemId, int count) =>
      PathProgress({...doneCounts, itemId: count});

  @override
  List<Object?> get props => [doneCounts];
}
