import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/kashi/kashi_colors.dart';
import '../../../core/theme/kashi/kashi_typography.dart';
import '../../../domain/entities/path/path_node.dart';
import '../../../domain/entities/path/path_node_kind.dart';
import '../../../domain/usecases/path/path_node_status.dart';
import '../kashi/khatam.dart';

/// The path as one winding column of stops, top to bottom, like a
/// Duolingo course: small round Godar stops, bigger khatam-shaped
/// Milestones (khans), a trail between them and a "you are here" marker on
/// the current stop. Built entirely from the admin's node list — no stop
/// is placed by hand. A placeholder until the real map is designed.
///
/// Every stop is tappable: there is no lock yet.
class PathMap extends StatefulWidget {
  const PathMap({
    super.key,
    required this.nodes,
    required this.statuses,
    required this.progressOf,
    required this.currentNodeId,
    required this.onOpenNode,
  });

  final List<PathNode> nodes;
  final Map<int, PathNodeStatus> statuses;

  /// Share of a stop's work done, 0–1, for its progress ring.
  final double Function(PathNode node) progressOf;
  final int? currentNodeId;
  final ValueChanged<PathNode> onOpenNode;

  @override
  State<PathMap> createState() => _PathMapState();
}

class _PathMapState extends State<PathMap> {
  static const _topPadding = 24.0;
  static const _bottomPadding = 48.0;
  static const _slotWidth = 150.0;

  final _scrollController = ScrollController();
  int? _scrolledToNodeId;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// Vertical centre of each stop's circle, top to bottom.
  List<double> _centersY() {
    var y = _topPadding;
    return [
      for (final node in widget.nodes)
        () {
          final layout = _StopLayout.of(node);
          final center = y + _StopLayout.markerSpace + layout.size / 2;
          y += layout.rowHeight;
          return center;
        }(),
    ];
  }

  /// Horizontal centre: a gentle wave around the middle.
  double _centerX(int index, double width) {
    final amplitude = math.min(width * .26, 110.0);
    return width / 2 + math.sin(index * .9) * amplitude;
  }

  void _scrollToCurrent(List<double> centersY, double viewportHeight) {
    final currentId = widget.currentNodeId;
    if (currentId == null || currentId == _scrolledToNodeId) return;
    final index = widget.nodes.indexWhere((n) => n.id == currentId);
    if (index < 0) return;
    _scrolledToNodeId = currentId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final position = _scrollController.position;
      final target = (centersY[index] - viewportHeight / 2)
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      _scrollController.jumpTo(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final centersY = _centersY();
      final centers = [
        for (var i = 0; i < centersY.length; i++)
          Offset(_centerX(i, width), centersY[i]),
      ];
      final lastRow = widget.nodes.isEmpty
          ? 0.0
          : _StopLayout.of(widget.nodes.last).rowHeight;
      final height = (centersY.isEmpty ? 0.0 : centersY.last) +
          lastRow / 2 +
          _bottomPadding;
      final currentIndex =
          widget.nodes.indexWhere((n) => n.id == widget.currentNodeId);
      _scrollToCurrent(centersY, constraints.maxHeight);

      return SingleChildScrollView(
        controller: _scrollController,
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _TrailPainter(
                  centers: centers,
                  // Everything up to the current stop is walked; with no
                  // current stop the whole path is done.
                  walkedUpTo:
                      currentIndex < 0 ? centers.length - 1 : currentIndex,
                  walkedColor: colors.tile,
                  aheadColor: colors.line,
                ),
              ),
            ),
            for (var i = 0; i < widget.nodes.length; i++)
              Positioned(
                left: centers[i].dx - _slotWidth / 2,
                top: centers[i].dy -
                    _StopLayout.of(widget.nodes[i]).size / 2 -
                    _StopLayout.markerSpace,
                width: _slotWidth,
                child: _PathStop(
                  node: widget.nodes[i],
                  status: widget.statuses[widget.nodes[i].id] ??
                      PathNodeStatus.notStarted,
                  progress: widget.progressOf(widget.nodes[i]),
                  isCurrent: widget.nodes[i].id == widget.currentNodeId,
                  onTap: () => widget.onOpenNode(widget.nodes[i]),
                ),
              ),
          ]),
        ),
      );
    });
  }
}

/// Sizes per kind of stop.
class _StopLayout {
  const _StopLayout(this.size, this.rowHeight);

