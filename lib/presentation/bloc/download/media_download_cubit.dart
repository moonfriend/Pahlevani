import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pahlevani/core/utils/app_logger.dart';
import 'package:pahlevani/domain/entities/download/download_plan.dart';
import 'package:pahlevani/domain/entities/download/download_progress.dart';
import 'package:pahlevani/domain/repositories/audio_catalog_repository.dart';
import 'package:pahlevani/domain/repositories/download_preferences_repository.dart';
import 'package:pahlevani/domain/repositories/download_repository.dart';
import 'package:pahlevani/domain/repositories/media_size_repository.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/domain/usecases/download/build_download_plan.dart';
import 'package:pahlevani/domain/usecases/download/estimate_download.dart';
import 'package:pahlevani/domain/usecases/download/tier_on_device.dart';
import 'package:pahlevani/presentation/bloc/download/session_download_plans.dart';
import 'package:pahlevani/presentation/bloc/download/media_download_state.dart';
import 'package:pahlevani/domain/entities/usage/usage_event.dart';
import 'package:pahlevani/domain/services/usage_tracker.dart';
import 'package:dio/dio.dart' show DioException;
import 'dart:io' show FileSystemException, SocketException;

export 'media_download_state.dart';

/// Drives one download dialog: plans per tier → sizes → the athlete's
/// confirmation → download with progress → done (or failed / cancelled).
///
/// Media is downloaded completely before a session is first played (no
/// streaming); see docs in the download backlog / plan.
class MediaDownloadCubit extends Cubit<MediaDownloadState> {
  MediaDownloadCubit({
    required this.target,
    this.offerMore = false,
    required TrainingSessionRepository sessionRepository,
    required AudioCatalogRepository audioCatalogRepository,
    required MediaSizeRepository mediaSizeRepository,
    required DownloadRepository downloadRepository,
    required DownloadPreferencesRepository preferences,
    UsageTracker usage = const NoOpUsageTracker(),
  })  : _usage = usage,
        _sessions = sessionRepository,
        _catalog = audioCatalogRepository,
        _sizes = mediaSizeRepository,
        _downloads = downloadRepository,
        _prefs = preferences,
        super(const MediaDownloadLoading());

  final MediaDownloadTarget target;

  /// "Download more": offer only the tiers above what is on the device, and
  /// ask even when the remembered tier is complete.
  final bool offerMore;
  final TrainingSessionRepository _sessions;
  final AudioCatalogRepository _catalog;
  final MediaSizeRepository _sizes;
  final DownloadRepository _downloads;
  final DownloadPreferencesRepository _prefs;
  final UsageTracker _usage;

  /// The running download, for the study: tier, size, start.
  ({DownloadTier tier, int bytes, DateTime at})? _running;

  /// Suggested when the athlete hasn't chosen a tier yet.
  static const suggestedTier = DownloadTier.followAlong;

  Map<DownloadTier, DownloadPlan> _plans = {};
  Map<String, int> _knownSizes = {};
  StreamSubscription<Object>? _download;

  Future<void> load() async {
    emit(const MediaDownloadLoading());
    try {
      _plans = await _buildPlans();
      final allFiles = _plans.values.reduce(
          (a, b) => a.files.length >= b.files.length ? a : b); // superset
      final local = await _downloads.localUrlsIn(allFiles);
      final missing = allFiles.urls.difference(local);
      try {
        _knownSizes = await _sizes.sizesFor(missing);
      } catch (e) {
        // Sizes are informational; the download itself reports real sizes.
        AppLogger.w('Download sizes unavailable', error: e);
        _knownSizes = {};
      }
      final remembered = target is SessionDownloadTarget
          ? await _prefs.getPreferredTier()
          : null;
      final estimates = {
        for (final t in _plans.keys)
          t: estimateDownload(
              plan: _plans[t]!, alreadyLocal: local, sizes: _knownSizes),
      };
      if (offerMore) {
        final onDevice = tierOnDevice(_plans, local);
        final more = [
          for (final t in _plans.keys)
            if (onDevice == null || t.index > onDevice.index) t,
        ];
        if (more.isEmpty) {
          await _markDone();
          emit(const MediaDownloadDone());
          return;
        }
        emit(MediaDownloadReady(
          tiers: more,
          estimates: estimates,
          selectedTier: more.first,
          isFirstChoice: false,
        ));
        return;
      }
      final tiers = _plans.keys.toList();
      final selected = remembered ??
          (tiers.contains(suggestedTier) ? suggestedTier : tiers.first);
      if (target is SessionDownloadTarget &&
          estimates[selected]!.filesToDownload == 0) {
        // Starting a session whose media is all here (for the tier the
        // athlete uses): don't ask, just go on. A Morshed pack choice keeps
        // its own confirmation.
        await _markDone();
        emit(const MediaDownloadDone());
        return;
      }
      emit(MediaDownloadReady(
        tiers: tiers,
        estimates: estimates,
        selectedTier: selected,
        isFirstChoice: target is SessionDownloadTarget && remembered == null,
      ));
    } catch (e, st) {
      AppLogger.e('Preparing download failed', error: e, stackTrace: st);
      emit(MediaDownloadFailed('$e'));
    }
  }

