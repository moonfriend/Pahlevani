import '../../../domain/usecases/training_session/session_equipment.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../../../domain/repositories/audio_catalog_repository.dart';
import '../../../core/utils/app_logger.dart';
import '../../../domain/repositories/download_remover.dart';
import '../../../domain/repositories/download_repository.dart';
import '../../../domain/repositories/training_session_repository.dart';
import '../../bloc/download/media_download_cubit.dart';
import '../../bloc/download/session_download_level_cubit.dart';
import '../../widgets/download/media_download_dialog.dart';

import '../../../core/app_links.dart';
import '../../../core/di/dependency_injection.dart';
import '../../../core/theme/kashi/kashi_assets.dart';
import '../../../core/theme/kashi/kashi_colors.dart';
import '../../../core/theme/kashi/kashi_palette.dart';
import '../../../core/theme/kashi/kashi_typography.dart';
import '../../../domain/entities/audio_catalog/morshed.dart';
import '../../../domain/entities/training_session/prescription.dart';
import '../../../domain/entities/training_session/session_details.dart';
import '../../../domain/entities/training_session/training_session.dart';
import '../../../domain/usecases/audio_catalog/effective_morshed.dart';
import '../../bloc/audio_catalog/audio_catalog_cubit.dart';
import '../audio_catalog/choose_morshed_flow.dart';
import '../../bloc/player/player_mode.dart';
import '../../bloc/training_session/training_session_cubit.dart';
import '../../widgets/exercise_image_provider.dart';
import '../../widgets/kashi/kashi_action_button.dart';
import '../../widgets/kashi/khatam.dart';
import '../../widgets/skill/skill_progress_card.dart';
import '../../layout/kashi_layout.dart';
import '../library/learning_card_page.dart';
import '../library/open_move_card.dart';
import 'session_start.dart';
import '../../usage/app_routes.dart';
import '../../usage/back_signals.dart';
import '../../usage/usage_ui.dart';
import '../../../domain/entities/usage/usage_event.dart';
import '../../usage/usage_scope.dart';
import '../../../domain/services/usage_tracker.dart';
import '../../widgets/usage/tap_probe.dart';
import '../../widgets/usage/tap_probe_ids.dart';

/// Opens [session]'s preview — the way into every session. Provides the
/// app-wide morshed choice to the new route (the shell's providers don't
/// reach pushed routes).
/// Asks about the download first when the session isn't on the device
/// (choosing a session is when the athlete decides), then opens the
/// preview either way — "Not now" still lets them look at the moves.
Future<void> openSessionPreview(BuildContext context, TrainingSession session,
    {PreviewSource source = PreviewSource.other, int? pathNodeId}) async {
  await downloadSessionIfNeeded(context, session);
  if (!context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute(
      settings: AppRoutes.settings(AppRoutes.sessionPreview),
      builder: (_) => BlocProvider.value(
        value: getIt<AudioCatalogCubit>()..load(),
        child: SessionPreviewPage(
          session: session,
          source: source,
          pathNodeId: pathNodeId,
          downloadLevel: kIsWeb ? null : () => _levelFromGetIt(session.id),
        ),
      ),
    ),
  );
}

SessionDownloadLevelCubit _levelFromGetIt(int sessionId) {
  final downloads = getIt<DownloadRepository>();
  return SessionDownloadLevelCubit(
    sessionId: sessionId,
    sessionRepository: getIt<TrainingSessionRepository>(),
    audioCatalogRepository: getIt<AudioCatalogRepository>(),
    downloadRepository: downloads,
    // The app's download repository also removes downloads.
    remover: downloads is DownloadRemover ? downloads as DownloadRemover : null,
  );
}

