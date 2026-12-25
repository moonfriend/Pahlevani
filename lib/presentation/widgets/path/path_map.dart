import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/kashi/kashi_palette.dart';
import '../../../core/theme/kashi/kashi_typography.dart';
import '../../../domain/entities/path/path_node.dart';
import '../../../domain/entities/path/path_node_kind.dart';
import '../../../domain/usecases/path/path_node_status.dart';
import '../kashi/khatam.dart';
import 'khan_landmark.dart';
import 'path_scene.dart';

/// The path as a trail climbing from the bottom up, across a landscape
/// (design "Battlefield Sketches" 3b by day, 3c by night): khatam stars for
/// the Godars, a landmark for every Milestone (khan), gold where the trail is
/// walked and dotted ahead. Built entirely from the admin's node list — no
/// stop is placed by hand.
///
/// Every stop is tappable: there is no lock yet, so none is drawn.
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

  /// Share of a stop's work done, 0–1, for its progress bar.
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

  /// Distance of each stop's centre from the foot of the path.
  List<double> _heights() {
    var y = _bottomPadding;
    return [
      for (final node in widget.nodes)
        () {
          final layout = _StopLayout.of(node);
          final center =
              y + layout.rowHeight - _StopLayout.markerSpace - layout.size / 2;
          y += layout.rowHeight;
          return center;
        }(),
    ];
  }

  /// How far to each side the stops sit, bottom to top, then repeating.
  /// Always far enough apart for the trail to pass beside the names.
  static const _zigzag = [-1.0, .85, -.7, 1.0];

  double _centerX(int index, double width) =>
      width / 2 + _zigzag[index % _zigzag.length] * math.min(width * .24, 120);

  /// Shows the current stop, or the top once everything is done. The scroll
  /// view is reversed: offset 0 is the foot of the path.
  void _scrollToCurrent(List<double> heights, double viewportHeight) {
    final target = widget.currentNodeId ?? widget.nodes.lastOrNull?.id;
    if (target == null || target == _scrolledToNodeId) return;
    final index = widget.nodes.indexWhere((n) => n.id == target);
    if (index < 0) return;
    _scrolledToNodeId = target;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final position = _scrollController.position;
      _scrollController.jumpTo((heights[index] - viewportHeight / 2)
          .clamp(position.minScrollExtent, position.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = PathSceneColors.of(context);
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final heights = _heights();
      final contentHeight = widget.nodes.fold<double>(
          _topPadding + _bottomPadding,
          (sum, node) => sum + _StopLayout.of(node).rowHeight);
      final height = math.max(contentHeight, constraints.maxHeight);
      final centers = [
        for (final (i, fromFoot) in heights.indexed)
          Offset(_centerX(i, width), height - fromFoot),
      ];
      final currentIndex =
          widget.nodes.indexWhere((n) => n.id == widget.currentNodeId);
      _scrollToCurrent(heights, constraints.maxHeight);

      var khans = 0;
      final map = SingleChildScrollView(
        controller: _scrollController,
        reverse: true,
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: PathScenePainter(colors),
                  foregroundPainter: _TrailPainter(
                    centers: centers,
                    // Everything up to the current stop is walked; with no
                    // current stop the whole path is done.
                    walkedUpTo:
                        currentIndex < 0 ? centers.length - 1 : currentIndex,
                    walkedColor: colors.trailWalked,
                    aheadColor: colors.trailAhead,
                  ),
                ),
              ),
            ),
            for (final (i, node) in widget.nodes.indexed)
              Positioned(
                left: centers[i].dx - _slotWidth / 2,
                top: centers[i].dy -
                    _StopLayout.of(node).size / 2 -
                    _StopLayout.markerSpace,
                width: _slotWidth,
                child: _PathStop(
                  node: node,
                  khanIndex:
                      node.kind == PathNodeKind.milestone ? khans++ : null,
                  status: widget.statuses[node.id] ?? PathNodeStatus.notStarted,
                  progress: widget.progressOf(node),
                  isCurrent: node.id == widget.currentNodeId,
                  onTap: () => widget.onOpenNode(node),
                ),
              ),
          ]),
        ),
      );
      return Stack(children: [
        map,
        // The landscape fades out under the header instead of being cut.
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: _topPadding,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [colors.sky, colors.sky.withAlpha(0)],
                ),
              ),
            ),
          ),
        ),
      ]);
    });
  }
}

/// Sizes per kind of stop.
class _StopLayout {
  const _StopLayout(this.size, this.rowHeight);

  /// Room above every stop for the "you are here" marker, so stops line
  /// up the same whether or not they carry it.
  static const markerSpace = 30.0;

  static const _godar = _StopLayout(56, 150);
  static const _milestone = _StopLayout(88, 200);

