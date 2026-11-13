import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pahlevani/core/utils/app_logger.dart';
import 'package:pahlevani/domain/entities/download/download_plan.dart';
import 'package:pahlevani/domain/repositories/audio_catalog_repository.dart';
import 'package:pahlevani/domain/repositories/download_repository.dart';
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
  })  : _sessions = sessionRepository,
        _catalog = audioCatalogRepository,
        _downloads = downloadRepository,
        super(SessionDownloadLevel.none);

  final int sessionId;
  final TrainingSessionRepository _sessions;
  final AudioCatalogRepository _catalog;
  final DownloadRepository _downloads;

  Future<void> load() async {
    try {
      final plans = await buildSessionDownloadPlans(
          sessionId: sessionId,
          sessionRepository: _sessions,
          audioCatalogRepository: _catalog);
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
}
