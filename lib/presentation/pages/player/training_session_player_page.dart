import 'dart:async';
import 'dart:math' as math;
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:pahlevani/core/release_features.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:pahlevani/presentation/widgets/download/media_download_dialog.dart';
import 'package:pahlevani/presentation/bloc/download/media_download_cubit.dart';
import 'package:pahlevani/core/di/dependency_injection.dart';
import 'package:pahlevani/core/utils/app_logger.dart';
import 'package:pahlevani/domain/entities/training_session/movement.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/domain/entities/tracking/session_completion_record.dart';
import 'package:pahlevani/domain/repositories/audio_catalog_repository.dart';
import 'package:pahlevani/domain/repositories/download_repository.dart';
import 'package:pahlevani/domain/usecases/player/resolve_learning_video.dart';
import 'package:pahlevani/domain/repositories/learnt_movements_repository.dart';
import 'package:pahlevani/domain/repositories/tracking/training_history_repository.dart';
import 'package:pahlevani/domain/repositories/training_session_repository.dart';
import 'package:pahlevani/domain/services/audio_player_service.dart';
import 'package:pahlevani/domain/services/player_notification_service.dart';
import 'package:pahlevani/domain/usecases/tracking/detect_tracked_movements.dart';
import 'package:pahlevani/presentation/bloc/path/path_cubit.dart';
import 'package:pahlevani/domain/player/move_timeline.dart';
import 'package:pahlevani/presentation/bloc/player/session_player_cubit.dart';
import 'package:pahlevani/presentation/bloc/player/move_progress_cubit.dart';
import 'package:pahlevani/presentation/bloc/player/player_mode.dart';
import 'package:pahlevani/domain/entities/skill/skill_progress.dart';
import 'package:pahlevani/domain/entities/performed_session/played_item.dart';
import 'package:pahlevani/domain/repositories/performed_session_repository.dart';
import 'package:pahlevani/domain/usecases/performed_session/save_performed_session.dart';
import 'package:pahlevani/presentation/pages/session_flow/complete_page.dart';
import 'package:pahlevani/presentation/pages/session_flow/confirm_reps_page.dart';
import 'package:pahlevani/presentation/widgets/player/learn_view.dart';
import 'package:pahlevani/presentation/pages/session_flow/rep_log_page.dart';
import 'package:pahlevani/presentation/bloc/tracking/training_history_cubit.dart';
import 'package:pahlevani/presentation/widgets/exercise_image_provider.dart';
import 'package:pahlevani/core/theme/kashi/kashi_palette.dart';
import 'package:pahlevani/core/theme/kashi/kashi_typography.dart';
import 'package:pahlevani/domain/usecases/audio_catalog/effective_morshed.dart';
import 'package:pahlevani/presentation/widgets/kashi/kashi_action_button.dart';
import 'package:pahlevani/presentation/pages/library/learning_card_page.dart';
import 'package:pahlevani/presentation/widgets/kashi/move_placeholder.dart';
import 'package:pahlevani/presentation/widgets/player/kashi/move_list_drawer.dart';
import 'package:pahlevani/presentation/widgets/player/kashi/rep_star.dart';
import 'package:pahlevani/presentation/widgets/player/kashi/segment_progress.dart';
import 'package:pahlevani/presentation/widgets/player/kashi/video_scrub_bar.dart';
import 'package:pahlevani/domain/entities/audio/training_item_with_audio.dart';
import 'package:pahlevani/presentation/widgets/player/fullscreen_mode.dart';
import 'package:pahlevani/presentation/widgets/player/passive_video.dart';
import 'package:pahlevani/presentation/widgets/player/video_follower.dart';
import 'package:pahlevani/presentation/layout/kashi_layout.dart';
import '../../usage/app_routes.dart';
import '../../usage/back_signals.dart';
import '../../usage/usage_ui.dart';
import '../../usage/usage_scope.dart';
import '../../../domain/entities/usage/usage_event.dart';
import '../../../domain/usage/open_session.dart';
import '../../widgets/usage/tap_probe.dart';
import '../../widgets/usage/tap_probe_ids.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Page shell
// ─────────────────────────────────────────────────────────────────────────────
class AudioPlayerPage extends StatefulWidget {
  const AudioPlayerPage({
    super.key,
    required this.trainingSession,
    required this.mode,
    this.pathNodeId,
    this.repLogging = ReleaseFeatures.repLogging,
  });
  final TrainingSession trainingSession;
  final PlayerMode mode;

  /// The stop on the Path this was started from, which it then counts for.
  final int? pathNodeId;

  /// Whether counted moves open the Rep log; see [ReleaseFeatures].
  final bool repLogging;

  @override
  State<AudioPlayerPage> createState() => _AudioPlayerPageState();
}

class _AudioPlayerPageState extends State<AudioPlayerPage> {
  TrainingSession get _session => widget.trainingSession;
  late final SessionPlayerCubit _cubit;

  /// The current move's position/rep, for the rep counter and progress bar
  /// only — kept out of the player state so the page doesn't rebuild at
  /// audio speed.
  late final MoveProgressCubit _progress;

  final _precachedUrls = <String>{};

  /// The move video fills the screen (⛶, or a phone held sideways). The key
  /// moves the one stage — and its synced video — between the two layouts.
  bool _fullscreen = false;
  bool? _landscapePhone;
  final _stageKey = GlobalKey();
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  /// The person is being asked about leaving, or is on the way out.
  bool _leaving = false;
  bool _learnEndedMeanwhile = false;

