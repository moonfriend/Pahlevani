import 'package:pahlevani/domain/entities/path/path_progress.dart';
import 'package:pahlevani/domain/repositories/path/path_progress_repository.dart';

/// In-memory progress. [serverCounts], when set, is what [syncFromRemote]
/// returns (progress made on another device); otherwise sync returns the
/// local counts.
class FakePathProgressRepository implements PathProgressRepository {
  FakePathProgressRepository({Map<int, int>? counts, this.serverCounts})
      : counts = Map.of(counts ?? const {});

  final Map<int, int> counts;
  Map<int, int>? serverCounts;
  int syncCallCount = 0;

  @override
  Future<PathProgress> getProgress() async => PathProgress(counts);

  @override
  Future<PathProgress> syncFromRemote() async {
    syncCallCount++;
    final server = serverCounts;
    if (server != null) {
      counts
        ..clear()
        ..addAll(server);
    }
    return PathProgress(counts);
  }

  @override
  Future<void> setDoneCount(int itemId, int count) async {
    counts[itemId] = count;
    serverCounts?[itemId] = count;
  }
}
