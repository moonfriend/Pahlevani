import 'package:pahlevani/domain/entities/path/path_progress.dart';

/// The signed-in user's path progress. The server (`path_item_progress`) is
/// the source of truth; the device keeps a copy so the path still shows
/// progress offline, and queues counts it couldn't send yet. Signed out
/// there is no progress.
abstract class PathProgressRepository {
  /// This device's copy — fast, no network.
  Future<PathProgress> getProgress();

  /// Sends queued counts, then reads the server's progress and returns it.
  /// Throws if the server can't be reached.
  Future<PathProgress> syncFromRemote();

  /// Saves [count] for [itemId] on the device, then sends it to the server.
  /// A failed send is queued for the next [syncFromRemote], not thrown.
  Future<void> setDoneCount(int itemId, int count);
}