  /// Whether the video fills the screen right now.
  bool _isFullscreen(SessionPlayerState state) =>
      _fullscreen &&
      state is! PlayerLearning &&
      _showsVideo(state.currentTrack);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Turning the phone follows the rotation; the button decides in between.
    final landscape = isLandscapePhone(MediaQuery.sizeOf(context));
    if (landscape != _landscapePhone) {
      _landscapePhone = landscape;
      _fullscreen = landscape;
    }
  }

  void _toggleFullscreen() {
    context.usage.track(PlayerFullscreen(on: !_fullscreen));
    setState(() => _fullscreen = !_fullscreen);
  }

  /// The effective Morshed's name for the top bar; null until known (or
  /// when there is no roster), and then the label is simply left out.
  String? _morshedName;

  @override
  void initState() {
    super.initState();
    _cubit = _createPlayer();
    _progress = MoveProgressCubit(_cubit.timeline);
    _cubit.loadTracks();
    unawaited(_loadMorshedName());
    // Kept on for the whole session (not just while isPlaying) so a brief
    // pause to check form doesn't let the screen lock mid-training.
    unawaited(_keepScreenOn(true));
  }

  /// Best effort: some platforms can't hold a wake lock (Linux without a
  /// screensaver service throws), and that must never break the session.
  Future<void> _keepScreenOn(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } catch (e) {
      AppLogger.w('Wake lock unavailable', error: e);
    }
  }

  Future<void> _loadMorshedName() async {
    try {
      final catalog = getIt<AudioCatalogRepository>();
      final morsheds = await catalog.getMorsheds();
      final id = effectiveMorshedId(
          selectedId: await catalog.getSelectedMorshedId(), morsheds: morsheds);
      final name = morsheds.where((m) => m.id == id).map((m) => m.name);
      if (mounted && name.isNotEmpty) setState(() => _morshedName = name.first);
    } catch (e) {
      // Only a label: playback resolves the recording on its own.
      AppLogger.w('Could not load the morshed name', error: e);
    }
  }

  SessionPlayerCubit _createPlayer() => SessionPlayerCubit(
        trainingSession: _session,
        mode: widget.mode,
        audioPlayerService: getIt<AudioPlayerService>(),
        downloadRepository: getIt<DownloadRepository>(),
        sessionRepository: getIt<TrainingSessionRepository>(),
        audioCatalogRepository: getIt<AudioCatalogRepository>(),
        learntMovementsRepository: getIt<LearntMovementsRepository>(),
        notificationService: getIt<PlayerNotificationService>(),
        repLogging: widget.repLogging,
        usage: context.usage,
        openSession: getIt.isRegistered<OpenSessionStore>()
            ? getIt<OpenSessionStore>()
            : null,
      );

  /// Downloads this session's missing media (download dialog), then reloads
  /// the player so it plays the local files.
  Future<void> _download(BuildContext context) async {
    final done = await showMediaDownloadDialog(
      context,
      target: SessionDownloadTarget(_session.id),
      title: _session.title,
      message: 'Are you ready to download all the data of this training '
          'session?',
    );
    if (done && mounted) await _cubit.loadTracks();
  }

  @override
  void dispose() {
    unawaited(_keepScreenOn(false));
    _progress.close();
    _cubit.close(); // close() calls audioService.dispose() which stops playback
    super.dispose();
  }

  /// Learning Mode's forced pre-track gate. Awaits the prompt's result and
  /// only starts the track once the dialog has actually finished closing —
  /// deliberately not firing play before/alongside the pop, which raced the
  /// engine against the dialog's own dismissal on-device.
  Future<void> _promptLearningMode(
      BuildContext context, int index, Movement movement) async {
    final move = await _learningMove(index, movement);
    if (!context.mounted) return;
    final shouldStart = await showLearningCard(context, move,
        actionLabel: 'Go', hint: learnFirstHint);
    if (shouldStart && mounted) {
      unawaited(_cubit.startCurrentTrack());
    }
  }

  /// "How to": the current move's learning card. Pauses first (an
  /// explicit pause, never a toggle — opening it must always stop playback)
  /// and leaves the session paused when it closes.
  Future<void> _openHowTo(BuildContext context, int index) async {
    final movement = _cubit.movementAt(index);
    if (movement == null) return;
    context.usage
      ..track(PlayerHowToOpened(index: index, movementId: movement.id))
      ..track(
          LearningCardOpened(movementId: movement.id, from: CardSource.player));
    _cubit.pause();
    final move = await _learningMove(index, movement);
    if (!context.mounted) return;
    await showLearningCard(context, move, hint: learnFirstHint);
  }

  /// The learning card for track [index]: the track's already-resolved
  /// still and follow-along video, and the move's learning video where it
  /// can play.
  Future<LearningMove> _learningMove(int index, Movement movement) async {
    final track = _cubit.state.tracks[index];
    final learningVideo = await ResolveLearningVideo(
        getIt<DownloadRepository>())(movement.videoUrl, useRemoteMedia: kIsWeb);
    return LearningMove.fromMovement(
      movement,
      media: track.media,
      learningVideoSrc: learningVideo,
      followAlongReady: track.videoReady,
      target: _cubit.isCounted(index) ? track.effectiveRepetitions : null,
    );
  }

  /// The Rep log for the counted move just played. Leaving it with Back
  /// counts as "Skip logging", so the session never stays stuck paused.
  Future<void> _showRepLog(
      BuildContext context, PlayerLoggingReps state) async {
    final move = state.tracks[state.playingIndex];
    final reps = await Navigator.push<int>(
      context,
      MaterialPageRoute(
        settings: AppRoutes.settings(AppRoutes.repLog),
        builder: (routeContext) => RepLogPage(
          moveName: move.displayName,
          moveNumber: state.playingIndex + 1,
          moveCount: state.tracks.length,
          target: state.target,
          counted: state.counted,
          onSave: (reps) => Navigator.pop(routeContext, reps),
          onSkip: () => Navigator.pop(routeContext),
        ),
      ),
    );
    if (!mounted) return;
    if (reps == null) {
      _cubit.skipRepLog();
    } else {
      _cubit.logReps(reps);
    }
  }

  /// This run's items, with the reps of the counted ones confirmed. Leaving
  /// that screen unconfirmed keeps what the player counted.
  Future<List<PlayedItem>> _confirmedItems(BuildContext context) async {
    final items = _cubit.playedItems;
    final toConfirm = [
      for (final i in items)
        if (i.needsConfirming) i
    ];
    if (toConfirm.isEmpty) return items;
    final reps = await Navigator.push<List<int>>(
      context,
      MaterialPageRoute(
        settings: AppRoutes.settings(AppRoutes.confirmReps),
        builder: (routeContext) => ConfirmRepsPage(
          items: toConfirm,
          onSave: (reps) => Navigator.pop(routeContext, reps),
        ),
      ),
    );
    if (reps == null) return items;
    final byIndex = {
      for (final (n, item) in toConfirm.indexed) item.index: reps[n]
    };
    return [for (final i in items) i.withDone(byIndex[i.index] ?? i.done)];
  }

  /// Keeps what was done, which moves the skills and the Path, and returns
  /// where that leaves the skills. [completedAt] is null when the session
  /// was left in the middle.
  Future<List<SkillProgress>> _save(
      BuildContext context, List<PlayedItem> items,
      {DateTime? completedAt}) async {
    final startedAt = _cubit.startedAt;
    // Zoorkhaneh mode has no items to keep.
    if (items.isEmpty || startedAt == null) return const [];
    if (!getIt.isRegistered<PerformedSessionRepository>()) {
      AppLogger.e('Could not save the session',
          error: StateError('PerformedSessionRepository is not registered'));
      return const [];
    }
    try {
      final skills = await SavePerformedSession(
        sessions: getIt<TrainingSessionRepository>(),
        performed: getIt<PerformedSessionRepository>(),
      )(SavePerformedSession.sessionOf(
        session: _session,
        items: items,
        startedAt: startedAt,
        completedAt: completedAt,
        pathNodeId: widget.pathNodeId,
      ));
      if (ReleaseFeatures.path && getIt.isRegistered<PathCubit>()) {
        unawaited(getIt<PathCubit>().reloadProgress());
      }
      return skills;
    } catch (e, st) {
      AppLogger.e('Could not save the session', error: e, stackTrace: st);
      if (context.mounted) {
        showUsageSnackBar(context, "Couldn't save your reps.",
            key: 'reps_save_failed');
      }
      return const [];
    }
  }

  /// Back, in the middle of the session: the drawer and full screen close
  /// first; then, if something was done, the person decides whether it is
  /// kept.
  Future<void> _onBack() async {
    final scaffold = _scaffoldKey.currentState;
    if (scaffold != null && scaffold.isEndDrawerOpen) {
      scaffold.closeEndDrawer();
      return;
    }
    if (_isFullscreen(_cubit.state)) {
      setState(() => _fullscreen = false);
      return;
    }
    if (_leaving) return;
    if (!_cubit.hasUnsavedWork) {
      Navigator.pop(context);
      return;
    }
    _leaving = true;
    final wasPlaying = _cubit.state.isPlaying;
    _cubit.pause();
    final save = await _asksToSave();
    if (!mounted) return;
    if (save == null) {
      _leaving = false;
      if (_learnEndedMeanwhile) {
        _learnEndedMeanwhile = false;
        unawaited(_cubit.finishLearning(skipped: false));
      } else if (wasPlaying) {
        unawaited(_cubit.play());
      }
      return;
    }
    if (save) {
      final items = await _confirmedItems(context);
      if (!mounted) return;
      await _save(context, items);
      if (!mounted) return;
    }
    Navigator.pop(context);
  }

  /// Null when the person wants to go on training.
  Future<bool?> _asksToSave() => showDialog<bool>(
        context: context,
        routeSettings: AppRoutes.settings(AppRoutes.leaveSessionQuestion),
        builder: (dialogContext) => AlertDialog(
          title: const Text('Save what you did?'),
          content: const Text('You are leaving before the end. It won\'t count '
              'as a finished session.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text("Don't save")),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Save')),
          ],
        ),
      );

  /// Records this play-through in local history — always, so the calendar
  /// and the shamseh count every completed session — with the confirmed reps, then replaces the player with the Complete screen (tile N
  /// lands in the shamseh).
  Future<void> _handleSessionFinished(BuildContext context) async {
    final completedAt = DateTime.now();
    final items = await _confirmedItems(context);
    if (!mounted || !context.mounted) return;
    final skills = await _save(context, items, completedAt: completedAt);
    if (!mounted || !context.mounted) return;
    final logged = {
      ..._cubit.loggedReps,
      for (final i in items)
        if (i.needsConfirming) i.index: i.done,
    };
    final tracks = _cubit.state.tracks;
    final historyRepo = getIt<TrainingHistoryRepository>();
    final int tileNumber;
    try {
      await historyRepo.recordCompletion(
        SessionCompletionRecord(
          id: '${_session.id}-${completedAt.millisecondsSinceEpoch}',
          sessionId: _session.id,
          sessionTitle: _session.title,
          completedAt: completedAt,
          movementCounts: countLoggedMovements(_cubit.itemDetails, logged),
        ),
      );
      tileNumber = (await historyRepo.getAllCompletions()).length;
    } catch (e, st) {
      AppLogger.e('Could not record the finished session',
          error: e, stackTrace: st);
      if (!mounted || !context.mounted) return;
      showUsageSnackBar(context, "Couldn't save this session to your history.",
          key: 'history_save_failed');
      return;
    }
    // Home and Progress read the shared history cubit.
    if (getIt.isRegistered<TrainingHistoryCubit>()) {
      unawaited(getIt<TrainingHistoryCubit>().load());
    }
    if (!mounted || !context.mounted) return;
    final loggedIndexes = logged.keys.toList()..sort();
    unawaited(Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        settings: AppRoutes.settings(AppRoutes.complete),
        builder: (completeContext) => CompletePage(
          tileNumber: tileNumber,
          skills: skills,
          loggedReps: [
            for (final i in loggedIndexes)
              if (i < tracks.length) (tracks[i].displayName, logged[i]!)
          ],
          // Back to the app's first screen (the tab shell), past the
          // session preview and any list it was opened from.
          onReturnHome: () =>
              Navigator.popUntil(completeContext, (route) => route.isFirst),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_onBack());
      },
      child: _page(),
    );
  }

  Widget _page() {
    return MultiBlocProvider(
      providers: [
        BlocProvider.value(value: _cubit),
        BlocProvider.value(value: _progress),
      ],
      // The move list depends on which move plays and on full screen; the
      // player below rebuilds on its own.
      child: BlocBuilder<SessionPlayerCubit, SessionPlayerState>(
        bloc: _cubit,
        buildWhen: (prev, cur) =>
            prev.runtimeType != cur.runtimeType ||
            prev.playingIndex != cur.playingIndex ||
            prev.tracks != cur.tracks,
        builder: (context, state) {
          final listsMoves =
              (state is PlayerReady || state is PlayerLearning) &&
                  state.tracks.isNotEmpty &&
                  !(_fullscreen && _showsVideo(state.currentTrack));
          return Scaffold(
            key: _scaffoldKey,
            // The player is a lajvard scene, the same in both themes.
            backgroundColor: KashiPalette.lajvard900,
            // Swipe left from the right edge (or the edge arrow): every
            // move, to jump straight to one. Not in full screen.
            endDrawer: listsMoves
                ? MoveListDrawer(
                    moves: _moveEntries(state),
                    onSelect: _cubit.setIndexAndPlay)
                : null,
            drawerEdgeDragWidth: _moveListEdgeWidth,
            body: Stack(fit: StackFit.expand, children: [
              _player(),
              if (listsMoves)
                const Positioned(
                    right: 0, top: 0, bottom: 0, child: _MoveListTab()),
            ]),
          );
        },
      ),
    );
  }

  /// The right-edge strip a swipe left starts from to open the move list.
  static const double _moveListEdgeWidth = 32;

  /// The move list's rows, from the session's moves.
  List<MoveListEntry> _moveEntries(SessionPlayerState state) => [
        for (final (i, track) in state.tracks.indexed)
          MoveListEntry(
            name: track.title,
            nameFa: _cubit.movementAt(i)?.titleFa,
            reps: _cubit.itemDetails[i].item.isLearn
                ? null
                : track.effectiveRepetitions,
            imageSrc: track.media.type == 'photo'
                ? track.media.src
                : track.media.poster,
            isCurrent: i == state.playingIndex,
            isDone: i < state.playingIndex,
          ),
      ];

  Widget _player() {
    return BlocConsumer<SessionPlayerCubit, SessionPlayerState>(
      listenWhen: (prev, cur) =>
          prev.playingIndex != cur.playingIndex ||
          (prev.tracks.isEmpty && cur.tracks.isNotEmpty) ||
          (prev is! PlayerFinished && cur is PlayerFinished) ||
          (prev is! PlayerLoggingReps && cur is PlayerLoggingReps),
      listener: (context, state) {
        if (state is PlayerLoggingReps) {
          unawaited(_showRepLog(context, state));
          return;
        }
        if (state is PlayerFinished) {
          unawaited(_handleSessionFinished(context));
        }
        if (state.tracks.isNotEmpty &&
            state is! PlayerFinished &&
            _cubit.shouldPromptLearningMode) {
          final movement = _cubit.movementAt(state.playingIndex);
          if (movement != null) {
            unawaited(
                _promptLearningMode(context, state.playingIndex, movement));
          }
        }
        // Precache each image URL at most once per player session.
        // Previously this looped all tracks on every index change, causing
        // repeated Supabase egress when the in-memory cache was full.
        for (final track in state.tracks) {
          final src = track.media.src;
          if (track.media.type == 'photo' &&
              src != null &&
              src.isNotEmpty &&
              !src.startsWith('/') &&
              _precachedUrls.add(src)) {
            precacheImage(ExerciseImageProvider(src), context,
                onError: (_, __) {});
          }
        }
      },
      builder: (context, state) {
        if (state is PlayerLoading) {
          return const Center(
              child: CircularProgressIndicator(color: _Scene.accent));
        }
        if (state is PlayerNeedsDownload) {
          return _NeedsDownload(
            topBar: _TopBar(
              state: state,
              morshedName: _morshedName,
              onSelectMove: null,
            ),
            onDownload: () => _download(context),
          );
        }
        if (state is PlayerFailed && state.tracks.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(state.message,
                  textAlign: TextAlign.center,
                  style: KashiTextStyles.body.copyWith(color: _Scene.text)),
            ),
          );
        }
        if (state is PlayerLearning) {
          return LearnView(
            topBar: _TopBar(
              state: state,
              morshedName: null,
              onSelectMove: _cubit.setIndexAndPlay,
            ),
            movement: _cubit.movementAt(state.playingIndex)!,
            video: state.video,
            maxVideoHeight: MediaQuery.sizeOf(context).height * .5,
            onDone: ({required skipped}) {
              // The next move must not start under the leave question.
              if (_leaving) {
                _learnEndedMeanwhile = true;
                return;
              }
              unawaited(_cubit.finishLearning(skipped: skipped));
            },
          );
        }
        final index = state.playingIndex;
        final movement = _cubit.movementAt(index);
        final layout = KashiLayout.of(context);
        final hasVideo = _showsVideo(state.currentTrack);
        final fullscreen = _fullscreen && hasVideo;
        final stage = _Stage(
          key: _stageKey,
          state: state,
          cubit: _cubit,
          fullscreen: fullscreen,
          onToggleFullscreen: hasVideo ? _toggleFullscreen : null,
        );
        if (fullscreen) {
          return FullscreenScope(
            key: const ValueKey('player-fullscreen'),
            child: Center(child: stage),
          );
        }
        return _KashiPlayerView(
          topBar: _TopBar(
            state: state,
            morshedName: _morshedName,
            onSelectMove: _cubit.setIndexAndPlay,
          ),
          stage: stage,
          title: _MoveTitle(
            name: state.currentTrack?.title ?? '',
            nameFa: movement?.titleFa,
            onHowTo: movement == null ? null : () => _openHowTo(context, index),
            fontSize: switch (layout) {
              KashiLayout.phone => 24,
              KashiLayout.tablet => 30,
              KashiLayout.web => 36,
            },
          ),
          cues: movement?.cues ?? const [],
          counter: TapProbe(
              id: TapProbeIds.playerRepCounter,
              child: _Counter(
                counted: _cubit.isCounted(index),
                confirmsAfter: _cubit.logsReps(index),
                target: state.currentTrack?.effectiveRepetitions ?? 0,
                loopsForever: widget.mode == PlayerMode.zoorkhaneh,
                size: switch (layout) {
                  KashiLayout.phone => RepStar.phoneSize,
                  KashiLayout.tablet => 260,
                  KashiLayout.web => 300,
                },
              )),
          transport:
              _Transport(state: state, cubit: _cubit, stacked: layout.isTablet),
          layout: layout,
        );
      },
    );
  }
}