/// What you are about to do, and with which morshed: the session's header
/// with a framed still, the morshed dropdown, the move list (a move a trainer
/// flagged for counting shows its reps; tapping a move opens its learning
/// card) and "Start the Training" (Learning mode: pauses before each move
/// not yet learnt that has a learning video). A small link below starts
/// Athlete mode (no learning breaks).
///
/// Zoorkhaneh mode is not offered here; it is a long-press on a session card.
/// Expects [TrainingSessionCubit] and [AudioCatalogCubit] above it.
class SessionPreviewPage extends StatefulWidget {
  const SessionPreviewPage(
      {super.key,
      required this.session,
      this.source = PreviewSource.other,
      this.pathNodeId,
      this.downloadLevel,
      this.onStart});

  final TrainingSession session;

  /// Builds the "Audio only on this phone · Download more" line's cubit;
  /// null hides the line (web streams, nothing to download).
  final SessionDownloadLevelCubit Function()? downloadLevel;

  /// Where the preview was opened from, for the usage study.
  final PreviewSource source;

  /// The stop on the Path it was opened from; a session started here counts
  /// for it.
  final int? pathNodeId;

  /// Starts the session; defaults to [startSession]. For tests.
  final void Function(BuildContext context, PlayerMode mode)? onStart;

  @override
  State<SessionPreviewPage> createState() => _SessionPreviewPageState();
}

class _SessionPreviewPageState extends State<SessionPreviewPage> {
  // For the usage study: the RQ5 "lost before Start?" question.
  final DateTime _openedAt = DateTime.now();
  int _movesOpened = 0;
  bool _leftLogged = false;

  /// Kept from initState: dispose can't look up the context.
  late final UsageTracker _usage;

  /// What of the session is on the device (null: line hidden).
  SessionDownloadLevelCubit? _downloadLevel;

  int get _sessionId => widget.session.id;

  @override
  void initState() {
    super.initState();
    _usage = context.usage;
    _downloadLevel = widget.downloadLevel?.call()?..load();
    final moves = context
            .read<TrainingSessionCubit>()
            .getSessionDetail(_sessionId)
            ?.items
            .length ??
        0;
    _usage.track(SessionPreviewed(
        sessionId: _sessionId, source: widget.source, moves: moves));
  }

  @override
  void dispose() {
    _downloadLevel?.close();
    _left(PreviewExit.back);
    super.dispose();
  }

  /// Logged once per preview visit: Start, or leaving without starting.
  void _left(PreviewExit how) {
    if (_leftLogged) return;
    _leftLogged = true;
    _usage.track(PreviewLeft(
      sessionId: _sessionId,
      how: how,
      seconds: DateTime.now().difference(_openedAt).inMilliseconds / 1000,
      movesOpened: _movesOpened,
    ));
  }

  void _start(PlayerMode mode) {
    context.usage.track(PreviewModeTapped(
        sessionId: _sessionId,
        mode: mode == PlayerMode.athlete
            ? UsageSessionMode.athlete
            : UsageSessionMode.learning));
    _left(PreviewExit.start);
    final onStart = widget.onStart;
    if (onStart != null) {
      onStart(context, mode);
    } else {
      startSession(context, widget.session, mode,
          pathNodeId: widget.pathNodeId);
    }
  }

  /// "Download more": the bigger tiers, then refresh the line.
  Future<void> _downloadMore() async {
    await showMediaDownloadDialog(
      context,
      target: SessionDownloadTarget(_sessionId),
      title: widget.session.title,
      offerMore: true,
    );
    await _downloadLevel?.load();
  }

