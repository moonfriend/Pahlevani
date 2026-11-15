import 'dart:async';

import 'package:flutter/widgets.dart';

/// Resolves once the app is in the foreground (resumed or inactive).
///
/// Android blocks a backgrounded app's network, so work that needs the
/// network (a download retry) waits here instead of failing again.
Future<void> waitUntilAppInForeground() async {
  bool inForeground() {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || // before the first frame
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
  }

  if (inForeground()) return;
  final resumed = Completer<void>();
  final listener = AppLifecycleListener(onResume: () {
    if (!resumed.isCompleted) resumed.complete();
  });
  try {
    await resumed.future;
  } finally {
    listener.dispose();
  }
}