/// The slim arrow on the player's right edge that opens the move list.
class _MoveListTab extends StatelessWidget {
  const _MoveListTab();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Tooltip(
        message: 'All moves',
        child: InkWell(
          onTap: () => Scaffold.of(context).openEndDrawer(),
          child: const SizedBox(
            width: 28,
            height: 72,
            child: Align(
              alignment: Alignment.centerRight,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Color(0x662A3A78)),
                child: SizedBox(
                  width: 18,
                  height: 56,
                  child:
                      Icon(Icons.chevron_left, size: 18, color: _Scene.muted),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Media stage (232px)
// ─────────────────────────────────────────────────────────────────────────────
/// Largest share of the window height the media stage may take.
const double _maxStageHeightFraction = 0.42;

/// Height the player column needs for everything except the stage and the
/// track list (app bar, rep counter, progress block, paddings). Very short
/// windows (phones in landscape) get a smaller stage instead of overflowing.
const double _fixedControlsHeight = 240;

/// In the web layout the controls sit beside the stage, so the video may
/// take most of the height (about 520px of 900 in the design); only the top
/// bar, the move's name and its cues stay under or above it.
const double _wideStageHeightFraction = 0.6;
const double _wideFixedHeight = 230;

/// The stage's height cap for a window of [windowHeight]; [wide] for the
/// web layout.
double maxStageHeight(double windowHeight, {bool wide = false}) => math.max(
      0,
      wide
          ? math.min(windowHeight * _wideStageHeightFraction,
              windowHeight - _wideFixedHeight)
          : math.min(windowHeight * _maxStageHeightFraction,
              windowHeight - _fixedControlsHeight),
    );

/// Whether [track]'s video can play now (the queue decides local-vs-remote
/// readiness: BuildPlaybackQueue / ResolveMoveMedia).
bool _showsVideo(TrainingItemWithAudio? track) =>
    track != null &&
    track.media.type == 'video' &&
    track.media.src != null &&
    track.media.src!.isNotEmpty &&
    track.videoReady;

class _Stage extends StatefulWidget {
  const _Stage({
    super.key,
    required this.state,
    required this.cubit,
    this.fullscreen = false,
    this.onToggleFullscreen,
  });
  final SessionPlayerState state;
  final SessionPlayerCubit cubit;

  /// Fills the screen: no height cap and no frame.
  final bool fullscreen;

  /// Shows the ⛶ / ✕ button; null while the move has no video.
  final VoidCallback? onToggleFullscreen;

  @override
  State<_Stage> createState() => _StageState();
}

class _StageState extends State<_Stage> {
  /// Tapping the video shows its progress bar for a while; play/pause is
  /// the transport's job.
  bool _showProgress = false;
  Timer? _hideProgress;

  static const _progressVisibleFor = Duration(seconds: 3);

  void _toggleProgress() {
    context.usage.track(PlayerProgressToggled(visible: !_showProgress));
    if (_showProgress) {
      _hideProgress?.cancel();
      setState(() => _showProgress = false);
    } else {
      setState(() => _showProgress = true);
      _scheduleHide();
    }
  }

  void _scheduleHide() {
    _hideProgress?.cancel();
    _hideProgress = Timer(_progressVisibleFor, () {
      if (mounted) setState(() => _showProgress = false);
    });
  }

  /// The video's own pause/play button; while playing, the controls then
  /// hide again after a while.
  void _togglePlay() {
    widget.cubit.togglePlay();
    setState(() => _showProgress = true);
    _scheduleHide();
  }

  void _seek(Duration position) {
    unawaited(widget.cubit.seekTo(position));
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideProgress?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final cubit = widget.cubit;
    final track = state.currentTrack;
    final controlsVisible = _showProgress || !state.isPlaying;
    final hasPhoto = track != null &&
        track.media.type == 'photo' &&
        track.media.src != null &&
        track.media.src!.isNotEmpty;
    final hasVideo = _showsVideo(track);
    // Not-yet-cached video (or any video, as a first-frame placeholder)
    // falls back to its poster image, same rendering path as a photo.
    final hasVideoPoster = track != null &&
        track.media.type == 'video' &&
        !hasVideo &&
        track.media.poster != null &&
        track.media.poster!.isNotEmpty;

    return Semantics(
      button: true,
      label: 'Show progress',
      child: GestureDetector(
        onTap: _toggleProgress,
        child: ConstrainedBox(
          // In wide, short windows (desktop, landscape) a full-width 16:9
          // stage is taller than the screen can spare; cap its height (see
          // maxStageHeight) and AspectRatio narrows it instead.
          constraints: BoxConstraints(
              maxHeight: widget.fullscreen
                  ? double.infinity
                  : maxStageHeight(MediaQuery.sizeOf(context).height,
                      wide: KashiLayout.of(context).isWide)),
          // The exercise videos' own 16:9, so a fitHeight-scaled 1280x720
          // track fills the box exactly with no side cropping.
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              decoration: const BoxDecoration(color: KashiPalette.lajvard700),
              // An inset 2px lajvard frame drawn over the media, so it never
              // shifts the video's layout.
              // Kept in full screen too (transparent): dropping it would
              // change the tree and rebuild the synced video.
              foregroundDecoration: BoxDecoration(
                  border: Border.all(
                      color: widget.fullscreen
                          ? Colors.transparent
                          : KashiPalette.lajvard500,
                      width: 2)),
              clipBehavior: Clip.hardEdge,
              child: Stack(fit: StackFit.expand, children: [
                if (hasVideo && track != null)
                  _ExerciseVideo(
                    // One video widget (and follower) per move, even when
                    // two moves in a row share the same clip.
                    key: ValueKey('${track.id}|${track.media.src}'),
                    timeline: cubit.timeline,
                    path: track.media.src!,
                    posterSrc: track.media.poster,
                    isPlaying: state.isPlaying,
                  )
                else if (hasPhoto || hasVideoPoster)
                  buildMediaImage(
                      (hasPhoto ? track.media.src : track.media.poster)!)
                else
                  // No video or photo for this move yet.
                  const MovePlaceholder(),
                // Controls: a tap on the video shows them for a while;
                // while paused they stay up.
                if (controlsVisible)
                  ColoredBox(
                    color: const Color(0x660B1638),
                    child: Center(
                      child: Semantics(
                        button: true,
                        label: state.isPlaying ? 'Pause video' : 'Play video',
                        child: Material(
                          color: const Color(0x990B1638),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: _togglePlay,
                            child: SizedBox.square(
                              dimension: 56,
                              child: Icon(
                                  state.isPlaying
                                      ? Icons.pause
                                      : Icons.play_arrow,
                                  size: 32,
                                  color: Colors.white),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                // The morshed's wave while playing; tap it to mute. Muted,
                // it stays visible (red, struck through) even when paused.
                if (controlsVisible)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x000B1638), Color(0xCC0B1638)],
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 16, 14, 6),
                        // Its own builder: position readings rebuild only
                        // the bar, never the stage with the video in it.
                        child: BlocBuilder<MoveProgressCubit, MoveProgress>(
                          buildWhen: (a, b) =>
                              a.position.inSeconds != b.position.inSeconds ||
                              a.length != b.length,
                          builder: (context, progress) => VideoScrubBar(
                            position: progress.position,
                            duration: progress.length,
                            onSeek: _seek,
                          ),
                        ),
                      ),
                    ),
                  ),
                // The video waits at frame 0 for the morshed's beat.
                if (hasVideo) _GetReady(timeline: cubit.timeline),
                if (state.isPlaying || state.isMuted)
                  PositionedDirectional(
                    start: 10,
                    // Moves up out of the progress bar's way.
                    top: controlsVisible ? 10 : null,
                    bottom: controlsVisible ? null : 10,
                    child: _AudioWave(
                      muted: state.isMuted,
                      animate: state.isPlaying && !state.isMuted,
                      onTap: cubit.toggleMute,
                    ),
                  ),
                if (widget.onToggleFullscreen case final toggle?)
                  PositionedDirectional(
                    end: 10,
                    top: 10,
                    child: FullscreenToggleButton(
                        fullscreen: widget.fullscreen, onPressed: toggle),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Get ready" over the video while it waits more than a second at frame 0
/// for the audio's main beat (see [showsGetReady]). Its own builder, so
/// audio-speed progress rebuilds only this label, and only when it flips.
class _GetReady extends StatelessWidget {
  const _GetReady({required this.timeline});

  final MoveTimeline timeline;

  bool _shows(MoveProgress progress) => showsGetReady(
        moveMs: progress.position.inMilliseconds,
        offsetMs: timeline.clipAt(progress.clipIndex)?.videoOffsetMs,
      );

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MoveProgressCubit, MoveProgress>(
      buildWhen: (a, b) => _shows(a) != _shows(b),
      builder: (context, progress) => !_shows(progress)
          ? const SizedBox.shrink()
          : Align(
              alignment: const Alignment(0, -0.6),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: const BoxDecoration(color: Color(0xCC0B1638)),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    child: Text('Get ready',
                        style: KashiTextStyles.ui.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: KashiPalette.yellow400)),
                  ),
                ),
              ),
            ),
    );
  }
}

// fitHeight: image always fills the stage height; on wide containers the
// sides are left transparent so the Persian pattern shows through instead
// of cropping/zooming the image to fill the full width. ExerciseImageProvider
// owns the local-vs-remote decision and applies the Supabase size transform
// for remote URLs. Shared by _Stage (photo / video-poster fallback) and
// _ExerciseVideoState (poster shown while its own controller isn't ready
// yet) so both render the exact same poster with no visual seam between them.
Widget buildMediaImage(String src) {
  return Image(
      image: ExerciseImageProvider(src),
      fit: BoxFit.fitHeight,
      alignment: Alignment.center,
      errorBuilder: (_, __, ___) => const SizedBox.shrink());
}

// ─────────────────────────────────────────────────────────────────────────────
// Movement demonstration video — muted, looping, local-file only. It follows
// the move's audio through a VideoFollower (alignment on start, seek and
// loop; play/pause from the session); this widget only owns the controller
// and renders it, so it never exposes its own transport controls.
// ─────────────────────────────────────────────────────────────────────────────
class _ExerciseVideo extends StatefulWidget {
  const _ExerciseVideo({
    super.key,
    required this.timeline,
    required this.path,
    required this.isPlaying,
    this.posterSrc,
  });
  final MoveTimeline timeline;
  final String path;
  final bool isPlaying;

  /// Shown (via buildMediaImage) in place of this widget's own content for
  /// as long as its controller isn't ready yet — the same poster _Stage
  /// would otherwise be showing one layer up, so mounting hands off from
  /// poster to live video with no blank/static frame in between.
  final String? posterSrc;

  @override
  State<_ExerciseVideo> createState() => _ExerciseVideoState();
}

class _ExerciseVideoState extends State<_ExerciseVideo> {
  late final VideoPlayerController _controller;
  late final VideoFollower _follower;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _follower = VideoFollower(timeline: widget.timeline)
      ..setPlaying(widget.isPlaying);
    // dart:io's File doesn't exist on web — video_player_web only supports
    // networkUrl()/asset(). widget.path is the remote R2 URL there (the
    // player never resolves a local cache path on web), so this streams
    // directly rather than downloading first, matching normal browser
    // video behavior.
    //
    // mixWithOthers: true — this video is muted (setVolume(0) below), but on
    // Android that alone doesn't stop ExoPlayer from requesting/holding audio
    // focus (see video_player_android's VideoPlayer.java: it calls
    // exoPlayer.setAudioAttributes(attrs, handleAudioFocus) where
    // handleAudioFocus defaults to true). A silent video was found ducking
    // the real exercise audio on Android as a result — muting output and
    // holding focus are separate concerns in ExoPlayer.
    final options = VideoPlayerOptions(mixWithOthers: true);
    _controller = kIsWeb
        ? VideoPlayerController.networkUrl(Uri.parse(widget.path),
            videoPlayerOptions: options)
        : VideoPlayerController.file(File(widget.path),
            videoPlayerOptions: options);
    _controller
      ..setLooping(true)
      ..setVolume(0)
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() => _ready = true);
        // Aligns to wherever the audio is by now, then follows it.
        _follower.attach(_ControllerVideo(_controller));
      }).catchError((_) {
        // Corrupt/unreadable local file — fail silently, same as a broken
        // image falls back to errorBuilder rather than crashing the stage.
      });
  }

  @override
  void didUpdateWidget(covariant _ExerciseVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) {
      _follower.setPlaying(widget.isPlaying);
    }
  }

  @override
  void dispose() {
    _follower.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready || !_controller.value.isInitialized) {
      // Keep showing the same poster _Stage would otherwise render one
      // layer up, instead of leaving the stage blank/static (the only
      // thing behind it, PersianPattern, doesn't animate).
      final poster = widget.posterSrc;
      return (poster != null && poster.isNotEmpty)
          ? buildMediaImage(poster)
          : const SizedBox.shrink();
    }
    // Same fitHeight strategy as photos: fills the stage height, centered,
    // leaving transparent sides where the Persian pattern shows through.
    final size = _controller.value.size;
    return FittedBox(
      fit: BoxFit.fitHeight,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: PassiveVideo(_controller),
      ),
    );
  }
}

