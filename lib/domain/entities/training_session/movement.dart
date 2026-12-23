import 'package:equatable/equatable.dart';
import 'package:pahlevani/domain/entities/training_session/move_variation.dart';

class MovementMedia {
  final String type; // 'video' | 'photo' | 'none'
  final String? src;
  final String? poster;

  /// "Sarzarb"/main-beat timestamp (ms) in the video, for video/audio sync.
  /// Only meaningful when type == 'video'. Null = no anchor set.
  final int? videoAnchorMs;

  const MovementMedia(
      {required this.type, this.src, this.poster, this.videoAnchorMs});

  static const none = MovementMedia(type: 'none');

  bool get hasAsset =>
      (type == 'video' || type == 'photo') && src != null && src!.isNotEmpty;
}

/// Where a movement stands among the easier and harder versions of one move.
class FamilyPlace extends Equatable {
  const FamilyPlace(
      {required this.id, required this.position, required this.isMain});

  final int id;

  /// Lower is easier.
  final int position;

  /// The version that stands for the family.
  final bool isMain;

  @override
  List<Object?> get props => [id, position, isMain];
}

class Movement {
  final int id;
  final String name;
  final String? titleFa;
  final String? audioFileUrl;
  final int repetitionsDefault;
  final int? durationSeconds;
  final MovementMedia media;

  /// Long-form description for the move's info page (from `movement_info`).
  final String? description;

  /// Demonstration video URL for the info page (from `movement_info`).
  final String? videoUrl;

  /// "Sarzarb"/main-beat timestamp (ms) in this exercise's audio recording,
  /// for video/audio sync. Null = no anchor set.
  final int? audioAnchorMs;

  /// The movement's rhythm/category (movement.type_id) — null until a
  /// maintainer curates it via admin.py. Used to resolve a
  /// MovementAudioTrack for the athlete's chosen Morshed. There is no more
  /// per-exercise fallback — when resolution comes up empty (uncurated
  /// movement, or no recordings yet), [audioFileUrl] and the other
  /// audio-shaped fields below stay null.
  final int? movementTypeId;

  /// Up to 3 "pay attention to" points, shown in the player and the
  /// learning card (`movement_info.cues`). Empty when none are entered.
  final List<String> cues;

  /// Numbered how-to steps for the learning card. Empty when none.
  final List<String> steps;

  /// Lighter → harder variants, lightest first. Empty when none.
  final List<MoveVariation> variations;

  /// What doing this move needs, by name. Empty when nothing.
  final List<String> equipment;

  /// Null for a move without easier or harder versions.
  final FamilyPlace? family;

  const Movement({
    required this.id,
    required this.name,
    this.titleFa,
    this.audioFileUrl,
    this.repetitionsDefault = 1,
    this.durationSeconds,
    this.media = MovementMedia.none,
    this.description,
    this.videoUrl,
    this.audioAnchorMs,
    this.movementTypeId,
    this.cues = const [],
    this.steps = const [],
    this.variations = const [],
    this.equipment = const [],
    this.family,
  });

  /// Whether there is anything to learn this move from: a video (the
  /// follow-along demo or an educational one) or explanation text. Only
  /// such moves get a learning card in Learning mode and the Library.
  bool get hasLearningContent =>
      (media.type == 'video' && media.hasAsset) ||
      (videoUrl?.isNotEmpty ?? false) ||
      (description?.trim().isNotEmpty ?? false) ||
      steps.isNotEmpty;

  /// Whether the move has an educational video. Only such moves get a
  /// learning break in Learning mode, and they lead the Library.
  bool get hasLearningVideo => videoUrl?.isNotEmpty ?? false;
}
