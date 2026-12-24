import 'package:pahlevani/domain/entities/performed_session/performed_session.dart';

/// What the signed-in person did, session by session.
abstract class PerformedSessionRepository {
  /// The sessions on this device, sent or not. Never touches the network.
  Future<List<PerformedSession>> getSessions();

  /// Keeps [session] on the device, then tries to send it. Offline it is
  /// sent with the next [sync].
  Future<void> save(PerformedSession session);

  /// Sends waiting sessions, then fetches those from the person's other
  /// devices.
  Future<void> sync();
}