/// [FollowedVideo] backed by a video_player controller.
class _ControllerVideo implements FollowedVideo {
  _ControllerVideo(this._controller);
  final VideoPlayerController _controller;

  @override
  Duration get duration => _controller.value.duration;
  @override
  bool get isPlaying => _controller.value.isPlaying;
  @override
  Future<Duration> position() async =>
      await _controller.position ?? _controller.value.position;
  @override
  Future<void> play() => _controller.play();
  @override
  Future<void> pause() => _controller.pause();
  @override
  Future<void> seekTo(Duration position) => _controller.seekTo(position);
}

// ─────────────────────────────────────────────────────────────────────────────
// Kashi player view
// ─────────────────────────────────────────────────────────────────────────────

/// Text tints on the lajvard scene (the design's pale tints; merging them
/// into one is an open design item).
abstract final class _Scene {
  static const text = Color(0xFFF4EFE4);
  static const muted = Color(0xFF9AA6D2);
  static const chip = Color(0xFFC4CCE6);
  static const cue = Color(0xFFDDE3F2);
  static const accent = KashiPalette.aqua300;
}

/// The player's layout, per [KashiLayout]:
/// - phone: progress and move count on top, the video, then the move's name,
///   cues and star (scrolling on short screens), with the transport pinned
///   at the bottom;
/// - tablet: the same, with the star and the transport side by side;
/// - web: the video with the name and cues (in a row) on the left, the star
///   and the transport on the right.
class _KashiPlayerView extends StatelessWidget {
  const _KashiPlayerView({
    required this.topBar,
    required this.stage,
    required this.title,
    required this.cues,
    required this.counter,
    required this.transport,
    required this.layout,
  });

