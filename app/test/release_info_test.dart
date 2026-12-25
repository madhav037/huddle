import 'package:flutter_test/flutter_test.dart';
import 'package:huddle/features/update/update_service.dart';

void main() {
  test('tag v0.1.N gives build N and finds the apk asset', () {
    final r = ReleaseInfo.fromJson({
      'tag_name': 'v0.1.42',
      'body': '- Reminders\n',
      'assets': [
        {'name': 'huddle.ipa', 'browser_download_url': 'https://x/ipa'},
        {'name': 'huddle.apk', 'browser_download_url': 'https://x/apk'},
      ],
    })!;
    expect(r.build, 42);
    expect(r.version, '0.1.42');
    expect(r.notes, '- Reminders');
    expect(r.apkUrl, 'https://x/apk');
  });

  test('unparseable tag is ignored; missing assets are fine', () {
    expect(ReleaseInfo.fromJson({'tag_name': 'nightly'}), isNull);
    expect(ReleaseInfo.fromJson({'tag_name': 'v0.1.7'})!.apkUrl, isNull);
  });
}
