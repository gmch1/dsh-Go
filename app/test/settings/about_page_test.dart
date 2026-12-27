import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/update_state.dart';
import 'package:dsh_app/ui/settings/about_page.dart';
import 'package:dsh_app/ui/settings/settings_widgets.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_app/update/version.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/test_fonts.dart';

class _FixedUpdate extends AppUpdateController {
  @override
  AppUpdateState build() => const AppUpdateState(current: AppVersion(2, 3, 3, preRelease: ['rc1'], build: 42));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() => AppLocale.use(AppLocale.zhCN));

  Future<void> pump(
    WidgetTester tester, {
    Locale locale = AppLocale.zhCN,
    Brightness brightness = Brightness.light,
    double scale = 1,
  }) async {
    AppLocale.use(locale);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appUpdateProvider.overrideWith(_FixedUpdate.new)],
        child: MaterialApp(
          theme: withTestFonts(buildLightTheme()),
          darkTheme: withTestFonts(buildDarkTheme()),
          themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
          locale: locale,
          supportedLocales: AppLocale.supported,
          localizationsDelegates: L10n.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const AboutPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final locale in AppLocale.supported) {
    for (final brightness in Brightness.values) {
      testWidgets('About retains credits and licenses without promotions in $locale $brightness', (tester) async {
        await pump(tester, locale: locale, brightness: brightness, scale: 1.3);
        final l10n = lookupL10n(locale);
        expect(find.text('2.3.3-rc1 (42)'), findsOneWidget);
        expect(find.text(l10n.hubSettingsLicenses), findsOneWidget);
        expect(find.text('ccch1mneyyy'), findsOneWidget);
        expect(find.byKey(const ValueKey('settings-star')), findsNothing);
        expect(find.text(l10n.updateCheck), findsNothing);
        expect(find.text(l10n.updateAutoCheck), findsNothing);
        expect(find.textContaining('GitHub'), findsNothing);
        expect(find.byKey(const ValueKey('stargazer-plaque-card')), findsNothing);
        expect(find.byType(SettingsTile), findsNWidgets(3));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
