import 'package:pahlevani/domain/entities/progression/session_run.dart';

/// The signed-in person's finished workouts with confirmed reps.
abstract class SessionRunRepository {
  /// The runs on this device, sent or not. Never touches the network.
  Future<List<SessionRun>> getRuns();

  /// Keeps [run] on the device, then tries to send it. Offline it is sent
  /// with the next [sync].
  Future<void> save(SessionRun run);

  /// Sends waiting runs, then fetches those from the person's other devices.
  Future<void> sync();
}
