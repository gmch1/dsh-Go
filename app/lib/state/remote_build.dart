import 'dart:io';

import 'package:dsh_client/dsh_client.dart';

/// Android ships without the Linux guest. Native DSH belongs to the remote
/// connection and is independent of the external agent catalog.
bool get remoteBuild => Platform.isAndroid || const bool.fromEnvironment('DSH_REMOTE_TEST');

const remoteAgents = {'codex', 'acp:agy'};

AgentBackendsSnapshot remoteCatalog(AgentBackendsSnapshot snapshot) => AgentBackendsSnapshot(
  backends: snapshot.backends.where((item) => remoteAgents.contains(item.id)).toList(),
  live: snapshot.live.where((item) => remoteAgents.contains(item.backendId)).toList(),
);
