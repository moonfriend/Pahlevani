import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/presentation/pages/shell/main_tabs.dart';

void main() {
  test('the tabs are Home, Path, Library, Profile', () {
    expect(
        mainTabs().map((t) => t.label), ['Home', 'Path', 'Library', 'Profile']);
  });
}
