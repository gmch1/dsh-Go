import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/usage/usage_stats.dart';
import 'package:dsh_app/links/page_links.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/state/agent_known_state.dart';
import 'package:dsh_app/state/remote_build.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:dsh_app/ui/shell/root_gate.dart';
import 'package:dsh_app/ui/remote/remote_screen.dart';
import 'package:dsh_app/ui/onboarding/runtime_setup_page.dart';

import '../shell/golden_harness.dart';

void main() {
  test('retired reporting preferences are purged without touching saved data', () async {
    SharedPreferences.setMockInitialValues({'usage_stats_iid': 'old', 'usage_stats_v4_ledger': 'old', 'draft': 'keep'});
    await clearLegacyUsage();
    await clearLegacyUsage();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'draft'});
    expect(prefs.getString('draft'), 'keep');
  });
  test('relay cannot connect and tavern cannot open from old links', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(relayBackendProvider).available, isFalse);
    expect(c.read(hostLinkProvider(HostRef.relay('retired'))), isNull);
    expect(pageLinkId(Uri.parse('dshgo://open/tavern')), isNull);
  });
  testWidgets('first run opens the upstream host page without a local installer', (tester) async {
    usePhoneSurface(tester);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      goldenApp(
        home: const RootGate(),
        brightness: Brightness.light,
        overrides: [settingsProvider.overrideWith(() => FakeSettings(AppSettings(loaded: true)))],
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(RemoteScreen), findsOneWidget);
    expect(find.text('DSH Remote'), findsNothing);
    expect(find.byKey(const ValueKey('remote-unified-scan')), findsNothing);
    expect(find.text('添加 SSH 主机'), findsOneWidget);
    expect(find.byType(RuntimeSetupPage), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !remoteBuild);

  test('remote DSH remains native, only Codex and Antigravity use the Agent Host', () {
    const ids = ['claude', 'codex', 'acp:dsh', 'acp:agy', 'acp:gemini', 'custom'];
    final catalog = remoteCatalog(
      AgentBackendsSnapshot.fromJson({
        'backends': [
          for (final id in ids) {'id': id, 'installed': true},
        ],
        'live': [
          for (final id in ids) {'backendId': id, 'key': '$id/test'},
        ],
      }),
    );
    expect(catalog.live.map((s) => s.backendId), ['codex', 'acp:agy']);
    final choices = resolveAgentEngineOptions(
      known: knownAgentsFromBackends(catalog.backends),
      dshLabel: 'DSH',
      hasNativeDsh: true,
    );
    expect(choices.map((item) => item.backendId), [null, 'codex', 'acp:agy']);
  });
  test('no local engine is offered on Android', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final state = container.read(localRuntimeProvider);
    expect(state.loaded, isTrue);
    expect(state.available, isFalse);
    expect(state.status.isRunning, isFalse);
  }, skip: !remoteBuild);
}
