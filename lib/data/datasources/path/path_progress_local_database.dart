import 'package:hive_flutter/hive_flutter.dart';
import 'package:pahlevani/data/models/hive_path_progress_model.dart';
import 'package:pahlevani/data/models/hive_type_ids.dart';

/// This device's copy of the user's path progress, and the queue of counts
/// not yet sent to the server (`pending`). One box per user, so two people
/// signing in on the same device never see each other's progress.
///
/// Keyed by item id via `box.put` (not `.add()`), so a count is settable.
class PathProgressLocalDatabase {
  static const String _boxPrefix = 'path_progress_';

  static Future<void> init() async {
    registerHiveAdapter(HivePathItemCompletionAdapter());
  }

  Future<Box<HivePathItemCompletion>> _box(String userId) =>
      Hive.openBox<HivePathItemCompletion>('$_boxPrefix$userId');

  Future<Map<int, int>> getCounts(String userId) async {
    final box = await _box(userId);
    return {for (final row in box.values) row.pathItemId: row.count};
  }

  /// The counts the server hasn't confirmed yet.
  Future<Map<int, int>> getPending(String userId) async {
    final box = await _box(userId);
    return {
      for (final row in box.values.where((r) => r.isPending))
        row.pathItemId: row.count,
    };
  }

  Future<void> setCount(String userId, int itemId, int count,
      {required bool pending}) async {
    final box = await _box(userId);
    await box.put(itemId.toString(), _row(itemId, count, pending: pending));
  }

  /// The server stored [sentCount] for [itemId]. Clears the pending flag
  /// only if the count hasn't changed again since it was sent.
  Future<void> markSent(String userId, int itemId, int sentCount) async {
    final box = await _box(userId);
    final row = box.get(itemId.toString());
    if (row == null || row.count != sentCount) return;
    await box.put(itemId.toString(), _row(itemId, sentCount, pending: false));
  }

  /// Replaces the copy with the server's counts, keeping unsent changes:
  /// they are newer than anything the server has from this device.
  Future<void> replaceWithServer(
      String userId, Map<int, int> serverCounts) async {
    final box = await _box(userId);
    final pending = {
      for (final row in box.values.where((r) => r.isPending))
        row.pathItemId: row,
    };
    await box.clear();
    await box.putAll({
      for (final entry in serverCounts.entries)
        if (!pending.containsKey(entry.key))
          entry.key.toString(): _row(entry.key, entry.value, pending: false),
      for (final row in pending.values)
        row.pathItemId.toString():
            _row(row.pathItemId, row.count, pending: true),
    });
  }

  HivePathItemCompletion _row(int itemId, int count, {required bool pending}) =>
      HivePathItemCompletion(
        pathItemId: itemId,
        completed: count > 0,
        completedAtMillis: DateTime.now().millisecondsSinceEpoch,
        doneCount: count,
        pending: pending,
      );
}
