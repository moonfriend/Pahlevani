import 'package:pahlevani/domain/entities/path/path_item.dart';
import 'package:pahlevani/domain/entities/path/path_progress.dart';
import 'package:pahlevani/domain/repositories/path/path_progress_repository.dart';
import 'package:pahlevani/domain/repositories/path_repository.dart';
import 'package:pahlevani/domain/usecases/path/path_position.dart';

/// A session was played to the end: count it on the path item it belongs
/// to (see [pickSessionItemToCredit]). Returns that item, or null when the
/// session isn't (or no longer) needed on the path.
class RecordSessionOnPath {
  RecordSessionOnPath({
    required PathRepository pathRepository,
    required PathProgressRepository progressRepository,
  })  : _pathRepository = pathRepository,
        _progressRepository = progressRepository;

  final PathRepository _pathRepository;
  final PathProgressRepository _progressRepository;

  Future<SessionPathItem?> call(int trainingSessionId) async {
    final path = await _pathRepository.getPath();
    final progress = await _latestProgress();
    final item = pickSessionItemToCredit(path, progress, trainingSessionId);
    if (item == null) return null;
    await _progressRepository.setDoneCount(
        item.id, progress.doneCount(item.id) + 1);
    return item;
  }

  /// The server's progress when reachable, so a count made on another
  /// device isn't overwritten; this device's copy when offline.
  Future<PathProgress> _latestProgress() async {
    try {
      return await _progressRepository.syncFromRemote();
    } catch (_) {
      return _progressRepository.getProgress();
    }
  }
}
