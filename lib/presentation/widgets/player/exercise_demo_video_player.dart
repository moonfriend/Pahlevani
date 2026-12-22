import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'kashi/video_scrub_bar.dart';
import 'passive_video.dart';

/// Standalone demonstration-video player, shared by the ⓘ info page and
/// Learning Mode's pre-track prompt — plays with its own original audio and
/// exposes a visible play/pause control, since in both places it's the only
/// thing making sound (the underlying track audio hasn't started yet).
/// Tap-to-play rather than autoplay, so opening either surface never starts
/// audio the user didn't ask for. A tap also shows a progress bar for a few
/// seconds to skip through the video. A speed button (1× → 1.5× → 2×) lets
/// people get through a long explanation faster.
class ExerciseDemoVideoPlayer extends StatefulWidget {
  const ExerciseDemoVideoPlayer(
      {super.key,
      required this.src,
      this.controlsTop = 8,
      this.autoplay = false,
      this.onEnded});
  final String src;

  /// Starts by itself — for a Learn item, where the user already pressed
  /// Start and the video is the next thing in the session.
  final bool autoplay;

  /// Called once when the video has played to its end. Without it the video
  /// loops.
  final VoidCallback? onEnded;

  /// Distance of the speed button from the top — larger when something sits
  /// above it (the learning card's video toggle).
  final double controlsTop;

  @override
  State<ExerciseDemoVideoPlayer> createState() =>
      _ExerciseDemoVideoPlayerState();
}

class _ExerciseDemoVideoPlayerState extends State<ExerciseDemoVideoPlayer> {
  late final VideoPlayerController _controller;
  bool _ready = false;
  bool _ended = false;

  /// A tap shows the progress bar for a while, so the user can skip.
  bool _showProgress = false;
  Timer? _hideProgress;
  static const _progressVisibleFor = Duration(seconds: 3);

  /// The speeds the button cycles through, starting at normal.
  static const _speeds = [1.0, 1.5, 2.0];
  int _speedIndex = 0;

  @override
  void initState() {
    super.initState();
    _controller = kIsWeb
        ? VideoPlayerController.networkUrl(Uri.parse(widget.src))
        : VideoPlayerController.file(File(widget.src));
    _controller
      ..setLooping(widget.onEnded == null)
      ..addListener(_onTick)
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() => _ready = true);
        if (widget.autoplay) unawaited(_controller.play());
      }).catchError((_) {
        // Corrupt/unreadable local file — fail silently, same convention as
        // the player stage's _ExerciseVideo.
      });
    // A previous version primed the first frame here with a tiny seek right
    // after initialize() — reverted: it left a real window where dispose()
    // (backing out) could tear down the native player while that seek was
    // still in flight on the platform thread, freezing the whole app on
    // some desktop backends. The canvas stays blank until playback starts
    // (matches the pre-existing behavior) until a real thumbnail replaces
    // this placeholder.
  }

  void _onTick() {
    if (!mounted) return;
    if (_controller.value.isCompleted && !_ended) {
      _ended = true;
      widget.onEnded?.call();
    }
    setState(() {});
  }

  void _togglePlay() {
    if (!_ready) return;
    if (_controller.value.isPlaying) {
      _controller.pause();
    } else {
      _controller.play();
    }
    _revealProgress();
  }

  /// The next speed; leaves play/pause as it is.
  void _cycleSpeed() {
    if (!_ready) return;
    setState(() => _speedIndex = (_speedIndex + 1) % _speeds.length);
    _controller.setPlaybackSpeed(_speeds[_speedIndex]);
  }

  void _revealProgress() {
    setState(() => _showProgress = true);
    _hideProgress?.cancel();
    _hideProgress = Timer(_progressVisibleFor, () {
      if (mounted) setState(() => _showProgress = false);
    });
  }

  void _seek(Duration position) {
    _controller.seekTo(position);
    _revealProgress();
  }

  @override
  void dispose() {
    _hideProgress?.cancel();
    _controller.removeListener(_onTick);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: GestureDetector(
        onTap: _togglePlay,
        child: ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_ready)
                FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(
                    width: _controller.value.size.width,
                    height: _controller.value.size.height,
                    child: PassiveVideo(_controller),
                  ),
                )
              else
                const Center(
                  child: CircularProgressIndicator(color: Colors.white70),
                ),
              if (_ready)
                Center(
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: const BoxDecoration(
                        color: Colors.black45, shape: BoxShape.circle),
                    child: Icon(
                        _controller.value.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 32),
                  ),
                ),
              if (_ready)
                Positioned(
                  top: widget.controlsTop,
                  right: 8,
                  child: _SpeedButton(
                    speed: _speeds[_speedIndex],
                    onPressed: _cycleSpeed,
                  ),
                ),
              if (_ready && _showProgress)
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
                      child: VideoScrubBar(
                        position: _controller.value.position,
                        duration: _controller.value.duration,
                        onSeek: _seek,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The playback-speed button: the current speed ("1.5×"); a tap moves on.
class _SpeedButton extends StatelessWidget {
  const _SpeedButton({required this.speed, required this.onPressed});

  final double speed;
  final VoidCallback onPressed;

  String get _label =>
      '${speed == speed.roundToDouble() ? speed.toInt() : speed}×';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Playback speed $_label',
      excludeSemantics: true,
      child: Material(
        color: Colors.black45,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            // A 48px touch target, even though the label is small.
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(
              widthFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(_label,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
