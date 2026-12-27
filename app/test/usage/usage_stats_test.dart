import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no mobile analytics reporter or install ping remains', () {
    const forbidden = [
      '/api/usage/',
      '/api/market/v1/install',
      'DSH_USAGE_ENDPOINT',
      'usageStatsProvider',
      'usageHttpProvider',
      'reportInstall(',
    ];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final code = file.readAsStringSync();
      for (final marker in forbidden) {
        expect(code, isNot(contains(marker)), reason: '${file.path}: $marker');
      }
    }
  });
}
