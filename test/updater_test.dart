import 'package:flutter_test/flutter_test.dart';
import 'package:yolo_test/core/updater.dart';

void main() {
  test('versions compare by number, not by text', () {
    expect(versionOlder('0.1.1', '0.1.2'), isTrue);
    expect(versionOlder('0.1.2', '0.1.2'), isFalse);
    expect(versionOlder('0.1.10', '0.1.9'), isFalse);
    expect(versionOlder('0.9.0', '1.0.0'), isTrue);
    expect(versionOlder('0.1.2+7', 'v0.1.2'), isFalse);
  });

  test('a GitHub release gives the version and the APK', () {
    final u = UpdateInfo.fromRelease({
      'tag_name': 'v0.1.2',
      'html_url': 'https://github.com/x/y/releases/tag/v0.1.2',
      'assets': [
        {'name': 'yolo-test-0.1.2.aab', 'browser_download_url': 'https://x/aab', 'size': 1},
        {'name': 'yolo-test-0.1.2.apk', 'browser_download_url': 'https://x/apk', 'size': 52091569, 'digest': 'sha256:abc'},
      ],
    })!;
    expect(u.version, '0.1.2');
    expect(u.apkUrl, 'https://x/apk');
    expect(u.size, 52091569);
    expect(u.sha256, 'abc');
    expect(UpdateInfo.fromRelease({'tag_name': 'v0.2.0', 'assets': []})!.apkUrl, isNull);
    expect(UpdateInfo.fromRelease({'message': 'Not Found'}), isNull);
  });
}