  final Widget topBar;
  final Widget stage;
  final Widget title;
  final List<String> cues;
  final Widget counter;
  final Widget transport;
  final KashiLayout layout;

  static const _phoneMaxWidth = 520.0;
  static const _tabletMaxWidth = 900.0;
  static const _webMaxWidth = 1600.0;

  /// The web layout's right column (star and transport).
  static const _webControlsWidth = 380.0;

  @override
  Widget build(BuildContext context) {
    final (maxWidth, padding) = switch (layout) {
      KashiLayout.phone => (
          _phoneMaxWidth,
          const EdgeInsets.fromLTRB(20, 10, 20, 16)
        ),
      KashiLayout.tablet => (
          _tabletMaxWidth,
          const EdgeInsets.fromLTRB(32, 24, 32, 24)
        ),
      KashiLayout.web => (
          _webMaxWidth,
          const EdgeInsets.fromLTRB(48, 24, 48, 32)
        ),
    };
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(
            padding: padding,
            child: Column(children: [
              topBar,
              SizedBox(height: layout.isPhone ? 8 : 16),
              Expanded(
                child: switch (layout) {
                  KashiLayout.phone => _phone(),
                  KashiLayout.tablet => _tablet(),
                  KashiLayout.web => _web(),
                },
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _phone() => Column(children: [
        Center(child: stage),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 12),
            child: Column(children: [
              title,
              if (cues.isNotEmpty) ...[
                const SizedBox(height: 8),
                TapProbe(id: TapProbeIds.playerCues, child: _Cues(cues: cues)),
              ],
              const SizedBox(height: 10),
              counter,
            ]),
          ),
        ),
        const SizedBox(height: 8),
        transport,
      ]);

  Widget _tablet() => Column(children: [
        Center(child: stage),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 16),
            child: Column(children: [
              title,
              if (cues.isNotEmpty) ...[
                const SizedBox(height: 8),
                TapProbe(id: TapProbeIds.playerCues, child: _Cues(cues: cues)),
              ],
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  counter,
                  const SizedBox(width: 48),
                  transport,
                ],
              ),
            ]),
          ),
        ),
      ]);

  Widget _web() => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(alignment: Alignment.topLeft, child: stage),
                  const SizedBox(height: 20),
                  title,
                  if (cues.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    TapProbe(
                        id: TapProbeIds.playerCues,
                        child: _Cues(cues: cues, inRow: true)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 40),
          SizedBox(
            width: _webControlsWidth,
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [counter, const SizedBox(height: 32), transport],
                ),
              ),
            ),
          ),
        ],
      );
}

