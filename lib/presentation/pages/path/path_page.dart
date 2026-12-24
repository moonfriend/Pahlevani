import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/kashi/kashi_colors.dart';
import '../../../core/theme/kashi/kashi_typography.dart';
import '../../../domain/entities/path/path_node.dart';
import '../../../domain/usecases/path/path_node_status.dart';
import '../../bloc/path/path_cubit.dart';
import '../../widgets/path/path_map.dart';
import 'path_node_detail_page.dart';

/// The Path (7khan) tab: the stops the admin made, as a winding map, with
/// the user's progress from the server. Every stop opens its checklist.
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
    // The checklist is a new route, outside this tab's providers: hand it
    // the same cubit, so ticks there show here at once.
    final cubit = context.read<PathCubit>();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BlocProvider.value(
          value: cubit,
          child: PathNodeDetailPage(nodeId: node.id),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    return Scaffold(
      backgroundColor: colors.ground,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(maxWidth: PathPage._maxContentWidth),
            child: BlocBuilder<PathCubit, PathState>(
              builder: (context, state) {
                final uiModel = switch (state) {
                  PathInitial() => null,
                  PathLoading(:final uiModel) => uiModel,
                  PathLoaded(:final uiModel) => uiModel,
                  PathError(:final uiModel) => uiModel,
                };
                final nodes = uiModel?.path?.nodes ?? const <PathNode>[];
                final doneStops = uiModel?.nodeStatuses.values
                        .where((s) => s == PathNodeStatus.done)
                        .length ??
                    0;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 22, 18, 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Expanded(
                            child: Text('Path',
                                style: KashiTextStyles.title
                                    .copyWith(color: colors.textPrimary)),
                          ),
                          if (nodes.isNotEmpty)
                            Text('$doneStops of ${nodes.length} stops',
                                style: KashiTextStyles.ui.copyWith(
                                    fontSize: 12, color: colors.textMuted)),
                        ],
                      ),
                    ),
                    Expanded(child: _body(context, state, uiModel)),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, PathState state, PathUiModel? uiModel) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    final path = uiModel?.path;
    if (uiModel == null || path == null) {
      if (state is PathError) {
        return _Message(state.message, color: colors.textMuted);
      }
      return const Center(child: CircularProgressIndicator());
    }
    if (path.nodes.isEmpty) {
      return _Message('No stops yet.', color: colors.textMuted);
    }
    return PathMap(
      nodes: path.nodes,
      statuses: uiModel.nodeStatuses,
      progressOf: (node) => _shareDone(node, uiModel),
      currentNodeId: uiModel.currentNodeId,
      onOpenNode: (node) => _openNode(context, node),
    );
  }

  /// Share of a stop's work done: each item weighs as many times as it has
  /// to be done (a session asked 3 times counts 3).
  static double _shareDone(PathNode node, PathUiModel uiModel) {
    var required = 0;
    var done = 0;
    for (final item in node.items) {
      required += item.requiredCount;
      done += uiModel.progress
          .doneCount(item.id)
          .clamp(0, item.requiredCount)
          .toInt();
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
