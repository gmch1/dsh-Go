// Whether this phone uses a computer's agent host, over the real thing
// (support/local_computer.dart).

@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/remote/ssh/agent_host_package.dart';
import 'package:dsh_app/remote/ssh/ssh_link.dart';
import 'package:dsh_app/remote/ssh/ssh_transport.dart';
import 'package:dsh_app/state/agent_host_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/agent_host_sources.dart';
import 'support/local_computer.dart';

class _LocalSsh extends LocalComputer {
  _LocalSsh(super.home);
  final _done = Completer<void>();
  @override
  bool get isClosed => _done.isCompleted;
  @override
  Future<void> get done => _done.future;
  @override
  void close() {
    if (!isClosed) _done.complete();
  }
}

class _Link extends SshHostLink {
  _Link(this._computer, SshDshMode mode)
    : super(
        config: SshHostConfig(id: 'ssh-1', name: 'pc', host: 'pc', user: 'me', dshMode: mode),
        loadSecrets: () async => const SshSecrets(),
      );
  final LocalComputer _computer;
  @override
  Future<SshTransport> get transport async => _computer;
}

void main() {
  const host = HostRef.ssh('ssh-1');
  final files = agentHostSources();
  late LocalComputer computer;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    computer = _LocalSsh(Directory.systemTemp.createTempSync('agent host '));
  });

  /// A phone with the app version [id] of the host, connected to the computer.
  ({AgentHostController controller, AgentHostView Function() view}) phone(String id, {SshDshMode mode = SshDshMode.managed}) {
    final container = ProviderContainer(
      overrides: [
        hostLinkProvider.overrideWith((ref, host) => _Link(computer, mode)),
        agentHostPackageProvider.overrideWith(
          (ref) async => AgentHostPackage(id: id, files: {...files, 'lib/id.js': Uint8List.fromList(id.codeUnits)}),
        ),
      ],
    );
    container.listen(agentHostProvider(host), (_, _) {});
    addTearDown(container.dispose);
    return (
      controller: container.read(agentHostProvider(host).notifier),
      view: () => container.read(agentHostProvider(host)),
    );
  }

  test('attach-only and agents-only SSH hosts both support the agent host', () async {
    final attached = phone('2.0.0+5', mode: SshDshMode.attachOnly);
    expect(attached.view().supported, isTrue);
    expect(await attached.controller.connect(), isNull, reason: 'not opted in and none running');
    expect(computer.scripts, 1, reason: 'probed once without installing');

    final agentsOnly = phone('2.0.0+5', mode: SshDshMode.none);
    expect(agentsOnly.view().supported, isTrue);
    await computer.discard();
  });

  test('a newer phone only attaches and disconnects, leaving the private service intact', () async {
    final root = '${computer.home.path}/.dsh-go';
    final service = await Process.start('node', [
      '../runtime/agent-host/bin/private-host.js', '--port', '0', '--data-root', '$root/agents',
    ], environment: {'HOME': computer.home.path});
    try {
      await service.stdout.first.timeout(const Duration(seconds: 10));
      final state = File('$root/host/state.json')..createSync(recursive: true);
      final old = jsonEncode({'current': {'id': '1.0.0+1', 'hash': '0123456789abcdef'}});
      state.writeAsStringSync(old);
      SharedPreferences.setMockInitialValues({'agent_host.auto_update.ssh-1': true});
      final client = phone('99.0.0+1', mode: SshDshMode.none);
      expect(await client.controller.connect(), isNotNull);
      await client.controller.setOn(false);
      expect(await client.controller.connect(), isNull);
      await client.controller.setOn(true);
      expect(client.view().service, isNotNull);
      expect(state.readAsStringSync(), old);
      expect(computer.scripts, 2);
    } finally {
      service.kill();
      await service.exitCode.timeout(const Duration(seconds: 10));
      await computer.discard();
    }
  }, skip: missingForAgentHost());

  for (final expired in [false, true]) {
    test('saved SSH still lists independent engines when DSH is ${expired ? "unauthorized" : "offline"}', () async {
      final dsh = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = dsh.port;
      if (expired) {
        dsh.listen((request) async {
          request.response.statusCode = 401;
          await request.response.close();
        });
      } else {
        await dsh.close(force: true);
      }
      final service = await Process.start('node', [
        '../runtime/agent-host/bin/private-host.js', '--port', '0', '--data-root', '${computer.home.path}/.dsh-go/agents',
      ], environment: {'HOME': computer.home.path});
      final container = ProviderContainer(overrides: [
        secretStoreProvider.overrideWithValue(MemorySecretStore()),
        networkKicksProvider.overrideWithValue(const Stream.empty()),
        sshTransportFactoryProvider.overrideWithValue((params, verify) async => computer),
      ]);
      try {
        await service.stdout.first.timeout(const Duration(seconds: 10));
        final hosts = container.read(hostsProvider.notifier);
        await hosts.ready;
        await hosts.saveSsh(
          SshHostConfig(id: host.id, name: 'test', host: 'pc', user: 'me',
              dshMode: SshDshMode.attachOnly, remotePort: port),
          secrets: const SshSecrets(password: 'pw', attachToken: 'expired'),
        );
        container.listen(remoteConnectionProvider(host), (_, _) {});
        final connection = (await container.read(remoteConnectionProvider(host).future))!;
        expect(connection.hasDsh, isFalse);
        final catalog = await connection.client.agentBackends(mode: 'fast');
        expect(catalog.backends.map((b) => b.id), containsAll(['codex', 'acp:agy']));
        expect(computer.isClosed, isFalse);
      } finally {
        container.dispose();
        if (expired) await dsh.close(force: true);
        service.kill();
        await service.exitCode.timeout(const Duration(seconds: 10));
        await computer.discard();
      }
    }, skip: missingForAgentHost());
  }

  for (final autoUpdate in [true, false]) {
    test('offline host never installs or starts a package (legacy autoUpdate=$autoUpdate)', () async {
      SharedPreferences.setMockInitialValues({'agent_host.auto_update.ssh-1': autoUpdate});
      final client = phone('99.0.0+1', mode: SshDshMode.none);
      await expectLater(client.controller.connect(), throwsA(isA<DshTransportException>()));
      expect(computer.scripts, 1);
      expect(Directory('${computer.home.path}/.dsh-go/host').existsSync(), isFalse);
      await client.controller.setOn(false);
      expect(await client.controller.connect(), isNull);
      expect(computer.scripts, 1);
      await computer.discard();
    });
  }
}
