import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../../../core/utils/app_logger.dart';

/// Asks the browser for real full screen. Browsers allow it only right after
/// a tap, and iPhone browsers not at all: there `requestFullscreen` doesn't
/// exist, and calling it threw inside the video's initState (a grey error
/// box instead of the video). Then the video just fills the page.
void enterBrowserFullscreen() {
  final root = web.document.documentElement;
  if (root == null || web.document.fullscreenElement != null) return;
  if (!(root as JSObject).has('requestFullscreen')) {
    AppLogger.d('No browser full screen here (iPhone); video fills the page');
    return;
  }
  try {
    root.requestFullscreen().toDart.catchError((Object e) {
      AppLogger.d('Browser full screen refused: $e');
      return null;
    });
  } catch (e) {
    // Some browsers throw at once instead of rejecting the promise.
    AppLogger.d('Browser full screen refused: $e');
  }
}

void exitBrowserFullscreen() {
  if (web.document.fullscreenElement == null) return;
  if (!web.document.has('exitFullscreen')) return;
  try {
    web.document.exitFullscreen().toDart.catchError((Object e) {
      AppLogger.d('Leaving browser full screen failed: $e');
      return null;
    });
  } catch (e) {
    AppLogger.d('Leaving browser full screen failed: $e');
  }
}