  void selectTier(DownloadTier tier) {
    final s = state;
    if (s is MediaDownloadReady && s.tiers.contains(tier)) {
      emit(s.withTier(tier));
    }
  }

  /// "Not now": the athlete didn't want to download.
  void decline() {
    final (kind, id) = _targetIds;
    _usage.track(DownloadDeclined(target: kind, id: id));
  }

  (DownloadTargetKind, int) get _targetIds => switch (target) {
        SessionDownloadTarget(:final sessionId) => (
            DownloadTargetKind.session,
            sessionId
          ),
        MorshedPackDownloadTarget(:final morshedId) => (
            DownloadTargetKind.morshedPack,
            morshedId
          ),
      };

  Future<void> start() async {
    final s = state;
    if (s is! MediaDownloadReady) return;
    final tier = s.selectedTier;
    final (kind, id) = _targetIds;
    final bytes = s.selectedEstimate.knownBytes;
    _running = (tier: tier, bytes: bytes, at: DateTime.now());
    _usage.track(
        DownloadStarted(target: kind, id: id, tier: tier.wire, bytes: bytes));
    if (target is SessionDownloadTarget) await _prefs.setPreferredTier(tier);
    emit(MediaDownloadInProgress(
        tier,
        DownloadProgress(
            filesDone: 0,
            filesTotal: s.selectedEstimate.filesToDownload,
            bytesDone: 0,
            bytesTotal: s.selectedEstimate.knownBytes)));
    await _download?.cancel();
    _download =
        _downloads.downloadPlan(_plans[tier]!, knownSizes: _knownSizes).listen(
      (p) => emit(MediaDownloadInProgress(tier, p)),
      onError: (Object e) {
        AppLogger.w('Download failed', error: e);
        final (kind, id) = _targetIds;
        _usage.track(DownloadFailed(
            target: kind,
            id: id,
            tier: _running?.tier.wire,
            error: downloadErrorKindOf(e)));
        _running = null;
        emit(MediaDownloadFailed('$e'));
      },
      onDone: _finish,
      cancelOnError: true,
    );
  }

  Future<void> _finish() async {
    if (state is! MediaDownloadInProgress) return;
    final running = _running;
    if (running != null) {
      final (kind, id) = _targetIds;
      _usage.track(DownloadFinished(
        target: kind,
        id: id,
        tier: running.tier.wire,
        bytes: running.bytes,
        seconds: DateTime.now().difference(running.at).inMilliseconds / 1000,
      ));
      _running = null;
    }
    await _markDone();
    emit(const MediaDownloadDone());
  }

  /// A session whose media is all on the device is flagged downloaded, so
  /// the list's badge and Start agree.
  Future<void> _markDone() async {
    final t = target;
    if (t is SessionDownloadTarget) {
      await _downloads.markTrainingSessionDownloaded(t.sessionId);
    }
  }

  /// Stops a running download (finished files are kept) and returns to the
  /// confirmation step with fresh estimates.
  Future<void> cancel() async {
    await _download?.cancel();
    _download = null;
    await load();
  }

  Future<void> retry() => load();

  Future<Map<DownloadTier, DownloadPlan>> _buildPlans() async {
    final tracks = await _catalog.getMovementAudioTracks();
    switch (target) {
      case MorshedPackDownloadTarget(:final morshedId):
        return {
          DownloadTier.audio:
              buildMorshedPackPlan(morshedId: morshedId, tracks: tracks),
        };
      case SessionDownloadTarget(:final sessionId):
        return buildSessionDownloadPlans(
            sessionId: sessionId,
            sessionRepository: _sessions,
            audioCatalogRepository: _catalog);
    }
  }

  @override
  Future<void> close() async {
    await _download?.cancel();
    return super.close();
  }
}

/// A download failure's class for the usage study.
DownloadErrorKind downloadErrorKindOf(Object error) => switch (error) {
      FileSystemException() => DownloadErrorKind.storage,
      SocketException() || DioException() => DownloadErrorKind.network,
      _ => DownloadErrorKind.other,
    };
