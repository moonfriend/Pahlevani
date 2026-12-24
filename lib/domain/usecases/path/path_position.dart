import 'package:collection/collection.dart';
import 'package:pahlevani/domain/entities/path/path_detail.dart';
import 'package:pahlevani/domain/entities/path/path_item.dart';
import 'package:pahlevani/domain/entities/path/path_node.dart';
import 'package:pahlevani/domain/entities/path/path_progress.dart';
import 'package:pahlevani/domain/usecases/path/path_node_status.dart';

/// The stop the user is on: the first stop, in path order, with something
/// left to do. A new user is therefore on node 0, the pre-entry stop. Stops
/// without items have nothing to do and are passed over. Null once the
/// whole path is done.
///
/// Derived, not stored: there is no lock yet, so this only places the
/// "you are here" marker; every stop stays open.
PathNode? deriveCurrentNode(PathDetail path, PathProgress progress) =>
    path.nodes.firstWhereOrNull((node) =>
        node.items.isNotEmpty &&
        derivePathNodeStatus(node, progress) != PathNodeStatus.done);

/// The item a finished session counts for: the first session item for
/// [trainingSessionId], in path order, that isn't done enough times yet.
/// Usually that is on the current stop. Null when the session isn't on the
/// path or all its items are done.
SessionPathItem? pickSessionItemToCredit(
  PathDetail path,
  PathProgress progress,
  int trainingSessionId,
) =>
    path.nodes
        .expand((node) => node.items)
        .whereType<SessionPathItem>()
        .firstWhereOrNull((item) =>
            item.trainingSessionId == trainingSessionId &&
            !progress.isItemDone(item));
