import 'package:flutter/material.dart';

import '../../../core/theme/kashi/kashi_palette.dart';
import '../../../core/theme/kashi/kashi_typography.dart';
import '../../../domain/entities/training_session/movement.dart';
import 'exercise_demo_video_player.dart';

/// A Learn item inside the player: the exercise's learning video, starting by
/// itself, with its cues and a way past it. When the video ends the session
/// goes on by itself.
class LearnView extends StatelessWidget {
  const LearnView({
    super.key,
    required this.topBar,
    required this.movement,
    required this.video,
    required this.maxVideoHeight,
    required this.onDone,
  });

  final Widget topBar;
  final Movement movement;
  final String video;
  final double maxVideoHeight;

  /// [skipped] is false when the video played to its end.
  final void Function({required bool skipped}) onDone;

  static const double _maxWidth = 900;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxWidth),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                topBar,
                const SizedBox(height: 10),
                Expanded(
                  child: ListView(children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: maxVideoHeight),
                        child: ExerciseDemoVideoPlayer(
                          key: ValueKey(video),
                          src: video,
                          autoplay: true,
                          onEnded: () => onDone(skipped: false),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text('LEARN THE MOVE',
                        style: KashiTextStyles.label
                            .copyWith(color: KashiPalette.yellow400)),
                    const SizedBox(height: 4),
                    Text(movement.name,
                        style: KashiTextStyles.heading
                            .copyWith(fontSize: 26, color: Colors.white)),
                    for (final cue in movement.cues)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('• $cue',
                            style: KashiTextStyles.body.copyWith(
                                fontSize: 15, color: KashiPalette.sky300)),
                      ),
                  ]),
                ),
                TextButton(
                  onPressed: () => onDone(skipped: true),
                  style: TextButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      foregroundColor: Colors.white,
                      shape: const RoundedRectangleBorder(
                          side: BorderSide(color: KashiPalette.aqua300))),
                  child: Text('Skip',
                      style: KashiTextStyles.ui
                          .copyWith(fontSize: 16, color: Colors.white)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
