import 'package:flutter/material.dart';

import 'path_scene.dart';

/// The landmark of each khan, in the order of the journey across Iran: north
/// coast, east, south, centre, desert, then the summit.
enum Landmark {
  caspianSea,
  khorasanWindmills,
  persepolis,
  isfahanMosque,
  yazdWindcatcher,
  abarkuhCypress,
  damavand;

  /// The landmark of the [index]-th khan on the path, counted from 0.
  static Landmark ofKhan(int index) => values[index % values.length];
}

/// One landmark, drawn in the flat [tones] of its stop's state.
class KhanLandmark extends StatelessWidget {
  const KhanLandmark({
    super.key,
    required this.landmark,
    required this.tones,
    required this.size,
  });

  final Landmark landmark;
  final StopTones tones;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
      size: Size.square(size), painter: _LandmarkPainter(landmark, tones));
}

/// The shapes of design "Battlefield Sketches" 3a, on its 64 × 64 grid.
class _LandmarkPainter extends CustomPainter {
  const _LandmarkPainter(this.landmark, this.tones);

  final Landmark landmark;
  final StopTones tones;

  static const _grid = 64.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _grid, size.height / _grid);
    final draw = _Pen(canvas);
    switch (landmark) {
      case Landmark.caspianSea:
        _sea(draw);
      case Landmark.khorasanWindmills:
        _windmills(draw);
      case Landmark.persepolis:
        _persepolis(draw);
      case Landmark.isfahanMosque:
        _mosque(draw);
      case Landmark.yazdWindcatcher:
        _windcatcher(draw);
      case Landmark.abarkuhCypress:
        _cypress(draw);
      case Landmark.damavand:
        _damavand(draw);
    }
  }

  void _sea(_Pen draw) {
    draw
      ..fill(
          Path()
            ..moveTo(17, 36)
            ..arcToPoint(const Offset(47, 36),
                radius: const Radius.circular(15))
            ..close(),
          tones.accent)
      ..rect(2, 36, 60, 24, tones.main)
      ..rect(32, 36, 30, 24, tones.shade)
      ..line(_waves(6, 44, 5), 2.6, tones.detail)
      ..line(_waves(12, 52, 4), 2.6, tones.detail.withAlpha(178));
  }

  static Path _waves(double x, double y, int count) {
    final path = Path()..moveTo(x, y);
    for (var i = 0; i < count; i++) {
      path.relativeQuadraticBezierTo(5, i.isEven ? -4 : 4, 10, 0);
    }
    return path;
  }

  void _windmills(_Pen draw) {
    draw
      ..rect(2, 52, 60, 8, tones.main)
      ..rect(16, 18, 10, 34, tones.shade)
      ..rect(38, 18, 10, 34, tones.shade);
    for (final x in const [17.0, 20.5, 24.0, 39.0, 42.5, 46.0]) {
      draw.rect(x, 20, 1.8, 30, tones.detail);
    }
    draw
      ..shape(
          const [(4, 52), (4, 16), (10, 12), (16, 16), (16, 52)], tones.main)
      ..shape(
          const [(26, 52), (26, 14), (32, 10), (38, 14), (38, 52)], tones.main)
      ..shape(
          const [(48, 52), (48, 16), (54, 12), (60, 16), (60, 52)], tones.main)
      ..shape(const [(32, 10), (38, 14), (38, 52), (32, 52)], tones.shade)
      ..rect(2, 52, 60, 3, tones.accent);
  }

  void _persepolis(_Pen draw) {
    draw
      ..shape(const [
        (8, 12), (56, 12), (56, 18), (50, 18), //
        (50, 22), (14, 22), (14, 18), (8, 18),
      ], tones.main)
      ..dot(12, 15, 5, tones.main)
      ..dot(52, 15, 5, tones.main)
      ..line(
          Path()
            ..moveTo(9, 9)
            ..lineTo(5, 4)
            ..moveTo(55, 9)
            ..lineTo(59, 4),
          2.6,
          tones.accent)
      ..rect(26, 22, 12, 30, tones.main)
      ..rect(32, 22, 6, 30, tones.shade)
      ..rect(29, 24, 1.8, 26, tones.detail)
      ..rect(22, 52, 20, 4, tones.main)
      ..rect(16, 56, 32, 4, tones.accent);
  }

  void _mosque(_Pen draw) {
    draw
      ..rect(4, 20, 7, 40, tones.main)
      ..rect(53, 20, 7, 40, tones.main)
      ..shape(const [(3, 20), (7.5, 12), (12, 20)], tones.accent)
      ..shape(const [(52, 20), (56.5, 12), (61, 20)], tones.accent)
      ..rect(4, 28, 7, 2.4, tones.detail)
      ..rect(53, 28, 7, 2.4, tones.detail)
      ..rect(14, 36, 36, 24, tones.main)
      ..rect(20, 30, 24, 6, tones.shade)
      ..fill(
          Path()
            ..moveTo(19, 30)
            ..cubicTo(19, 20, 27, 16, 32, 9)
            ..cubicTo(37, 16, 45, 20, 45, 30)
            ..close(),
          tones.main)
      ..fill(
          Path()
            ..moveTo(32, 9)
            ..cubicTo(37, 16, 45, 20, 45, 30)
            ..lineTo(32, 30)
            ..close(),
          tones.shade)
      ..line(
          Path()
            ..moveTo(32, 9)
            ..lineTo(32, 3),
          2.4,
          tones.accent)
      ..fill(
          Path()
            ..moveTo(25, 60)
            ..lineTo(25, 48)
            ..quadraticBezierTo(32, 38, 39, 48)
            ..lineTo(39, 60)
            ..close(),
          tones.accent)
      ..dot(32, 22, 2.2, tones.detail);
  }

  void _windcatcher(_Pen draw) {
    draw
      ..fill(
          Path()
            ..moveTo(8, 42)
            ..quadraticBezierTo(19, 28, 30, 42)
            ..close(),
          tones.detail)
      ..rect(4, 42, 30, 18, tones.shade)
      ..rect(32, 12, 20, 48, tones.main)
      ..rect(42, 12, 10, 48, tones.shade);
    for (final x in const [35.0, 40.0, 45.0]) {
      draw.rect(x, 16, 3, 18, tones.detail);
    }
    draw
      ..rect(30, 8, 24, 5, tones.accent)
      ..rect(2, 57, 60, 3, tones.accent);
  }

  void _cypress(_Pen draw) {
    draw
      ..fill(
          Path()
            ..moveTo(32, 4)
            ..cubicTo(41, 16, 47, 32, 45, 46)
            ..cubicTo(43, 55, 37, 58, 32, 58)
            ..cubicTo(27, 58, 21, 55, 19, 46)
            ..cubicTo(17, 32, 23, 16, 32, 4)
            ..close(),
          tones.main)
      ..fill(
          Path()
            ..moveTo(32, 4)
            ..cubicTo(41, 16, 47, 32, 45, 46)
            ..cubicTo(43, 55, 37, 58, 32, 58)
            ..close(),
          tones.shade)
      ..line(
          Path()
            ..moveTo(32, 14)
            ..cubicTo(35, 24, 36, 36, 32, 50),
          2.4,
          tones.detail)
      ..rect(30, 56, 4, 6, tones.accent)
      ..rect(18, 60, 28, 2.5, tones.accent);
  }

  void _damavand(_Pen draw) {
    draw
      ..shape(const [
        (2, 60), (25, 22), (30, 19), (35, 20), (39, 22), (62, 60), //
      ], tones.main)
      ..shape(const [(35, 20), (39, 22), (62, 60), (40, 60)], tones.shade)
      ..shape(const [
        (25, 22), (30, 19), (35, 20), (39, 22), (44, 30), (39, 28), //
        (35, 32), (31, 27), (27, 31), (21, 29),
      ], tones.detail)
      ..line(
          Path()
            ..moveTo(31, 15)
            ..cubicTo(27, 11, 35, 9, 31, 3),
          2.6,
          tones.accent);
  }

  @override
  bool shouldRepaint(_LandmarkPainter old) =>
      old.landmark != landmark || old.tones != tones;
}

/// The few flat shapes the landmarks are made of.
class _Pen {
  const _Pen(this._canvas);

  final Canvas _canvas;

  void fill(Path path, Color color) =>
      _canvas.drawPath(path, Paint()..color = color);

  void rect(double x, double y, double width, double height, Color color) =>
      _canvas.drawRect(
          Rect.fromLTWH(x, y, width, height), Paint()..color = color);

  void dot(double x, double y, double radius, Color color) =>
      _canvas.drawCircle(Offset(x, y), radius, Paint()..color = color);

  void shape(List<(double, double)> corners, Color color) => fill(
      Path()..addPolygon([for (final (x, y) in corners) Offset(x, y)], true),
      color);

  void line(Path path, double width, Color color) => _canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..color = color);
}
