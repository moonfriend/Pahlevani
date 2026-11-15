import 'package:pahlevani/domain/entities/download/download_plan.dart';

/// Frees space taken by downloads. Kept apart from [DownloadRepository] so
/// only the code that removes downloads depends on it.
abstract class DownloadRemover {
  /// Deletes [plan]'s files from the device; files not there are skipped.
  Future<void> removeFiles(DownloadPlan plan);

  /// The session no longer counts as downloaded (Start asks again).
  Future<void> unmarkTrainingSessionDownloaded(int sessionId);
}