  /// "Remove": asks, deletes the files, and refreshes the session list so
  /// the cards and Start see it at once.
  Future<void> _removeDownload() async {
    final level = _downloadLevel;
    if (level == null) return;
    final sessions = context.read<TrainingSessionCubit>();
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove downloads?'),
        content: Text('${widget.session.title}: its audio and videos are '
            'deleted from this phone. You can download them again.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Remove')),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await level.remove();
    } catch (e, st) {
      AppLogger.e('Removing downloads failed', error: e, stackTrace: st);
    }
    await sessions.loadInitialStatuses();
  }

  Future<void> _openMove(ItemDetail detail, int position) {
    _movesOpened++;
    context.usage.track(PreviewMoveOpened(
        sessionId: _sessionId,
        movementId: detail.movement.id,
        position: position));
    final seconds =
        context.read<TrainingSessionCubit>().moveDurationSeconds(detail.item);
    return openMoveCard(
      context,
      detail.movement,
      from: CardSource.preview,
      target: _countedTarget(detail),
      minutes: seconds == null ? null : _wholeMinutes(seconds),
      hint: learnFirstHint,
    );
  }

  static const _reviewText = 'Review your moves before starting the session.';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    final sessions = context.watch<TrainingSessionCubit>();
    final moves = sessions.getSessionDetail(widget.session.id)?.items ??
        const <ItemDetail>[];
    // A Learn video's length isn't known; the total is about the moves.
    final seconds = [
      for (final m in moves)
        m.item.isLearn ? null : sessions.moveDurationSeconds(m.item),
    ];

    final totalSeconds =
        moves.indexed.any((m) => !m.$2.item.isLearn && seconds[m.$1] == null)
            ? null
            : seconds.fold<int>(0, (a, s) => a + (s ?? 0));
    final moveRows = [
      for (final skill in sessions.skillProgress(_sessionId))
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SkillProgressCard(progress: skill),
        ),
      if (moves.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text('This session has no moves yet.',
              style: KashiTextStyles.body.copyWith(color: colors.textMuted)),
        ),
      for (var i = 0; i < moves.length; i++)
        _MoveRow(
          number: i + 1,
          name: moves[i].item.isLearn
              ? 'Learn: ${moves[i].movement.name}'
              : moves[i].movement.name,
          reps: _countedTarget(moves[i]),
          seconds: seconds[i],
          onTap: () => _openMove(moves[i], i),
        ),
    ];
    final equipment = sessionEquipment(moves.map((m) => m.item),
        {for (final m in moves) m.movement.id: m.movement});
    final startButtons = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (equipment.isNotEmpty) _EquipmentLine(equipment),
        if (_downloadLevel case final level?)
          BlocBuilder<SessionDownloadLevelCubit, SessionDownloadLevel>(
            bloc: level,
            builder: (_, l) => _DownloadMoreLine(
                level: l,
                onDownloadMore: _downloadMore,
                onRemove: level.canRemove ? _removeDownload : null),
          ),
        TapProbe(
            id: TapProbeIds.previewWarmupNote,
            child: Text('Warm up first, and stop if anything hurts.',
                textAlign: TextAlign.center,
                style: KashiTextStyles.ui
                    .copyWith(fontSize: 12.5, color: colors.textMuted))),
        const SizedBox(height: 8),
        // Learning mode: cards show for moves not yet learnt.
        KashiActionButton(
          label: 'Start the Training',
          onPressed: moves.isEmpty ? null : () => _start(PlayerMode.learning),
        ),
        TextButton(
          onPressed: moves.isEmpty ? null : () => _start(PlayerMode.athlete),
          style: TextButton.styleFrom(
            textStyle: KashiTextStyles.ui.copyWith(fontSize: 12.5),
          ),
          child: const Text('Start in athlete mode (no learning breaks)'),
        ),
      ],
    );

    if (!KashiLayout.of(context).isPhone) {
      return _wide(colors, moves, totalSeconds, moveRows, startButtons);
    }
    return Scaffold(
      backgroundColor: colors.ground,
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _Header(
                    session: widget.session,
                    moves: moves,
                    totalSeconds: totalSeconds),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [_review(colors), ...moveRows],
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(16, 10, 16, 22),
            child: startButtons,
          ),
        ],
      ),
    );
  }

  Widget _review(KashiColors colors) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 10),
        child: TapProbe(
            id: TapProbeIds.previewReviewText,
            child: Text(_reviewText,
                style: KashiTextStyles.ui.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary))),
      );

  /// Tablet and web: the lajvard session panel (header, still, morshed and
  /// the start buttons) on the left, the moves on the right.
  Widget _wide(
    KashiColors colors,
    List<ItemDetail> moves,
    int? totalSeconds,
    List<Widget> moveRows,
    Widget startButtons,
  ) {
    return Scaffold(
      backgroundColor: colors.ground,
      body: LayoutBuilder(builder: (context, constraints) {
        final panel = (constraints.maxWidth * .45).clamp(300.0, 560.0);
        // Narrow tablets keep the move list readable with smaller margins.
        final listSide = constraints.maxWidth - panel < 420 ? 20.0 : 40.0;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: panel,
              child: ColoredBox(
                color: KashiPalette.lajvard700,
                child: CustomPaint(
                  painter: const _KhatamOutlinePattern(),
                  child: SafeArea(
                    right: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            child: _Header(
                              session: widget.session,
                              moves: moves,
                              totalSeconds: totalSeconds,
                              embedded: true,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 10, 24, 28),
                          child: startButtons,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: SafeArea(
                left: false,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(listSide, 40, listSide, 32),
                  children: [
                    _review(colors),
                    TapProbe(
                        id: TapProbeIds.previewMovesLabel,
                        child: Text('MOVES · TAP ONE TO WATCH HOW',
                            style: KashiTextStyles.label
                                .copyWith(color: colors.textMuted))),
                    const SizedBox(height: 14),
                    ...moveRows,
                  ],
                ),
              ),
            ),
          ],
        );
      }),
    );
  }
}

