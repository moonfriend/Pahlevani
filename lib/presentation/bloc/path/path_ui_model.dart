import 'package:equatable/equatable.dart';
import 'package:pahlevani/domain/entities/path/path_detail.dart';
import 'package:pahlevani/domain/entities/path/path_progress.dart';
import 'package:pahlevani/domain/usecases/path/path_node_status.dart';

class PathUiModel extends Equatable {
  const PathUiModel({
    this.path,
    this.progress = PathProgress.empty,
    this.nodeStatuses = const {},
    this.currentNodeId,
  });

  final PathDetail? path;
  final PathProgress progress;

  /// Derived per node id — see [derivePathNodeStatus].
  final Map<int, PathNodeStatus> nodeStatuses;

  /// The stop with the "you are here" marker — see `deriveCurrentNode`.
  /// Null when there is no path yet or the whole path is done.
  final int? currentNodeId;

  @override
  List<Object?> get props => [path, progress, nodeStatuses, currentNodeId];
}
