import 'package:flutter/material.dart';

import '../../../core/theme/kashi/kashi_palette.dart';
import '../kashi/khatam.dart';

/// Colours of the Path's landscape: a day climb in the light theme, a night
/// climb in the dark one (design "Battlefield Sketches" 3b and 3c). Shades
/// used nowhere else, so they live here and not in the app's palette.
class PathSceneColors {
  const PathSceneColors._({
    required this.sky,
    required this.farRidge,
    required this.nearRidge,
    required this.trailAhead,
    required this.text,
    required this.textAhead,
    required this.halo,
    required this.barTrack,
    required this.doneBlues,
    required this.doneMark,
    required this.done,
    required this.current,
    required this.ahead,
    required this.isNight,
  });

  static PathSceneColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _night : _day;

  static const _day = PathSceneColors._(
    sky: KashiPalette.plaster100,
    farRidge: Color(0xFFEFE8D9),
    nearRidge: Color(0xFFEDE5D4),
    trailAhead: KashiPalette.lajvard700,
    text: KashiPalette.lajvard700,
    textAhead: Color(0xFF56648F),
    halo: Color(0x52FFCF3E),
    barTrack: Color(0xFFD9D0BE),
    doneBlues: [
      KashiPalette.lajvard500,
      KashiPalette.turquoise500,
      KashiPalette.azure500,
    ],
    doneMark: KashiPalette.yellow400,
    done: StopTones(
        main: KashiPalette.lajvard500,
        shade: Color(0x400E1630),
        accent: KashiPalette.yellow400,
        detail: KashiPalette.plaster100),
    current: StopTones(
        main: KashiPalette.yellow400,
        shade: Color(0x3812275E),
        accent: KashiPalette.lajvard700,
        detail: KashiPalette.white),
    ahead: StopTones(
        main: Color(0xFFD9D0BE),
        shade: Color(0xFFC9BEA8),
        accent: Color(0xFFC9BEA8),
        detail: KashiPalette.plaster200),
    isNight: false,
  );

  static const _night = PathSceneColors._(
    sky: KashiPalette.lajvard700,
    farRidge: Color(0xFF17347D),
    nearRidge: KashiPalette.lajvard500,
    trailAhead: KashiPalette.sky300,
    text: KashiPalette.plaster100,
    textAhead: Color(0xFFA9B9E3),
    halo: Color(0x809FC6FF),
    barTrack: Color(0xFF2E4486),
    doneBlues: [
      KashiPalette.turquoise500,
      KashiPalette.azure500,
      KashiPalette.turquoise500,
    ],
    doneMark: KashiPalette.plaster100,
    done: StopTones(
        main: KashiPalette.turquoise500,
        shade: Color(0x4D0E1630),
        accent: KashiPalette.plaster100,
        detail: KashiPalette.yellow400),
    current: StopTones(
        main: KashiPalette.yellow400,
        shade: Color(0x4012275E),
        accent: KashiPalette.lajvard700,
        detail: KashiPalette.plaster100),
    ahead: StopTones(
        main: Color(0xFF3A5199),
        shade: Color(0xFF2E4486),
        accent: Color(0xFF4A62AD),
        detail: Color(0xFF4A62AD)),
    isNight: true,
  );

  final Color sky;
  final Color farRidge;
  final Color nearRidge;
  final Color trailAhead;
  final Color text;
  final Color textAhead;

  /// The star behind the current stop.
  final Color halo;
  final Color barTrack;

  /// Finished khans take turns through these.
  final List<Color> doneBlues;

  /// The small star on a finished stop.
  final Color doneMark;
  final StopTones done;
  final StopTones current;
  final StopTones ahead;
  final bool isNight;

  /// Gold: the part of the trail already walked.
  Color get trailWalked => KashiPalette.yellow400;
}

/// The flat tones one stop is drawn in.
class StopTones {
  const StopTones({
    required this.main,
    required this.shade,
    required this.accent,
    required this.detail,
  });

  final Color main;
  final Color shade;
  final Color accent;
  final Color detail;

  StopTones withMain(Color main) =>
      StopTones(main: main, shade: shade, accent: accent, detail: detail);
}

/// Ridges behind the trail, repeated all the way up from the foot of the
/// path, with stars at night.
class PathScenePainter extends CustomPainter {
  const PathScenePainter(this.colors);

  final PathSceneColors colors;

  /// Height of one stretch of landscape: a near and a far ridge.
  static const _stretch = 500.0;
  static const _ridgeHeight = 230.0;

  // Outlines as fractions of the ridge's box, left to right.
  static const _near = [
    Offset(0, .30), Offset(.18, .12), Offset(.34, .26), Offset(.52, 0), //
    Offset(.70, .20), Offset(.86, .08), Offset(1, .22),
  ];
  static const _far = [
    Offset(0, .40), Offset(.22, .10), Offset(.40, .30), Offset(.62, 0), //
    Offset(.80, .25), Offset(1, .12),
  ];

  // Position in a stretch (fractions) and size.
  static const _stars = [
    (Offset(.11, .05), 10.0), (Offset(.85, .03), 6.0), //
    (Offset(.57, .16), 6.0), (Offset(.08, .31), 10.0),
    (Offset(.92, .37), 6.0), (Offset(.40, .74), 6.0),
    (Offset(.88, .93), 10.0), (Offset(.31, .55), 6.0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    for (var bottom = size.height; bottom > 0; bottom -= _stretch) {
      if (colors.isNight) _paintStars(canvas, size.width, bottom - _stretch);
      _paintRidge(canvas, size.width, bottom - _stretch * .5 - _ridgeHeight,
          _far, colors.farRidge);
      _paintRidge(
          canvas, size.width, bottom - _ridgeHeight, _near, colors.nearRidge);
    }
  }

  void _paintStars(Canvas canvas, double width, double top) {
    final paint = Paint()..color = KashiPalette.yellow400.withAlpha(178);
    for (final (at, side) in _stars) {
      canvas.drawPath(
          khatamPath(Size.square(side))
              .shift(Offset(at.dx * width, top + at.dy * _stretch)),
          paint);
    }
  }

  /// Fades into the sky below, so the next stretch starts without an edge.
  void _paintRidge(Canvas canvas, double width, double top,
      List<Offset> outline, Color color) {
    final box = Rect.fromLTWH(0, top, width, _ridgeHeight);
    final path = Path()
      ..addPolygon([
        for (final p in outline)
          Offset(p.dx * width, top + p.dy * _ridgeHeight),
        box.bottomRight,
        box.bottomLeft,
      ], true);
    canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color, color, color.withAlpha(0)],
            stops: const [0, .5, 1],
          ).createShader(box));
  }

  @override
  bool shouldRepaint(PathScenePainter old) => old.colors != colors;
}