/// Segments, "✕ Move n of N" and the morshed.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.state,
    required this.morshedName,
    required this.onSelectMove,
  });

  final SessionPlayerState state;
  final String? morshedName;
  final ValueChanged<int>? onSelectMove;

  @override
  Widget build(BuildContext context) {
    final count = state.tracks.length;
    final labelStyle = KashiTextStyles.ui.copyWith(fontSize: 12);
    return Column(children: [
      if (count > 0)
        SegmentProgress(
            count: count, current: state.playingIndex, onSelect: onSelectMove),
      Row(children: [
        Tooltip(
          message: 'Close player',
          child: InkWell(
            onTap: () => popWithAppBarBack(context),
            child: SizedBox(
              height: 44,
              child: Row(children: [
                const Icon(Icons.close, size: 16, color: _Scene.muted),
                const SizedBox(width: 4),
                Text(
                    count == 0
                        ? 'Close'
                        : 'Move ${state.playingIndex + 1} of $count',
                    style: labelStyle.copyWith(color: _Scene.muted)),
              ]),
            ),
          ),
        ),
        const Spacer(),
        if (morshedName != null)
          const Icon(Icons.music_note, size: 14, color: _Scene.accent),
        if (morshedName != null)
          Flexible(
            child: Text(' $morshedName',
                overflow: TextOverflow.ellipsis,
                style: labelStyle.copyWith(color: _Scene.accent)),
          ),
      ]),
    ]);
  }
}

