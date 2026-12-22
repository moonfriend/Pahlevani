@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/presentation/widgets/player/fullscreen/browser_fullscreen_web.dart';

/// iPhone browsers (all WebKit) have no element full screen: there,
/// `requestFullscreen` is simply missing. Asking for full screen must then
/// do nothing — a throw in the video's initState left a grey error box.
/// Run with: flutter test --platform chrome test/web/
void main() {
  test('a browser without requestFullscreen (iPhone) does not throw', () {
    final proto = globalContext['Element'] as JSObject;
    final elementProto = proto['prototype'] as JSObject;
    final saved = elementProto['requestFullscreen'];
    elementProto.delete('requestFullscreen'.toJS);
    addTearDown(() => elementProto['requestFullscreen'] = saved);

    expect(enterBrowserFullscreen, returnsNormally);
    expect(exitBrowserFullscreen, returnsNormally);
  });
}
