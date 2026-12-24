import 'package:supabase_flutter/supabase_flutter.dart';

/// The signed-in user's rows in `path_item_progress` (migration 0054). RLS
/// limits every read and write to the caller's own rows, and the database
/// fills in `user_id` itself, so the app never sends it.
abstract class PathProgressRemoteDataSource {
  /// Item id → done count.
  Future<Map<int, int>> fetchMyCounts();

  Future<void> upsertCount(int itemId, int count);
}

class PathProgressRemoteDataSourceImpl implements PathProgressRemoteDataSource {
  static const _table = 'path_item_progress';

  final SupabaseClient _client;

  PathProgressRemoteDataSourceImpl({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  @override
  Future<Map<int, int>> fetchMyCounts() async {
    final rows =
        await _client.from(_table).select('path_node_item_id, done_count');
    return {
      for (final row in rows)
        (row['path_node_item_id'] as num).toInt():
            (row['done_count'] as num).toInt(),
    };
  }

  @override
  Future<void> upsertCount(int itemId, int count) async {
    await _client.from(_table).upsert(
      {'path_node_item_id': itemId, 'done_count': count},
      onConflict: 'user_id,path_node_item_id',
    );
  }
}
