import 'package:pahlevani/core/utils/app_logger.dart';
import 'package:pahlevani/data/datasources/path/path_progress_local_database.dart';
import 'package:pahlevani/data/datasources/path/path_progress_remote_datasource.dart';
import 'package:pahlevani/domain/entities/path/path_progress.dart';
import 'package:pahlevani/domain/repositories/path/path_progress_repository.dart';

class PathProgressRepositoryImpl implements PathProgressRepository {
  final PathProgressLocalDatabase localDatabase;
  final PathProgressRemoteDataSource remoteDataSource;

  /// The signed-in user's id, or null when signed out. A function, not a
  /// value, because the user changes while this singleton lives.
  final String? Function() currentUserId;

  PathProgressRepositoryImpl({
    required this.localDatabase,
    required this.remoteDataSource,
    required this.currentUserId,
  });

  @override
  Future<PathProgress> getProgress() async {
    final userId = currentUserId();
    if (userId == null) return PathProgress.empty;
    return PathProgress(await localDatabase.getCounts(userId));
  }

  @override
  Future<PathProgress> syncFromRemote() async {
    final userId = currentUserId();
    if (userId == null) return PathProgress.empty;
    final pending = await localDatabase.getPending(userId);
    for (final entry in pending.entries) {
      await _send(userId, entry.key, entry.value);
    }
    final serverCounts = await remoteDataSource.fetchMyCounts();
    await localDatabase.replaceWithServer(userId, serverCounts);
    return PathProgress(await localDatabase.getCounts(userId));
  }

  @override
  Future<void> setDoneCount(int itemId, int count) async {
    final userId = currentUserId();
    if (userId == null) return;
    await localDatabase.setCount(userId, itemId, count, pending: true);
    try {
      await _send(userId, itemId, count);
    } catch (e) {
      AppLogger.w('Path progress for item $itemId not sent; queued: $e');
    }
  }

  Future<void> _send(String userId, int itemId, int count) async {
    await remoteDataSource.upsertCount(itemId, count);
    await localDatabase.markSent(userId, itemId, count);
  }
}