  /// Room above every circle for the "you are here" marker, so stops line
  /// up the same whether or not they carry it.
  static const markerSpace = 30.0;

  static const _godar = _StopLayout(68, 150);
  static const _milestone = _StopLayout(92, 180);

  static _StopLayout of(PathNode node) =>
      node.kind == PathNodeKind.milestone ? _milestone : _godar;

  final double size;
  final double rowHeight;
}

class _PathStop extends StatelessWidget {
  const _PathStop({
    required this.node,
    required this.status,
    required this.progress,
    required this.isCurrent,
    required this.onTap,
  });

  final PathNode node;
  final PathNodeStatus status;
  final double progress;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    final layout = _StopLayout.of(node);
    final isMilestone = node.kind == PathNodeKind.milestone;
    final done = status == PathNodeStatus.done;

    // Kashi colour meaning: reward (yellow) = earned, action (azure) = the
    // thing to do next, raised = still ahead.
    final (Color fill, Color ink) = done
        ? (colors.reward, colors.onReward)
        : isCurrent
            ? (colors.action, colors.onAction)
            : (colors.raised, colors.textMuted);
    final icon = done
        ? Icons.check_rounded
        : isMilestone
            ? Icons.shield_moon_rounded
            : Icons.star_rounded;

    final badge = Container(
      key: done ? ValueKey('path-stop-done-${node.id}') : null,
      width: layout.size,
      height: layout.size,
      decoration: isMilestone
          ? null
          : BoxDecoration(
              color: fill,
              shape: BoxShape.circle,
              border: done || isCurrent
                  ? null
                  : Border.all(color: colors.line, width: 2),
            ),
      child: isMilestone
          ? ClipPath(
              clipper: const KhatamClipper(),
              child: ColoredBox(
                color: done || isCurrent ? fill : colors.scene500,
                child: Icon(icon,
                    size: layout.size * .42,
                    color: done || isCurrent ? ink : colors.onAction),
              ),
            )
          : Icon(icon, size: layout.size * .46, color: ink),
    );

    return Semantics(
      button: true,
      label: node.title,
      child: GestureDetector(
        key: ValueKey('path-stop-${node.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: _StopLayout.markerSpace,
            child: isCurrent ? const _YouAreHere() : null,
          ),
          SizedBox(
            width: layout.size + 12,
            height: layout.size + 12,
            child: Stack(alignment: Alignment.center, children: [
              if (!done && progress > 0)
                SizedBox(
                  width: layout.size + 12,
                  height: layout.size + 12,
                  child: CircularProgressIndicator(
                    value: progress,
                    strokeWidth: 5,
                    color: colors.tile,
                    backgroundColor: colors.line,
                  ),
                ),
              badge,
            ]),
          ),
          const SizedBox(height: 6),
          Text(
            node.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: KashiTextStyles.ui.copyWith(
              fontSize: isMilestone ? 15 : 13,
              color: colors.textPrimary,
            ),
          ),
        ]),
      ),
    );
  }
}

class _YouAreHere extends StatelessWidget {
  const _YouAreHere();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<KashiColors>()!;
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        key: const ValueKey('path-you-are-here'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: colors.scene700,
          borderRadius: BorderRadius.circular(10),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('YOU ARE HERE',
              maxLines: 1,
              softWrap: false,
              style: KashiTextStyles.label.copyWith(color: colors.reward)),
        ),
      ),
    );
  }
}

/// The trail between stops: a smooth curve through their centres, coloured
/// up to the current stop.
class _TrailPainter extends CustomPainter {
  const _TrailPainter({
    required this.centers,
    required this.walkedUpTo,
    required this.walkedColor,
    required this.aheadColor,
  });

  final List<Offset> centers;
  final int walkedUpTo;
  final Color walkedColor;
  final Color aheadColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i + 1 < centers.length; i++) {
      final from = centers[i];
      final to = centers[i + 1];
      final midY = (from.dy + to.dy) / 2;
      final segment = Path()
        ..moveTo(from.dx, from.dy)
        ..cubicTo(from.dx, midY, to.dx, midY, to.dx, to.dy);
      paint.color = i < walkedUpTo ? walkedColor : aheadColor;
      canvas.drawPath(segment, paint);
    }
  }

  @override
  bool shouldRepaint(_TrailPainter old) =>
      old.centers != centers ||
      old.walkedUpTo != walkedUpTo ||
      old.walkedColor != walkedColor ||
      old.aheadColor != aheadColor;
}
