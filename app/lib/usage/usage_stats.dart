import 'package:shared_preferences/shared_preferences.dart';

/// Delete only the retired usage reporter's state. This never reads the
/// contents of a ledger, and preserves chat history and local usage displays.
Future<void> clearLegacyUsage() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final stale = prefs.getKeys().where((key) => key.startsWith('usage_stats_')).toList();
    for (final key in stale) {
      await prefs.remove(key);
    }
  } catch (_) {
    // Retry at the next launch if storage is temporarily unavailable.
  }
}