/// The move's name, its Farsi name, and "ⓘ How to".
class _MoveTitle extends StatelessWidget {
  const _MoveTitle(
      {required this.name, this.nameFa, this.onHowTo, this.fontSize = 24});

  final String name;
  final String? nameFa;
  final VoidCallback? onHowTo;

  /// 24 on phones; the design's tablet and web headings are larger.
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    // The names take the free space (ellipsizing a long name), which pushes
    // How to to the end of the row.
    return Row(children: [
      Expanded(
        child: Row(children: [
          Flexible(
            child: Text(name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: KashiTextStyles.heading
                    .copyWith(fontSize: fontSize, color: _Scene.text)),
          ),
          if (nameFa != null && nameFa!.isNotEmpty) ...[
            const SizedBox(width: 10),
            Text(nameFa!,
                textDirection: TextDirection.rtl,
                style: KashiTextStyles.farsi.copyWith(
                    fontSize: fontSize * .7, color: KashiPalette.yellow400)),
          ],
        ]),
      ),
      if (onHowTo != null)
        Tooltip(
          message: 'How to',
          child: InkWell(
            onTap: onHowTo,
            child: Padding(
              // 44px hit target around the 32px outlined chip.
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                    border:
                        Border.all(color: KashiPalette.lajvard500, width: 1.5)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.info_outline, size: 14, color: _Scene.chip),
                  const SizedBox(width: 6),
                  Text('How to',
                      style: KashiTextStyles.ui.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _Scene.chip)),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// The move's "pay attention to" points: one under another, or side by
/// side ([inRow], the web layout).
class _Cues extends StatelessWidget {
  const _Cues({required this.cues, this.inRow = false});

  final List<String> cues;
  final bool inRow;

  @override
  Widget build(BuildContext context) {
    if (inRow) {
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, cue) in cues.indexed) ...[
          if (i > 0) const SizedBox(width: 24),
          Expanded(child: _cue(cue, fontSize: 14.5)),
        ],
      ]);
    }
    return Column(children: [
      for (final cue in cues)
        Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: _cue(cue),
        ),
    ]);
  }

  Widget _cue(String cue, {double fontSize = 13}) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: SizedBox.square(
              dimension: 6, child: ColoredBox(color: KashiPalette.yellow400)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(cue,
              style: KashiTextStyles.body.copyWith(
                  fontSize: fontSize, height: 1.4, color: _Scene.cue)),
        ),
      ]);
}

