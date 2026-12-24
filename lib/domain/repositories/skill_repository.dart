import 'package:pahlevani/domain/entities/skill/skill.dart';

/// The trainers' skills.
abstract class SkillRepository {
  /// The skills on this device, by id. Never touches the network.
  Future<Map<int, Skill>> getSkills();

  /// Fetches the skills again. Offline, the ones on the device stay.
  Future<void> sync();
}
