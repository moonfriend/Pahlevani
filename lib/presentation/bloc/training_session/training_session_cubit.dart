import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:pahlevani/core/utils/app_logger.dart';
import 'package:equatable/equatable.dart';
import 'package:pahlevani/data/mappers/snapshot_builders.dart';
import 'package:pahlevani/domain/usecases/training_session/session_equipment.dart';
import 'package:pahlevani/domain/entities/audio_catalog/movement_audio_track.dart';
import 'package:pahlevani/domain/entities/progression/ladder_progress.dart';
import 'package:pahlevani/domain/entities/training_session/prescription.dart';
import 'package:pahlevani/domain/entities/training_session/session_details.dart';
import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/domain/repositories/audio_catalog_repository.dart';
import 'package:pahlevani/domain/repositories/download_repository.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/domain/usecases/audio_catalog/effective_morshed.dart';
import 'package:pahlevani/domain/usecases/audio_catalog/resolve_audio_track.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/usecases/library/library_moves.dart'
    as catalogue;
import 'package:pahlevani/domain/usecases/progression/ladder_progress_of.dart';
import 'package:pahlevani/presentation/bloc/training_session/training_sessions_ui_model.dart';
import 'package:pahlevani/presentation/pages/training_session/download_status.dart';

part 'training_session_state.dart';

class TrainingSessionCubit extends Cubit<TrainingSessionState> {
  final TrainingSessionRepository _sessionRepository;
  final DownloadRepository _downloadRepository;
  final AudioCatalogRepository _audioCatalogRepository;

  // Store current data locally in cubit to avoid passing it around in states excessively
  // todo: design issue: data should go in the state
  DomainSnapshot _currentTSSnapshot = NullDomainSnapshot();
  Map<int, DownloadStatus> _currentDownloadStatus = {};

  // Cached alongside _currentTSSnapshot so buildTrainingSessionsUiModel() can
  // stay synchronous — refreshed on initialize() and whenever the athlete's
  // Morshed choice might have changed (see refreshAudioSelection()).
  List<MovementAudioTrack> _audioTracks = const [];
  int? _selectedMorshedId;

  // Future<DomainSnapshot> get currentTSSnapshot => _sessionRepository.getTrainingSessions();

  TrainingSessionCubit({
    required TrainingSessionRepository sessionRepository,
    required DownloadRepository downloadRepository,
    required AudioCatalogRepository audioCatalogRepository,
  })  : _sessionRepository = sessionRepository,
        _downloadRepository = downloadRepository,
        _audioCatalogRepository = audioCatalogRepository,
        super(TrainingSessionInitial());

  Future<void> _refreshAudioCatalog() async {
    try {
      _audioTracks = await _audioCatalogRepository.getMovementAudioTracks();
      // Same rule as the player and downloads: choice, else the default.
      _selectedMorshedId = effectiveMorshedId(
        selectedId: await _audioCatalogRepository.getSelectedMorshedId(),
        morsheds: await _audioCatalogRepository.getMorsheds(),
      );
    } catch (_) {
      // Leave previous values in place — duration estimates just go stale,
      // this should never take the sessions list down.
    }
  }

  /// Re-resolves audio-catalog data and re-emits — call after returning from
  /// the Morshed picker so session-list duration estimates reflect the new
  /// choice immediately, not just on the next cold start.
  Future<void> refreshAudioSelection() async {
    await _refreshAudioCatalog();
    if (!isClosed) {
      emit(TrainingSessionLoaded(uiModel: buildTrainingSessionsUiModel()));
    }
  }

  /// Loads initial download statuses and fetches the training_session list.
  /// Returns fast from Hive on subsequent launches, then syncs remote in background.
  Future<void> initialize() async {
    await loadInitialStatuses();
    await _refreshAudioCatalog();
    await fetchTrainingSessions();
    // Fire-and-forget: refresh from Supabase; re-emits when done.
    unawaited(_sessionRepository.syncFromRemote().then((snap) {
      if (isClosed) return;
      _currentTSSnapshot = snap;
      _downloadRepository.getInitialDownloadStatuses().then((statuses) {
        if (isClosed) return;
        _currentDownloadStatus = statuses;
        emit(TrainingSessionLoaded(uiModel: buildTrainingSessionsUiModel()));
      });
    }).catchError((_) {})); // silent: Hive data already shown
  }

