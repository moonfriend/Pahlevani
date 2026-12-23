import 'package:pahlevani/domain/entities/training_session/training_item.dart';
import 'package:equatable/equatable.dart';
import 'package:pahlevani/domain/entities/training_session/training_session.dart';
import 'package:pahlevani/presentation/pages/training_session/download_status.dart';

class TrainingSessionsUiModel extends Equatable {
  const TrainingSessionsUiModel({
    required this.trainingSessions,
    required this.downloadStatuses,
    this.sessionItemCounts = const {},
    this.sessionDurations = const {},
    this.sessionItems = const {},
    this.sessionEquipment = const {},
  });

  final List<TrainingSession> trainingSessions;
  final Map<int, DownloadStatus> downloadStatuses;

  /// Number of items (exercises) per session id.
  final Map<int, int> sessionItemCounts;

  /// Total duration in seconds per session id (null entries = duration unknown).
  final Map<int, int> sessionDurations;

  /// Today's items per session. Part of the state so that new reps on a
  /// ladder count as a change even when moves and minutes stay the same.
  final Map<int, List<TrainingItem>> sessionItems;

  /// What each session needs, by name; empty for nothing.
  final Map<int, List<String>> sessionEquipment;

  TrainingSessionsUiModel copyWith({
    List<TrainingSession>? trainingSessions,
    Map<int, DownloadStatus>? downloadStatuses,
    Map<int, int>? sessionItemCounts,
    Map<int, int>? sessionDurations,
    Map<int, List<TrainingItem>>? sessionItems,
    Map<int, List<String>>? sessionEquipment,
  }) {
    return TrainingSessionsUiModel(
      trainingSessions: trainingSessions ?? this.trainingSessions,
      downloadStatuses: downloadStatuses ?? this.downloadStatuses,
      sessionItemCounts: sessionItemCounts ?? this.sessionItemCounts,
      sessionDurations: sessionDurations ?? this.sessionDurations,
      sessionItems: sessionItems ?? this.sessionItems,
      sessionEquipment: sessionEquipment ?? this.sessionEquipment,
    );
  }

  @override
  List<Object?> get props => [
        trainingSessions,
        downloadStatuses,
        sessionItemCounts,
        sessionDurations,
        sessionItems,
        sessionEquipment
      ];
}
