import 'package:hive/hive.dart';
import 'package:pahlevani/data/models/hive_type_ids.dart';

part 'hive_path_progress_model.g.dart';

/// This device's copy of one path item's progress (by `path_node_item.id`).
/// Stored keyed by id (see PathProgressLocalDatabase's `box.put`, not
/// `box.add`) so it is settable, unlike the append-only
/// HiveSessionCompletionRecord.
///
/// Fields 3 and 4 came with server-side progress (migration 0054). Rows
/// written before that only have [completed]; [count] falls back to it.
@HiveType(typeId: HiveTypeIds.pathItemCompletion)
class HivePathItemCompletion extends HiveObject {
  @HiveField(0)
  final int pathItemId;

  @HiveField(1)
  final bool completed;

  @HiveField(2)
  final int? completedAtMillis;

  @HiveField(3)
  final int? doneCount;

  /// True until the server has confirmed this count.
  @HiveField(4)
  final bool? pending;

  HivePathItemCompletion({
    required this.pathItemId,
    required this.completed,
    this.completedAtMillis,
    this.doneCount,
    this.pending,
  });

  int get count => doneCount ?? (completed ? 1 : 0);

  bool get isPending => pending ?? false;
}
