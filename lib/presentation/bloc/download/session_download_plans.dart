import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/entities/download/download_plan.dart';
import 'package:pahlevani/domain/repositories/audio_catalog_repository.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/domain/usecases/audio_catalog/effective_morshed.dart';
import 'package:pahlevani/domain/usecases/download/build_download_plan.dart';

/// A session's download plan for every tier, with the athlete's Morshed.
/// Shared by the download window and the preview's "download more" line.
Future<Map<DownloadTier, DownloadPlan>> buildSessionDownloadPlans({
  required int sessionId,
  required TrainingSessionRepository sessionRepository,
  required AudioCatalogRepository audioCatalogRepository,
}) async {
  final tracks = await audioCatalogRepository.getMovementAudioTracks();
  final snapshot = await sessionRepository.getTrainingSessions();
  final detail = buildSessionDetail(sessionId, snapshot);
  final morshedId = effectiveMorshedId(
    selectedId: await audioCatalogRepository.getSelectedMorshedId(),
    morsheds: await audioCatalogRepository.getMorsheds(),
  );
  return {
    for (final tier in DownloadTier.values)
      tier: buildSessionDownloadPlan(
          items: detail.items,
          tracks: tracks,
          morshedId: morshedId,
          tier: tier),
  };
}