  static _StopLayout of(PathNode node) =>
      node.kind == PathNodeKind.milestone ? _milestone : _godar;

  final double size;
  final double rowHeight;
}

class _PathStop extends StatelessWidget {
  const _PathStop({
    required this.node,
    required this.khanIndex,
    required this.status,
    required this.progress,
    required this.isCurrent,
    required this.onTap,
  });

  final PathNode node;

  /// Which khan this is, counted from 0; null for a Godar.
  final int? khanIndex;
  final PathNodeStatus status;
  final double progress;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PathSceneColors.of(context);
    final done = status == PathNodeStatus.done;
    final isKhan = khanIndex != null;
    final size = _StopLayout.of(node).size;
    final textColor = done || isCurrent ? colors.text : colors.textAhead;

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
          SizedBox.square(
            key: done ? ValueKey('path-stop-done-${node.id}') : null,
            dimension: size,
            child: Stack(clipBehavior: Clip.none, children: [
              if (isCurrent)
                Positioned.fill(
                  left: -size * .25,
                  top: -size * .25,
                  right: -size * .25,
                  bottom: -size * .25,
                  child: _Khatam(color: colors.halo),
                ),
              Positioned.fill(child: _mark(colors, size, done: done)),
              if (done && isKhan)
                PositionedDirectional(
                  end: -6,
                  top: 0,
                  width: 22,
                  height: 22,
                  child: _Khatam(color: colors.doneMark),
                ),
            ]),
          ),
          // Below the halo, when there is one.
          SizedBox(height: isCurrent ? size * .25 + 2 : 6),
          if (!done && progress > 0) ...[
            SizedBox(
              width: 60,
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                color: colors.trailWalked,
                backgroundColor: colors.barTrack,
              ),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            node.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: KashiTextStyles.ui
                .copyWith(fontSize: isKhan ? 15 : 13, color: textColor),
          ),
          if (node.titleFa case final fa? when fa.isNotEmpty)
            Text(fa,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KashiTextStyles.farsi
                    .copyWith(fontSize: 13, color: textColor)),
        ]),
      ),
    );
  }

  Widget _mark(PathSceneColors colors, double size, {required bool done}) {
    final khan = khanIndex;
    final tones = isCurrent
        ? colors.current
        : !done
            ? colors.ahead
            : khan == null
                ? colors.done
                : colors.done
                    .withMain(colors.doneBlues[khan % colors.doneBlues.length]);
    if (khan != null) {
      return KhanLandmark(
          landmark: Landmark.ofKhan(khan), tones: tones, size: size);
    }
    return Stack(alignment: Alignment.center, children: [
      Positioned.fill(child: _Khatam(color: tones.main)),
      if (done || isCurrent)
        Icon(done ? Icons.check_rounded : Icons.play_arrow_rounded,
            size: size * .5, color: tones.accent),
    ]);
  }
}

class _Khatam extends StatelessWidget {
  const _Khatam({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) =>
      ClipPath(clipper: const KhatamClipper(), child: ColoredBox(color: color));
}

class _YouAreHere extends StatelessWidget {
  const _YouAreHere();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        key: const ValueKey('path-you-are-here'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        color: KashiPalette.yellow400,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('YOU ARE HERE',
              maxLines: 1,
              softWrap: false,
              style: KashiTextStyles.label
                  .copyWith(color: KashiPalette.lajvard700)),
        ),
      ),
    );
  }
}

/// The trail between stops: a smooth curve through their centres, solid
/// up to the current stop and dotted after it.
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

  static const _dash = 2.0;
  static const _dashStep = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i + 1 < centers.length; i++) {
      final from = centers[i];
      final to = centers[i + 1];
      // Straight up out of one stop, then into the next from the side: its
      // name is underneath.
      final segment = Path()
        ..moveTo(from.dx, from.dy)
        ..cubicTo(from.dx, to.dy, from.dx, to.dy, to.dx, to.dy);
      if (i < walkedUpTo) {
        canvas.drawPath(
            segment,
            paint
              ..color = walkedColor
              ..strokeWidth = 5);
      } else {
        canvas.drawPath(
            _dotted(segment),
            paint
              ..color = aheadColor
              ..strokeWidth = 3);
      }
    }
  }

  static Path _dotted(Path line) {
    final dots = Path();
    for (final metric in line.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += _dashStep) {
        dots.addPath(metric.extractPath(at, at + _dash), Offset.zero);
      }
    }
    return dots;
  }

  @override
  bool shouldRepaint(_TrailPainter old) =>
      !listEquals(old.centers, centers) ||
      old.walkedUpTo != walkedUpTo ||
      old.walkedColor != walkedColor ||
      old.aheadColor != aheadColor;
}
