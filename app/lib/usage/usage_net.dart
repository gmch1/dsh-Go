import 'package:flutter/services.dart';

import '../state/app_info.dart';

/// Installed package version for the manual update screen. No network I/O.
class UsageDeviceChannel {
  const UsageDeviceChannel([this.channel = const MethodChannel('dsh/usage')]);
  final MethodChannel channel;

  Future<({String app, int build})> read() async {
    final version = await channel.invokeMapMethod<String, Object?>('device');
    return (
      app: version?['versionName'] as String? ?? AppInfo.version.split('+').first,
      build: version?['versionCode'] as int? ?? 0,
    );
  }
}
