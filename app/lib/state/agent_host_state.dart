// The agent host of a computer connected over SSH (docs/design/agent-host.md):
// the phone discovers a preinstalled service and only controls its own connection.
// The phone's own engine and DSH Remote hosts have none.

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../remote/ssh/agent_host_link.dart';
import '../remote/ssh/agent_host_package.dart';
import '../remote/ssh/ssh_link.dart';
import 'agent_backend_state.dart';
import 'app_info.dart';
import 'connection_state.dart';
import 'hosts_state.dart';

/// What is being done to the host, for the line that says so.
enum AgentHostWork { starting, stopping }

@immutable
class AgentHostView {
  const AgentHostView({
    this.supported = false,
    this.on = false,
    this.work,
    this.service,
    this.installed,
    this.error,
  });

  /// The SSH transport supports agent host discovery.
  final bool supported;
  final bool on;

  final AgentHostWork? work;

  /// The host as last seen running.
  final AgentHostService? service;
  final AgentHostInstalled? installed;

  final Object? error;

  AgentHostView copyWith({
    bool? on,
    AgentHostWork? Function()? work,
    AgentHostService? Function()? service,
    AgentHostInstalled? Function()? installed,
    Object? Function()? error,
  }) => AgentHostView(
    supported: supported,
    on: on ?? this.on,
    work: work == null ? this.work : work(),
    service: service == null ? this.service : service(),
    installed: installed == null ? this.installed : installed(),
    error: error == null ? this.error : error(),
  );
}

/// Used only by the upstream desktop launcher.
final agentHostPackageProvider = FutureProvider<AgentHostPackage>(
  (ref) => AgentHostPackage.load(rootBundle, id: AppInfo.version),
);

class AgentHostController extends Notifier<AgentHostView> {
  AgentHostController(this.host);

  final HostRef host;
  AgentHostLink? _link;

  /// This phone's choice; null until it has made one.
  bool? _wanted;
  Future<void>? _loaded;
  Future<DshConnection?>? _connecting;

  /// Looked once, with no choice made here, and found none.
  bool _absent = false;
  SshHostLink? _ssh;

  String get _onKey => 'agent_host.on.${host.id}';

  @override
  AgentHostView build() {
    final link = ref.watch(hostLinkProvider(host));
    if (link is! SshHostLink) return const AgentHostView();
    final hostLink = _link = AgentHostLink(() => link.transport);
    _ssh = link;
    _connecting = null;
    _absent = false;
    ref.onDispose(() {
      _link = null;
      _ssh = null;
      unawaited(hostLink.close());
    });
    _loaded = _load();
    return const AgentHostView(supported: true);
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      _wanted = prefs.getBool(_onKey);
      state = state.copyWith(on: _wanted ?? false);
    } catch (_) {
      // Unreadable: as on a phone that has made no choice yet.
    }
  }

  Future<void> _save(String key, bool value) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(key, value);
    } catch (_) {
      // The choice holds until the app closes.
    }
  }

  /// Where this computer's agents are; null when it is off here, and DSH's
  /// bridge is asked instead. Only the host administrator manages the service.
  Future<DshConnection?> connect() async {
    final link = _link;
    if (link == null) return null;
    await _loaded;
    if (!ref.mounted || _wanted == false || _wanted == null && _absent && _ssh?.hasDsh == true) return null;
    return link.connection ?? await (_connecting ??= _bringUp(link).whenComplete(() => _connecting = null));
  }

  Future<DshConnection?> _bringUp(AgentHostLink link) async {
    try {
      final (:installed, :service) = await link.find();
      if (!_current(link) || _wanted == false) {
        await link.disconnect();
        return null;
      }
      // An optional host can fall back to the DSH bridge. Agent-only connections must report an offline host.
      if (_wanted == null && service == null && _ssh?.hasDsh == true) {
        _absent = true;
        state = state.copyWith(installed: () => installed);
        return null;
      }
      if (service == null) {
        throw const DshTransportException('Agent Host is offline. Start it on the computer.');
      }
      state = state.copyWith(
        on: true,
        work: () => null,
        error: () => null,
        service: () => service,
        installed: () => installed,
      );
      return link.connection;
    } catch (error) {
      if (_current(link)) state = state.copyWith(work: () => null, service: () => null, error: () => error);
      // What the callers of an agent request know how to take.
      if (error is DshException) rethrow;
      throw DshTransportException('agent host: $error');
    }
  }

  bool _current(AgentHostLink link) => ref.mounted && identical(link, _link);

  /// Reads the running host again (its page is on screen).
  Future<void> refresh() async {
    final link = _link;
    if (link?.connection == null) return;
    try {
      final service = await link!.service();
      if (_current(link)) state = state.copyWith(service: () => service);
    } catch (_) {
      // Restarting, or the connection dropped: the next request brings it back.
    }
  }

  Future<void> setOn(bool on) async {
    final link = _link;
    await _loaded;
    if (link == null || !_current(link) || state.work != null) return;
    _wanted = on;
    state = state.copyWith(
      on: on ? true : null,
      work: () => on ? AgentHostWork.starting : AgentHostWork.stopping,
      error: () => null,
    );
    await _save(_onKey, on);
    if (!_current(link)) return;
    if (on) {
      link.forget();
      await connect().then((_) {}, onError: (_) {}); // in [AgentHostView.error]
    } else {
      // Never stop an external service or disconnect another phone.
      await link.disconnect();
      if (!_current(link)) return;
      state = state.copyWith(on: false, service: () => null, work: () => null);
    }
    _agentsChanged();
  }

  void _agentsChanged() {
    if (ref.mounted) ref.read(agentBackendsRefreshProvider.notifier).refresh();
  }
}

final agentHostProvider = NotifierProvider.autoDispose.family<AgentHostController, AgentHostView, HostRef>(
  AgentHostController.new,
);