  /// Fetches everything from the server again and shows it — after the
  /// account was activated, the server returns what it hid before
  /// (migration 0045). Offline, the shown sessions stay.
  Future<void> resync() async {
    try {
      await _refreshAudioCatalog();
      _currentTSSnapshot = await _sessionRepository.syncFromRemote();
      _currentDownloadStatus =
          await _downloadRepository.getInitialDownloadStatuses();
      if (!isClosed) {
        emit(TrainingSessionLoaded(uiModel: buildTrainingSessionsUiModel()));
      }
    } catch (e) {
      AppLogger.w('Session resync failed — keeping what is shown', error: e);
    }
  }

  /// Shows the sessions as they are now, from the device — after a workout,
  /// which can change a ladder's next session and what is learnt.
  Future<void> reload() async {
    try {
      _currentTSSnapshot = await _sessionRepository.getTrainingSessions();
    } catch (e, st) {
      AppLogger.e('Sessions not reloaded', error: e, stackTrace: st);
      return;
    }
    if (!isClosed) {
      emit(TrainingSessionLoaded(uiModel: buildTrainingSessionsUiModel()));
    }
  }

  /// How far the person is on each ladder of [sessionId].
  List<LadderProgress> ladderProgress(int sessionId) =>
      sessionLadderProgress(sessionId, _currentTSSnapshot);

  /// Loads download statuses from the repository.
  Future<void> loadInitialStatuses() async {
    // No need for loading state here, happens quickly
    try {
      _currentDownloadStatus =
          await _downloadRepository.getInitialDownloadStatuses();
      // If training_sessions are already loaded, emit loaded state with statuses
      if (_currentTSSnapshot.isNotEmpty) {
        emit(TrainingSessionLoaded(uiModel: buildTrainingSessionsUiModel()));
      }
    } catch (_) {}
  }

  /// Fetches training_sessions from the repository.
  Future<void> fetchTrainingSessions({bool forceRefresh = false}) async {
    // Avoid refetch if already loaded unless forced
    if (state is TrainingSessionLoaded && !forceRefresh) {
      return;
    }
    // Use TrainingSessionLoading state, preserving current lists/statuses
    emit(TrainingSessionLoading(uiModel: buildTrainingSessionsUiModel()));

    // domainSnapShot: _currentTSSnapshot, downloadStatus: _currentDownloadStatus));
    try {
      _currentTSSnapshot =
          await _sessionRepository.getTrainingSessions(refresh: forceRefresh);
      // Merge fetched training_sessions with current download statuses
      emit(TrainingSessionLoaded(
        uiModel: buildTrainingSessionsUiModel(),
        // domainSnapShot: _currentTSSnapshot,
        // downloadStatus: _currentDownloadStatus,
      ));
    } catch (e) {
      emit(TrainingSessionError(
        message: "Failed to load training_sessions: ${e.toString()}",
        uiModel: buildTrainingSessionsUiModel(),
      ));
    }
  }

  TrainingSessionsUiModel buildTrainingSessionsUiModel() {
    final itemCounts = <int, int>{};
    final durations = <int, int>{};
    for (final entry in _currentTSSnapshot.itemsBySessionId.entries) {
      final sessionId = entry.key;
      // A Learn video isn't a move, and its length isn't known.
      final items = entry.value.where((i) => !i.isLearn).toList();
      itemCounts[sessionId] = items.length;
      var total = 0;
      var allKnown = true;
      for (final item in items) {
        final seconds = moveDurationSeconds(item);
        if (seconds == null) {
          allKnown = false;
        } else {
          total += seconds;
        }
      }
      if (allKnown) durations[sessionId] = total;
    }
    return TrainingSessionsUiModel(
      trainingSessions: _currentTSSnapshot.sessionsById.values.toList(),
      downloadStatuses: _currentDownloadStatus,
      sessionItemCounts: itemCounts,
      sessionDurations: durations,
      sessionItems: _currentTSSnapshot.itemsBySessionId,
      sessionEquipment: _currentTSSnapshot.itemsBySessionId.map((id, items) =>
          MapEntry(
              id, sessionEquipment(items, _currentTSSnapshot.movementsById))),
    );
  }

  /// Whether [sessionId]'s media is on the device (not downloaded when the
  /// statuses aren't known yet).
  DownloadStatus downloadStatusOf(int sessionId) =>
      _currentDownloadStatus[sessionId] ?? DownloadStatus.notDownloaded;

  /// The Library's cards, and the versions behind those that are a family.
  List<Movement> get libraryMoves =>
      catalogue.libraryMoves(_currentTSSnapshot.movementsById.values);
  Map<int, List<Movement>> get libraryVersions =>
      catalogue.libraryVersions(_currentTSSnapshot.movementsById.values);

