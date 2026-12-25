import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pahlevani/core/theme/kashi/kashi_colors.dart';
import 'package:pahlevani/core/theme/kashi/kashi_typography.dart';
import 'package:pahlevani/domain/entities/path/class_progress.dart';
import 'package:pahlevani/domain/entities/path/path_item.dart';
import 'package:pahlevani/domain/entities/skill/skill_progress.dart';
import 'package:pahlevani/presentation/bloc/path/path_cubit.dart';
import 'package:pahlevani/presentation/bloc/training_session/training_session_cubit.dart';
import 'package:pahlevani/presentation/pages/path/path_video_page.dart';
import 'package:pahlevani/presentation/pages/session_flow/session_preview_page.dart';
import 'package:pahlevani/presentation/widgets/path/path_progress_marks.dart';

/// What to do at one stop, in a small pop-up over the map: classes (done N
/// times), videos and quotes. A class started here counts for this stop when
/// played to the end; videos and quotes have a tick box.
class PathNodePopup extends StatelessWidget {
  const PathNodePopup({super.key, required this.nodeId});

  final int nodeId;

  /// The pop-up is outside the tab's providers: it gets the same cubit, so
  /// ticks there show on the map at once.
  static Future<void> show(BuildContext context, int nodeId) {
    final cubit = context.read<PathCubit>();
    return showDialog<void>(
      context: context,
      builder: (_) => BlocProvider.value(
          value: cubit, child: PathNodePopup(nodeId: nodeId)),
    );
  }

  Future<void> _openSession(BuildContext context, int trainingSessionId) async {
    final session = context
        .read<TrainingSessionCubit>()
        .getSessionDetail(trainingSessionId)
        ?.session;
    if (session == null || !context.mounted) return;
    await openSessionPreview(context, session, pathNodeId: nodeId);
  }

  void _openVideo(BuildContext context, VideoPathItem item) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PathVideoPage(url: item.url, title: item.title),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    // Watched (not read) so a session title resolves as soon as
    // TrainingSessionCubit finishes loading, even if this opened first.
    final sessionCubit = context.watch<TrainingSessionCubit>();

    return BlocBuilder<PathCubit, PathState>(
      builder: (context, state) {
        final uiModel = switch (state) {
          PathInitial() => null,
          PathLoading(:final uiModel) => uiModel,
          PathLoaded(:final uiModel) => uiModel,
          PathError(:final uiModel) => uiModel,
        };
        final node =
            uiModel?.path?.nodes.firstWhereOrNull((n) => n.id == nodeId);

        return Dialog(
          backgroundColor: colors.ground,
          surfaceTintColor: Colors.transparent,
          shape: const RoundedRectangleBorder(),
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: 420,
                maxHeight: MediaQuery.sizeOf(context).height * .7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(18, 8, 6, 0),
                  child: Row(children: [
                    Expanded(
                      child: Text(node?.title ?? '',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: KashiTextStyles.heading.copyWith(
                              fontSize: 20, color: colors.textPrimary)),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: Icon(Icons.close_rounded, color: colors.textMuted),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ]),
                ),
                if (node == null || node.items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
                    child: Text('Nothing here yet.',
                        style: KashiTextStyles.body
                            .copyWith(color: colors.textMuted)),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 16),
                      itemCount: node.items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final item = node.items[index];
                        final progress = uiModel!.progress;
                        return _PathItemRow(
                          item: item,
                          sessionTitle: item is SessionPathItem
                              ? sessionCubit
                                  .getSessionDetail(item.trainingSessionId)
                                  ?.session
                                  .title
                              : null,
                          done: progress.isItemDone(item),
                          classProgress: progress.classes[item.id],
                          onToggle: () =>
                              context.read<PathCubit>().toggleItemDone(item.id),
                          onTap: switch (item) {
                            SessionPathItem(:final trainingSessionId) => () =>
                                _openSession(context, trainingSessionId),
                            VideoPathItem() => () => _openVideo(context, item),
                            QuotePathItem() => null,
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PathItemRow extends StatelessWidget {
  const _PathItemRow({
    required this.item,
    this.sessionTitle,
    required this.done,
    this.classProgress,
    required this.onToggle,
    required this.onTap,
  });

  final PathItem item;
  final String? sessionTitle;
  final bool done;

  /// Set for a session item.
  final ClassProgress? classProgress;
  final VoidCallback onToggle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;

    final (String title, String? subtitle, IconData icon) = switch (item) {
      SessionPathItem(:final trainingSessionId, :final repeatCount) => (
          '${repeatCount}x ${sessionTitle ?? "Session #$trainingSessionId"}',
          null,
          done ? Icons.check_circle_rounded : Icons.play_circle_fill_rounded,
        ),
      VideoPathItem(:final title) => (
          title ?? 'Video',
          null,
          Icons.smart_display_outlined,
        ),
      QuotePathItem(:final text, :final author) => (
          text,
          author,
          Icons.format_quote_rounded,
        ),
    };

    return Material(
      color: colors.raised,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon,
                size: 24,
                color: item is SessionPathItem && !done
                    ? colors.action
                    : colors.textMuted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: KashiTextStyles.ui
                          .copyWith(fontSize: 15, color: colors.textPrimary),
                      maxLines: item is QuotePathItem ? null : 2,
                      overflow:
                          item is QuotePathItem ? null : TextOverflow.ellipsis),
                  if (subtitle != null)
                    Text(subtitle,
                        style: KashiTextStyles.ui
                            .copyWith(fontSize: 12, color: colors.textMuted)),
                  if (item is SessionPathItem)
                    _ClassMarks(
                        timesAsked: item.requiredCount,
                        progress: classProgress),
                ],
              ),
            ),
            // Sessions are counted by playing them, never ticked by hand.
            if (item is! SessionPathItem)
              Checkbox(
                value: done,
                onChanged: (_) => onToggle(),
                activeColor: colors.action,
              ),
          ]),
        ),
      ),
    );
  }
}

/// The sessions done as stars, and under them the hurdles of each skill: a
/// skill can keep the class open after the last session.
class _ClassMarks extends StatelessWidget {
  const _ClassMarks({required this.timesAsked, required this.progress});

  final int timesAsked;
  final ClassProgress? progress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    final caption =
        KashiTextStyles.ui.copyWith(fontSize: 12, color: colors.textMuted);
    final timesDone = math.min(progress?.timesDone ?? 0, timesAsked);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        SessionStreak(done: timesDone, asked: timesAsked),
        const SizedBox(height: 4),
        Text('$timesDone of $timesAsked done', style: caption),
        for (final skill in progress?.skills ?? const <SkillProgress>[]) ...[
          const SizedBox(height: 12),
          HurdleBars(progress: skill, hasTrained: timesDone > 0),
          const SizedBox(height: 4),
          Text(
              '${skill.name}: ${skill.standardsDone} of '
              '${skill.standardsTotal} hurdles',
              style: caption),
        ],
      ],
    );
  }
}
