import 'package:pahlevani/domain/entities/path/path_node.dart';
import 'package:pahlevani/domain/entities/path/path_progress.dart';

enum PathNodeStatus { notStarted, inProgress, done }

/// Derived from item progress, not a stored flag — always consistent (an
/// admin adding a new item to an already-"done" node can't leave it stuck
/// complete). A node with zero items is [PathNodeStatus.notStarted], not
/// vacuously done. When a class counts as done: see `ClassProgress`.
PathNodeStatus derivePathNodeStatus(PathNode node, PathProgress progress) {
  if (node.items.isEmpty) return PathNodeStatus.notStarted;
  if (node.items.every(progress.isItemDone)) return PathNodeStatus.done;
  return node.items.any(progress.isItemStarted)
      ? PathNodeStatus.inProgress
      : PathNodeStatus.notStarted;
}
