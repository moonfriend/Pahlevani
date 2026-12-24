import 'package:pahlevani/domain/entities/path/path_node.dart';
import 'package:pahlevani/domain/entities/path/path_progress.dart';

enum PathNodeStatus { notStarted, inProgress, done }

/// Derived from item progress, not a stored flag — always consistent (an
/// admin adding a new item to an already-"done" node can't leave it stuck
/// complete). A node with zero items is [PathNodeStatus.notStarted], not
/// vacuously done. A session item done fewer times than asked makes its
/// node [PathNodeStatus.inProgress].
PathNodeStatus derivePathNodeStatus(PathNode node, PathProgress progress) {
  if (node.items.isEmpty) return PathNodeStatus.notStarted;
  final doneCount = node.items.where(progress.isItemDone).length;
  if (doneCount == node.items.length) return PathNodeStatus.done;
  final anyStarted = node.items.any((item) => progress.doneCount(item.id) > 0);
  return anyStarted ? PathNodeStatus.inProgress : PathNodeStatus.notStarted;
}
