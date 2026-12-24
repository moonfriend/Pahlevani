import 'package:equatable/equatable.dart';
import 'package:pahlevani/domain/entities/skill/skill_progress.dart';

/// How far someone is with one class of a stop on the Path.
class ClassProgress extends Equatable {
  const ClassProgress({
    required this.timesDone,
    required this.timesAsked,
    this.skills = const [],
  });

  /// Completed sessions of the class that were started from this stop.
  final int timesDone;
  final int timesAsked;

  /// The skills trained in the class, wherever they were trained.
  final List<SkillProgress> skills;

  /// Done often enough, and every skill in it reached its last standard.
  bool get isFinished =>
      timesDone >= timesAsked && skills.every((s) => s.goalReached);

  @override
  List<Object?> get props => [timesDone, timesAsked, skills];
}