/// "Audio only on this phone · Download more · Remove" — a second chance
/// for an athlete who chose a smaller download, and a way to free the phone.
/// Hidden when nothing is downloaded (Start asks then).
class _DownloadMoreLine extends StatelessWidget {
  const _DownloadMoreLine(
      {required this.level, required this.onDownloadMore, this.onRemove});
  final SessionDownloadLevel level;
  final VoidCallback onDownloadMore;

  /// Null hides "Remove".
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final onDevice = level.onDevice;
    if (onDevice == null || (level.next == null && onRemove == null)) {
      return const SizedBox.shrink();
    }
    final colors = Theme.of(context).extension<KashiColors>()!;
    final style =
        KashiTextStyles.ui.copyWith(fontSize: 12.5, color: colors.textMuted);
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('${tierLabel(onDevice)} on this phone', style: style),
        if (level.next != null)
          TextButton(
            onPressed: onDownloadMore,
            style: TextButton.styleFrom(textStyle: style),
            child: const Text('Download more'),
          ),
        if (onRemove case final remove?)
          TextButton(
            onPressed: remove,
            style: TextButton.styleFrom(textStyle: style),
            child: const Text('Remove'),
          ),
      ],
    );
  }
}

/// "This session needs meel and sang.", with a link to the meel guide when
/// meel is among it (the only guide there is).
class _EquipmentLine extends StatelessWidget {
  const _EquipmentLine(this.equipment);

  final List<String> equipment;

  /// The name admin gives it (migration 0059).
  bool get _needsMeel => equipment.any((e) => e.toLowerCase() == 'meel');

  String get _names {
    final names = [for (final e in equipment) e.toLowerCase()];
    if (names.length == 1) return names.single;
    return '${names.take(names.length - 1).join(', ')} and ${names.last}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        Text('This session needs $_names.',
            style: KashiTextStyles.ui
                .copyWith(fontSize: 12.5, color: colors.textMuted)),
        if (_needsMeel)
          TextButton(
            onPressed: () => openExternalLink(
                context, ExternalLink.meelGuide, AppLinks.meelGuide),
            child: const Text('How to get your meel'),
          ),
      ],
    );
  }
}