/// The star and the line under it. Follows the move's progress, but
/// rebuilds only on a new rep or a new second, not at audio speed.
class _Counter extends StatelessWidget {
  const _Counter({
    required this.counted,
    required this.confirmsAfter,
    required this.target,
    required this.loopsForever,
    this.size = RepStar.phoneSize,
  });

  final bool counted;

  /// The Rep log follows this move, where the user confirms the count.
  final bool confirmsAfter;
  final int target;
  final bool loopsForever;
  final double size;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<MoveProgressCubit, MoveProgress>(
      // A haptic tick on every new rep the morshed counts.
      listenWhen: (prev, cur) => prev.rep != cur.rep,
      listener: (_, __) => HapticFeedback.selectionClick(),
      buildWhen: (prev, cur) =>
          prev.rep != cur.rep ||
          prev.isKnown != cur.isKnown ||
          prev.length != cur.length ||
          prev.position.inSeconds != cur.position.inSeconds,
      builder: (context, progress) => Column(children: [
        RepStar(
          counted: counted,
          target: target,
          progress: progress,
          loopsForever: loopsForever,
          size: size,
        ),
        const SizedBox(height: 4),
        Text(
            confirmsAfter
                ? 'The morshed counts; you confirm after'
                : 'Follow the morshed’s count',
            textAlign: TextAlign.center,
            style: KashiTextStyles.body
                .copyWith(fontSize: 12.5, color: _Scene.muted)),
      ]),
    );
  }
}

/// ‹ · play/pause · › — circles, left-to-right even in Farsi.
class _Transport extends StatelessWidget {
  const _Transport(
      {required this.state, required this.cubit, this.stacked = false});
  final SessionPlayerState state;
  final SessionPlayerCubit cubit;

  /// Play/pause above ‹ › (the tablet layout, beside the star).
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final ready = state is PlayerReady;
    final previous = _CircleButton(
      tooltip: 'Previous move',
      icon: Icons.chevron_left,
      onTap: ready ? cubit.prev : null,
    );
    final next = _CircleButton(
      tooltip: 'Next move',
      icon: Icons.chevron_right,
      // On a counted move this opens the Rep log; on the last move it
      // finishes the session (see SessionPlayerCubit.next).
      onTap: ready ? cubit.next : null,
    );
    final playPause = Tooltip(
      message: state.isPlaying ? 'Pause' : 'Play',
      child: Material(
        color: KashiPalette.azure500,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: cubit.togglePlay,
          child: SizedBox.square(
            dimension: 72,
            child: Icon(
                state.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                size: 30,
                color: Colors.white),
          ),
        ),
      ),
    );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: stacked
          ? Column(mainAxisSize: MainAxisSize.min, children: [
              playPause,
              const SizedBox(height: 16),
              Row(mainAxisSize: MainAxisSize.min, children: [
                previous,
                const SizedBox(width: 20),
                next,
              ]),
            ])
          : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              previous,
              const SizedBox(width: 28),
              playPause,
              const SizedBox(width: 28),
              next,
            ]),
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton(
      {required this.tooltip, required this.icon, required this.onTap});

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Opacity(
        opacity: onTap == null ? .5 : 1,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: KashiPalette.lajvard500, width: 2),
            ),
            child: Icon(icon, size: 24, color: _Scene.muted),
          ),
        ),
      ),
    );
  }
}

/// The audio wave chip on the video: yellow bars moving with the morshed;
/// a tap mutes. Muted, the bars turn red and still, struck through.
class _AudioWave extends StatefulWidget {
  const _AudioWave(
      {required this.muted, required this.animate, required this.onTap});

  final bool muted;
  final bool animate;
  final VoidCallback onTap;

  @override
  State<_AudioWave> createState() => _AudioWaveState();
}

class _AudioWaveState extends State<_AudioWave>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1200));

  static const _bars = 12;
  static const _muteRed = Color(0xFFE5484D);

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_AudioWave old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.animate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.animate && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.muted ? _muteRed : KashiPalette.yellow400;
    final bars = AnimatedBuilder(
      animation: _controller,
      builder: (_, __) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < _bars; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            SizedBox(
              width: 2,
              height: 4 +
                  14 *
                      (0.5 +
                          0.5 *
                              math.sin(
                                  2 * math.pi * _controller.value + i * 0.9)),
              child: ColoredBox(color: color),
            ),
          ],
        ],
      ),
    );
    return Tooltip(
      message: widget.muted ? 'Unmute' : 'Mute',
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          // A 44px-tall hit target around the small chip.
          padding: const EdgeInsets.only(top: 18),
          child: ColoredBox(
            color: const Color(0xBF0B1638),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: SizedBox(
                height: 18,
                child: widget.muted
                    ? CustomPaint(
                        foregroundPainter: const _StrikePainter(_muteRed),
                        child: bars)
                    : bars,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The "sound off" line drawn over the muted wave.
class _StrikePainter extends CustomPainter {
  const _StrikePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, 0),
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_StrikePainter old) => old.color != color;
}

/// Shown instead of the player when some of the session's audio isn't on the
/// device (e.g. a different Morshed was chosen since it was downloaded).
/// Sessions are never streamed, so the only way forward is to download.
class _NeedsDownload extends StatelessWidget {
  const _NeedsDownload({required this.topBar, required this.onDownload});

  final Widget topBar;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
        child: Column(children: [
          topBar,
          const Spacer(),
          const Icon(Icons.download_for_offline_outlined,
              size: 56, color: _Scene.accent),
          const SizedBox(height: 16),
          Text(
            "This session's media isn't on this device yet. Download it to "
            'train — sessions play from the device, without streaming.',
            textAlign: TextAlign.center,
            style: KashiTextStyles.body.copyWith(color: _Scene.text),
          ),
          const Spacer(),
          KashiActionButton(label: 'Download', onPressed: onDownload),
        ]),
      ),
    );
  }
}
