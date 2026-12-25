import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../domain/entities/usage/usage_event.dart';
import '../../usage/usage_scope.dart';
import '../../../core/theme/kashi/kashi_typography.dart';
import '../../../domain/entities/path/path_node.dart';
import '../../../domain/usecases/path/path_node_status.dart';
import '../../bloc/path/path_cubit.dart';
import '../../widgets/path/path_map.dart';
import '../../widgets/path/path_scene.dart';
import 'path_node_popup.dart';

/// The Path (7khan) tab: the stops the admin made, as a trail climbing
/// up, with the user's progress from the server. Every stop opens a pop-up.
class PathPage extends StatefulWidget {
  const PathPage({super.key});

  static const _maxContentWidth = 560.0;

  @override
  State<PathPage> createState() => _PathPageState();
}

class _PathPageState extends State<PathPage> {
  @override
  void initState() {
    super.initState();
    context.read<PathCubit>().initialize();
  }

  void _openNode(BuildContext context, PathNode node) {
    context.usage.track(PathNodeOpened(nodeId: node.id, kind: node.kind.name));
    PathNodePopup.show(context, node.id);
  }

  @override
  Widget build(BuildContext context) {
    final colors = PathSceneColors.of(context);
    return Scaffold(
      backgroundColor: colors.sky,
      body: SafeArea(
        bottom: false,
        child: BlocBuilder<PathCubit, PathState>(
          builder: (context, state) {
            final uiModel = switch (state) {
              PathInitial() => null,
              PathLoading(:final uiModel) => uiModel,
              PathLoaded(:final uiModel) => uiModel,
              PathError(:final uiModel) => uiModel,
            };
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                        maxWidth: PathPage._maxContentWidth),
                    child: _header(uiModel, colors),
                  ),
                ),
                Expanded(child: _body(context, state, uiModel)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _header(PathUiModel? uiModel, PathSceneColors colors) {
    final stops = uiModel?.path?.nodes.length ?? 0;
    final doneStops = uiModel?.nodeStatuses.values
            .where((s) => s == PathNodeStatus.done)
            .length ??
        0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text('Path',
                style: KashiTextStyles.title.copyWith(color: colors.text)),
          ),
          if (stops > 0)
            Text('$doneStops of $stops stops',
                style: KashiTextStyles.ui
                    .copyWith(fontSize: 12, color: colors.textAhead)),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, PathState state, PathUiModel? uiModel) {
    final colors = PathSceneColors.of(context);
    final path = uiModel?.path;
    if (uiModel == null || path == null) {
      if (state is PathError) {
        return _Message(state.message, color: colors.textAhead);
      }
      return const Center(child: CircularProgressIndicator());
    }
    if (path.nodes.isEmpty) {
      return _Message('No stops yet.', color: colors.textAhead);
    }
    return PathMap(
      nodes: path.nodes,
      statuses: uiModel.nodeStatuses,
      progressOf: (node) => _shareDone(node, uiModel),
      currentNodeId: uiModel.currentNodeId,
      onOpenNode: (node) => _openNode(context, node),
    );
  }

  /// Share of a stop's work done: a tick weighs 1, a class as many times as
  /// it is asked plus the standards of its skills — so the bar can't be full
  /// while a skill still keeps the stop open.
  static double _shareDone(PathNode node, PathUiModel uiModel) {
    var required = 0;
    var done = 0;
    for (final item in node.items) {
      final progress = uiModel.progress.classes[item.id];
      if (progress == null) {
        required++;
        if (uiModel.progress.isItemDone(item)) done++;
        continue;
      }
      required += progress.timesAsked;
      done += math.min(progress.timesDone, progress.timesAsked);
      for (final skill in progress.skills) {
        required += skill.standardsTotal;
        done += skill.standardsDone;
      }
    }
    return required == 0 ? 0 : done / required;
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(text,
              textAlign: TextAlign.center,
              style: KashiTextStyles.body.copyWith(color: color)),
        ),
      );
}
