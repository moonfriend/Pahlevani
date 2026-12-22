import 'package:flutter_test/flutter_test.dart';
import 'package:pahlevani/domain/entities/download/download_plan.dart';
import 'package:pahlevani/domain/usecases/download/tier_on_device.dart';

DownloadPlan plan(List<String> urls) => DownloadPlan(
    [for (final u in urls) DownloadFile(u, DownloadFileKind.audio)]);

void main() {
  final plans = {
    DownloadTier.audio: plan(['a']),
    DownloadTier.followAlong: plan(['a', 'v']),
    DownloadTier.educational: plan(['a', 'v', 'e']),
  };

  test('nothing on the device → no tier', () {
    expect(tierOnDevice(plans, {}), isNull);
  });

  test('the audio files only → audio', () {
    expect(tierOnDevice(plans, {'a'}), DownloadTier.audio);
  });

  test('a higher tier counts only when the lower ones are complete', () {
    expect(tierOnDevice(plans, {'v', 'e'}), isNull);
  });

  test('a tier that adds nothing is complete with the one below', () {
    final noEducational = {
      ...plans,
      DownloadTier.educational: plan(['a', 'v']),
    };
    expect(tierOnDevice(noEducational, {'a', 'v'}), DownloadTier.educational);
  });
}
