import 'package:equatable/equatable.dart';
import 'package:pahlevani/domain/entities/path/class_progress.dart';
import 'package:pahlevani/domain/entities/path/path_item.dart';

/// What the user has done on the Path, by `path_node_item.id`.
class PathProgress extends Equatable {
  /// Copied into unmodifiable maps, so a caller's map can't change it.
  PathProgress(Map<int, int> doneCounts,
      {Map<int, ClassProgress> classes = const {}})
      : doneCounts = Map.unmodifiable(doneCounts),
        classes = Map.unmodifiable(classes);

  const PathProgress._empty()
      : doneCounts = const {},
        classes = const {};

  static const PathProgress empty = PathProgress._empty();

  /// The ticks on videos and quotes: 1 is done, 0 or missing is not.
  final Map<int, int> doneCounts;

  /// The session items. Worked out from the performed sessions, never stored.
  final Map<int, ClassProgress> classes;

  int doneCount(int itemId) => doneCounts[itemId] ?? 0;

  bool isItemDone(PathItem item) => switch (item) {
        SessionPathItem() => classes[item.id]?.isFinished ?? false,
        VideoPathItem() || QuotePathItem() => doneCount(item.id) > 0,
      };

  bool isItemStarted(PathItem item) => switch (item) {
        SessionPathItem() => (classes[item.id]?.timesDone ?? 0) > 0,
        VideoPathItem() || QuotePathItem() => doneCount(item.id) > 0,
      };

  /// A copy with [itemId]'s count set to [count].
  PathProgress withCount(int itemId, int count) =>
      PathProgress({...doneCounts, itemId: count}, classes: classes);

  PathProgress withClasses(Map<int, ClassProgress> classes) =>
      PathProgress(doneCounts, classes: classes);

  @override
  List<Object?> get props => [doneCounts, classes];
}
