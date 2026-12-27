import 'package:dsh_app/usage/usage_net.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('manual update check consumes the version only, including on older native bridges', () async {
    const channel = MethodChannel('test/version');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'device');
      return {'versionName': '2.3.3', 'versionCode': 123, 'maker': 'ignored', 'model': 'ignored'};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect(await const UsageDeviceChannel(channel).read(), (app: '2.3.3', build: 123));
  });
}