/// The reps a counted move asks for; null when it isn't counted.
int? _countedTarget(ItemDetail detail) => detail.item.isTracked
    ? switch (detail.item.prescription) {
        RepsPresc(:final count) => count,
        _ => null,
      }
    : null;

int _wholeMinutes(int seconds) => (seconds / 60).round().clamp(1, 999);

/// The row's effort: reps of a counted move, then the time.
String _effort(int? reps, int? seconds) => [
      if (reps != null) '$reps reps',
      if (seconds != null) _minutes(seconds),
    ].join(' · ');

String _minutes(int seconds) => '${_wholeMinutes(seconds)} min';

class _Header extends StatelessWidget {
  const _Header({
    required this.session,
    required this.moves,
    required this.totalSeconds,
    this.embedded = false,
  });

  final TrainingSession session;
  final List<ItemDetail> moves;
  final int? totalSeconds;

  /// Inside the wide layout's lajvard panel, which paints the ground and
  /// the safe area; the still is taller there.
  final bool embedded;

  /// A still from the first move that has one: its photo or video poster.
  String? get _still {
    for (final m in moves) {
      final media = m.movement.media;
      final src = media.type == 'photo' ? media.src : media.poster;
      if (src != null && src.isNotEmpty) return src;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final still = _still;
    final count = moves.where((m) => !m.item.isLearn).length;
    final meta = [
      if (totalSeconds != null) _minutes(totalSeconds!),
      '$count ${count == 1 ? 'move' : 'moves'}',
    ].join(' · ');
    final content = Padding(
      padding: embedded
          ? const EdgeInsets.fromLTRB(24, 24, 24, 18)
          : const EdgeInsets.fromLTRB(16, 16, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Material(
                color: Colors.white.withValues(alpha: .1),
                child: InkWell(
                  onTap: () => popWithAppBarBack(context),
                  child: const SizedBox.square(
                    dimension: 44,
                    child:
                        Icon(Icons.arrow_back, color: Colors.white, size: 20),
                  ),
                ),
              ),
              Text('SESSION',
                  style: KashiTextStyles.label
                      .copyWith(color: KashiPalette.yellow400)),
            ],
          ),
          const SizedBox(height: 12),
          TapProbe(
              id: TapProbeIds.previewSessionStill,
              child: _FramedStill(src: still, height: embedded ? 240 : 140)),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: TapProbe(
                    id: TapProbeIds.previewSessionTitle,
                    child: Text(session.title,
                        style: KashiTextStyles.heading
                            .copyWith(fontSize: 26, color: Colors.white))),
              ),
              const SizedBox(width: 10),
              TapProbe(
                  id: TapProbeIds.previewSessionMeta,
                  child: Text(meta,
                      style: KashiTextStyles.ui.copyWith(
                          fontSize: 12.5, color: KashiPalette.sky300))),
            ],
          ),
          const SizedBox(height: 12),
          const _MorshedDropdown(),
        ],
      ),
    );
    if (embedded) return content;
    return ColoredBox(
      color: KashiPalette.lajvard700,
      child: CustomPaint(
        painter: const _KhatamOutlinePattern(),
        child: SafeArea(bottom: false, child: content),
      ),
    );
  }
}

/// The session still in a 3px yellow, 3px lajvard, 1px turquoise frame;
/// the pahlevan illustration when no move has a still.
class _FramedStill extends StatelessWidget {
  const _FramedStill({required this.src, required this.height});

  final String? src;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 7),
      height: height,
      decoration: const BoxDecoration(boxShadow: [
        BoxShadow(color: KashiPalette.turquoise500, spreadRadius: 7),
        BoxShadow(color: KashiPalette.lajvard700, spreadRadius: 6),
        BoxShadow(color: KashiPalette.yellow400, spreadRadius: 3),
      ]),
      child: ClipRect(
        child: src != null
            ? Image(
                image: ExerciseImageProvider(src!),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _fallback,
              )
            : _fallback,
      ),
    );
  }

  static final _fallback = ColoredBox(
    color: KashiPalette.lajvard500,
    child: Image.asset(KashiAssets.pahlevanMale, fit: BoxFit.contain),
  );
}

