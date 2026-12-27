import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../feel/feel.dart';
import '../../l10n/l10n.dart';
import '../../remote/ssh/agent_host_link.dart';
import '../../state/agent_host_state.dart';
import '../../state/hosts_state.dart';
import '../common/list_page_row.dart';
import '../theme/theme.dart';

String _failureText(L10n l10n, Object error) => switch (error) {
  AgentHostException(kind: AgentHostFailure.noNode) => l10n.agentHostNoNode,
  AgentHostException(kind: AgentHostFailure.oldNode, :final detail) => l10n.agentHostOldNode(detail ?? ''),
  AgentHostException(kind: AgentHostFailure.noShell) => l10n.agentHostNoShell,
  _ => l10n.agentHostFailed,
};

/// The last line the computer printed, where it says more than [_failureText].
String? _failureDetail(Object error) => switch (error) {
  AgentHostException(kind: AgentHostFailure.failed || AgentHostFailure.noShell, :final detail?) when detail.isNotEmpty =>
    detail,
  _ => null,
};

class AgentHostCard extends ConsumerStatefulWidget {
  const AgentHostCard({super.key, required this.host});

  final HostRef host;

  @override
  ConsumerState<AgentHostCard> createState() => _AgentHostCardState();
}

class _AgentHostCardState extends ConsumerState<AgentHostCard> {
  AgentHostController get _controller => ref.read(agentHostProvider(widget.host).notifier);

  Future<void> _setOn(bool on) async {
    Feel.tick();
    await _controller.setOn(on);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final view = ref.watch(agentHostProvider(widget.host));
    if (!view.supported) return const SizedBox.shrink();
    final service = view.service, installed = view.installed;
    final busy = view.work != null;
    // "2.0.0" of "2.0.0+12161200".
    final version = installed?.id.split('+').first ?? '';
    final (status, failed) = switch (view) {
      AgentHostView(work: AgentHostWork.starting) => (l10n.agentHostStarting, false),
      AgentHostView(work: AgentHostWork.stopping) => (l10n.agentHostStopping, false),
      AgentHostView(:final error?) => (_failureText(l10n, error), true),
      _ when !view.on || service == null => (l10n.agentHostUseHint, false),
      _ when service.updating => (l10n.agentHostUpdating, false),
      _ when installed?.failed != null => (l10n.agentHostRolledBack(version), false),
      _ => (l10n.agentHostRunning(version), false),
    };
    final detail = view.error == null ? null : _failureDetail(view.error!);
    return Padding(
      padding: EdgeInsets.only(top: view.on && service != null ? 24 : 0),
      child: ListPageCard(
        title: view.on && service != null ? l10n.agentHostTitle : null,
        children: [
          ListPageRow(
            title: l10n.agentHostUse,
            subtitle: detail == null ? status : '$status\n$detail',
            subtitleMaxLines: detail == null ? 3 : 8,
            subtitleColor: failed ? DshColors.of(context).danger : null,
            trailing: Switch(value: view.on, onChanged: busy ? null : _setOn),
            onTap: busy ? null : () => _setOn(!view.on),
          ),
          if (view.on && view.error != null && !busy)
            ListPageRow(title: l10n.commonRetry, chevron: false, onTap: () => _controller.setOn(true)),
        ],
      ),
    );
  }
}
