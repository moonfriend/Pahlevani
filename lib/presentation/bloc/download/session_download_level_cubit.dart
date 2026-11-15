import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pahlevani/core/utils/app_logger.dart';
import 'package:pahlevani/domain/entities/download/download_plan.dart';
import 'package:pahlevani/domain/repositories/audio_catalog_repository.dart';
import 'package:pahlevani/domain/repositories/download_remover.dart';
import 'package:pahlevani/domain/repositories/download_repository.dart';
import 'package:pahlevani/domain/usecases/download/files_only_in.dart';
import 'package:pahlevani/presentation/pages/training_session/download_status.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/domain/usecases/download/tier_on_device.dart';
import 'package:pahlevani/presentation/bloc/download/session_download_plans.dart';

/// What of a session is on the device, and the next tier one could add.
class SessionDownloadLevel extends Equatable {
  const SessionDownloadLevel({this.onDevice, this.next});

  /// Not known yet, or nothing downloaded.
  static const none = SessionDownloadLevel();

  /// The largest complete tier, or null when nothing is downloaded.
  final DownloadTier? onDevice;

  /// The tier after [onDevice], or null when there is nothing more.
  final DownloadTier? next;

  @override
  List<Object?> get props => [onDevice, next];
}

/// Feeds the preview's "Audio only on this phone · Download more" line, so
/// an athlete who chose a small download can still add the videos later.
class SessionDownloadLevelCubit extends Cubit<SessionDownloadLevel> {
  SessionDownloadLevelCubit({
    required this.sessionId,
    required TrainingSessionRepository sessionRepository,
    required AudioCatalogRepository audioCatalogRepository,
    required DownloadRepository downloadRepository,
    DownloadRemover? remover,
  })  : _sessions = sessionRepository,
        _catalog = audioCatalogRepository,
        _downloads = downloadRepository,
        _remover = remover,
        super(SessionDownloadLevel.none);

  final int sessionId;
  final TrainingSessionRepository _sessions;
  final AudioCatalogRepository _catalog;
  final DownloadRepository _downloads;
  final DownloadRemover? _remover;

  /// Whether [remove] can run (not in tests or places without a remover).
  bool get canRemove => _remover != null;

  Future<Map<DownloadTier, DownloadPlan>> _plansOf(int id) =>
      buildSessionDownloadPlans(
          sessionId: id,
          sessionRepository: _sessions,
          audioCatalogRepository: _catalog);

  Future<void> load() async {
    try {
      final plans = await _plansOf(sessionId);
      final all = plans[DownloadTier.values.last]!; // the superset
      final onDevice = tierOnDevice(plans, await _downloads.localUrlsIn(all));
      final next = onDevice == null || onDevice == DownloadTier.values.last
          ? null
          : DownloadTier.values[onDevice.index + 1];
      if (!isClosed) {
        emit(SessionDownloadLevel(onDevice: onDevice, next: next));
      }
    } catch (e) {
      // Only a hint on the preview; Start still checks the download.
      AppLogger.w('Download level unavailable', error: e);
    }
  }

  /// Deletes this session's files, keeping those another downloaded session
  /// uses. The "downloaded" mark goes first, so a failure half-way leaves a
  /// session that asks to download again rather than one missing files.
  Future<void> remove() async {
    final remover = _remover;
    if (remover == null) return;
    final mine = (await _plansOf(sessionId))[DownloadTier.values.last]!;
    final others = [
      for (final MapEntry(key: id, value: status)
          in (await _downloads.getInitialDownloadStatuses()).entries)
        if (id != sessionId && status == DownloadStatus.downloaded)
          (await _plansOf(id))[DownloadTier.values.last]!,
    ];
    await remover.unmarkTrainingSessionDownloaded(sessionId);
    await remover.removeFiles(filesOnlyIn(mine, others));
    await load();
  }
}
