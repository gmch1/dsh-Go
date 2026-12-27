import 'package:dsh_app/state/easter_egg_state.dart';
import 'package:dsh_app/whale_island/whale_island_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

void main() {
  test('legacy verification and stats never reach the network', () async {
    var calls = 0;
    final client = WhaleIslandClient(
      client: MockClient((_) async {
        calls++;
        throw StateError('unexpected request');
      }),
    );
    await expectLater(client.claim('test', fishId: 'fixture'), throwsA(isA<WhaleIslandClaimException>()));
    expect(await client.fetchTotalClaimed(), isNull);
    expect(calls, 0);
  });

  test('legacy badges do not inflate the cabinet count', () {
    const state = EasterEggState(badges: {EasterEggBadgeId.stargazer: 1, EasterEggBadgeId.nightWatch: 2});
    expect(state.visibleUnlockedCount, 1);
    expect(EasterEggState.visibleBadges, isNot(contains(EasterEggBadgeId.stargazer)));
  });
}