  /// Estimated play seconds of one session move with the athlete's
  /// Morshed, or null when unknown (exercise missing, or no recording).
  int? moveDurationSeconds(TrainingItem item) {
    final movement = _currentTSSnapshot.movementsById[item.movementId];
    if (movement == null) return null;
    // Same resolution the player actually plays through — there is no more
    // legacy per-exercise fallback, so when this comes up null the move's
    // duration is simply unknown.
    final resolved = resolveAudioTrack(
      movementTypeId: movement.movementTypeId,
      chosenMorshedId: _selectedMorshedId,
      availableTracks: _audioTracks,
    );
    final trackDuration = resolved?.durationSeconds;
    if (trackDuration == null) return null;
    final defaultReps =
        resolved?.repetitionsDefault ?? movement.repetitionsDefault;
    final repsToDo = item.prescription is RepsPresc
        ? (item.prescription as RepsPresc).count
        : defaultReps;
    return (trackDuration / defaultReps * repsToDo).round();
  }

  /// Returns the detailed item list for a session, built from the in-memory snapshot.
  /// Returns null if the snapshot hasn't loaded yet.
  SessionDetail? getSessionDetail(int sessionId) {
    if (_currentTSSnapshot.isEmpty) return null;
    try {
      return buildSessionDetail(sessionId, _currentTSSnapshot);
    } catch (_) {
      return null;
    }
  }

  Future<void> updateTrainingSession(
    TrainingSession session, {
    List<ItemDetail>? items,
  }) async {
    try {
      final existsAsUserSession =
          _currentTSSnapshot.sessionsById[session.id]?.isUserCreated ?? false;
      if (existsAsUserSession) {
        await _sessionRepository.updateTrainingSession(session, items: items);
      } else {
        await _sessionRepository.saveTrainingSession(session, items: items);
      }
      // Repository patched _domainSnapshot in-memory after the Hive write,
      // so refresh:false returns the already-updated snapshot — no network wait.
      _currentTSSnapshot =
          await _sessionRepository.getTrainingSessions(refresh: false);
      emit(TrainingSessionLoaded(uiModel: buildTrainingSessionsUiModel()));

      // Remote sync in the background — keeps the list in sync without blocking.
      unawaited(
          _sessionRepository.getTrainingSessions(refresh: true).then((snap) {
        _currentTSSnapshot = snap;
        if (!isClosed) {
          emit(TrainingSessionLoaded(uiModel: buildTrainingSessionsUiModel()));
        }
      }).catchError((_) {}));
    } catch (e) {
      emit(TrainingSessionError(
        message: 'Failed to update session: $e',
        uiModel: buildTrainingSessionsUiModel(),
      ));
    }
  }

  /// Trainer-only. See TrainingSessionRepository.saveOwnedSession — a real
  /// remote write, unlike updateTrainingSession/saveTrainingSession. Saves
  /// the session's own content; not assigned to anyone until
  /// assignToTrainees() is also called.
  Future<TrainingSession?> saveOwnedSession({
    required TrainingSession session,
    required List<ItemDetail> items,
  }) async {
    try {
      final saved = await _sessionRepository.saveOwnedSession(
        session: session,
        items: items,
      );
      _currentTSSnapshot =
          await _sessionRepository.getTrainingSessions(refresh: false);
      emit(TrainingSessionLoaded(uiModel: buildTrainingSessionsUiModel()));
      return saved;
    } catch (e) {
      emit(TrainingSessionError(
        message: 'Failed to save session: $e',
        uiModel: buildTrainingSessionsUiModel(),
      ));
      return null;
    }
  }

  /// Trainer-only. Assigns [sessionId] to every trainee in [traineeUserIds]
  /// — one call per trainee under the hood, so a partial failure still
  /// leaves the successful ones assigned rather than rolling back.
  Future<void> assignToTrainees({
    required int sessionId,
    required List<String> traineeUserIds,
  }) async {
    try {
      for (final traineeUserId in traineeUserIds) {
        await _sessionRepository.assignSessionToTrainee(
          sessionId: sessionId,
          traineeUserId: traineeUserId,
        );
      }
    } catch (e) {
      emit(TrainingSessionError(
        message: 'Failed to assign session: $e',
        uiModel: buildTrainingSessionsUiModel(),
      ));
    }
  }

  Future<void> deleteTrainingSession(int sessionId) async {
    try {
      await _sessionRepository.deleteTrainingSession(sessionId);
      await fetchTrainingSessions(forceRefresh: true);
    } catch (e) {
      emit(TrainingSessionError(
        message: 'Failed to delete session: $e',
        uiModel: buildTrainingSessionsUiModel(),
      ));
    }
  }
}