/// "Morshed ♪ Ali ▾" — sets the app-wide morshed choice (the same one as
/// Profile → Morshed voice), then refreshes the move durations.
class _MorshedDropdown extends StatelessWidget {
  const _MorshedDropdown();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AudioCatalogCubit>().state;
    if (state is! AudioCatalogLoaded || state.morsheds.isEmpty) {
      return const SizedBox.shrink();
    }
    final effectiveId = effectiveMorshedId(
        selectedId: state.selectedMorshedId, morsheds: state.morsheds);
    final current = state.morsheds
        .where((m) => m.id == effectiveId)
        .cast<Morshed?>()
        .firstWhere((_) => true, orElse: () => null);

    Future<void> pick(int id) async {
      final sessions = context.read<TrainingSessionCubit>();
      await chooseMorshed(context, state.morsheds.firstWhere((m) => m.id == id),
          from: MorshedSource.preview);
      await sessions.refreshAudioSelection();
    }

    return PopupMenuButton<int>(
      tooltip: 'Choose morshed',
      onSelected: pick,
      position: PopupMenuPosition.under,
      shape: const RoundedRectangleBorder(),
      color: KashiPalette.plaster100,
      itemBuilder: (_) => [
        for (final m in state.morsheds)
          PopupMenuItem(
            value: m.id,
            child: Text(m.name,
                style: KashiTextStyles.ui
                    .copyWith(fontSize: 15, color: KashiPalette.lajvard700)),
          ),
      ],
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        color: Colors.white.withValues(alpha: .1),
        child: Row(
          children: [
            Text('Morshed',
                style: KashiTextStyles.ui
                    .copyWith(fontSize: 12, color: KashiPalette.sky300)),
            const SizedBox(width: 10),
            const Icon(Icons.music_note, size: 16, color: Colors.white),
            const SizedBox(width: 4),
            Expanded(
              child: Text(current?.name ?? 'Choose',
                  overflow: TextOverflow.ellipsis,
                  style: KashiTextStyles.ui.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Colors.white)),
            ),
            const Icon(Icons.arrow_drop_down, color: KashiPalette.yellow400),
          ],
        ),
      ),
    );
  }
}

class _MoveRow extends StatelessWidget {
  const _MoveRow({
    required this.number,
    required this.name,
    required this.reps,
    required this.seconds,
    required this.onTap,
  });

  final int number;
  final String name;

  /// Target reps of a counted move; null when it isn't counted.
  final int? reps;
  final int? seconds;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.line))),
        child: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              color: KashiPalette.lajvard500,
              alignment: Alignment.center,
              child: Text('$number',
                  style: KashiTextStyles.ui.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.white)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(name,
                  style: KashiTextStyles.ui
                      .copyWith(fontSize: 14, color: colors.textPrimary)),
            ),
            // "20 reps · 3 min": plain text, like the time alone.
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44),
              child: Text(_effort(reps, seconds),
                  textAlign: TextAlign.end,
                  style: KashiTextStyles.ui.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: colors.textMuted)),
            ),
            Icon(Icons.chevron_right, size: 18, color: colors.textMuted),
          ],
        ),
      ),
    );
  }
}

/// The session header's outline khatam pattern (34px repeat, #1A3578).
class _KhatamOutlinePattern extends CustomPainter {
  const _KhatamOutlinePattern();

  static const _cell = 34.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0xFF1A3578);
    final star = khatamPath(const Size(_cell, _cell));
    canvas.clipRect(Offset.zero & size);
    for (var y = 0.0; y < size.height; y += _cell) {
      for (var x = 0.0; x < size.width; x += _cell) {
        canvas.drawPath(star.shift(Offset(x, y)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_KhatamOutlinePattern oldDelegate) => false;
}
