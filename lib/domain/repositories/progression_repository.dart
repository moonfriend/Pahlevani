import 'package:pahlevani/domain/entities/progression/progression.dart';

/// The trainers' ladders.
abstract class ProgressionRepository {
  /// The ladders on this device, by id. Never touches the network.
  Future<Map<int, Progression>> getLadders();

  /// Fetches the ladders again. Offline, the ones on the device stay.
  Future<void> sync();
}
