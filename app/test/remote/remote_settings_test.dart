import 'package:dsh_app/feel/feel.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/drawer_destination.dart';
import 'package:dsh_app/state/quick_panel_state.dart';
import 'package:dsh_app/state/remote_build.dart';
import 'package:dsh_app/ui/settings/index/settings_pages.dart';
import 'package:dsh_app/ui/settings/search/settings_search.dart';
import 'package:dsh_app/ui/settings/settings_screen.dart';
import 'package:dsh_app/ui/share/share_card.dart';
import 'package:dsh_app/ui/share/share_content.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart';

void main() {
  group('remote settings', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('old shortcuts cannot bring the local engine back', () async {
      SharedPreferences.setMockInitialValues({
        QuickPanelController.itemsKey: ['engine', 'remote'],
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(quickPanelProvider).items, isNot(contains(DrawerDestination.engine)));
      await container.read(quickPanelProvider.notifier).setSwipe(true);
      expect(container.read(quickPanelProvider).items, [DrawerDestination.remote]);
      await container.read(quickPanelProvider.notifier).setItems([
        DrawerDestination.engine,
        DrawerDestination.settings,
      ]);
      expect(container.read(quickPanelProvider).items, [DrawerDestination.settings]);
    });

    test('local pages are hidden from links and search, sounds are searchable', () {
      for (final link in ['engine', 'account', 'phone-files', 'phone']) {
        expect(settingsPageForLink(link), isNull);
      }
      final index = SettingsSearchIndex(
        spots: SettingsIndex.spots,
        features: const [],
        zh: lookupL10n(AppLocale.zhCN),
        en: lookupL10n(AppLocale.en),
      );
      expect(index.search('本机引擎').where((hit) => hit.spot?.opens == SettingsPageId.engine), isEmpty);
      expect(index.search('音效').map((hit) => hit.spot?.id), contains('feel-sounds'));
    });

    test('only the upstream promo QR is omitted', () {
      expect(ShareCard.qrFor(dshGoProjectUrl), isNull);
      expect(ShareCard.qrFor('https://example.org/a'), isNotNull);
    });

    testWidgets('settings sound switch persists without changing haptics', (tester) async {
      usePhoneSurface(tester);
      final saved = Feel.prefs.value;
      addTearDown(() => Feel.prefs.value = saved);
      Feel.prefs.value = const FeelPrefs(sounds: true);
      await tester.pumpWidget(goldenApp(home: const SettingsScreen(), brightness: Brightness.light));
      await tester.pumpAndSettle();
      expect(find.textContaining('本机引擎'), findsNothing);
      final toggle = find.byKey(const ValueKey('settings-sounds'));
      await tester.scrollUntilVisible(toggle, 250, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(Feel.prefs.value.sounds, isFalse);
      expect(Feel.prefs.value.haptics, isTrue);
      expect((await SharedPreferences.getInstance()).getBool('feel.sounds'), isFalse);
    });
  }, skip: !remoteBuild);
}
