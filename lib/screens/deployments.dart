import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/query.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';
import 'deployment.dart';

const _envs = {'': 'All environments', 'production': 'Production', 'preview': 'Preview'};
const _states = {
  '': 'Any status',
  'READY': 'Ready',
  'BUILDING': 'Building',
  'QUEUED': 'Queued',
  'ERROR': 'Error',
  'CANCELED': 'Canceled',
};

class DeploymentsTab extends StatelessWidget {
  const DeploymentsTab({super.key});
  @override
  Widget build(BuildContext context) => const DeploymentList();
}

/// Filterable deployments, for the whole scope or one project.
class DeploymentList extends StatefulWidget {
  const DeploymentList({super.key, this.projectId, this.currentId});
  final String? projectId, currentId;
  @override
  State<DeploymentList> createState() => _DeploymentListState();
}

class _DeploymentListState extends State<DeploymentList> {
  String _env = '', _state = '';

  Future<void> _choose(String title, Map<String, String> options, String now, ValueChanged<String> set) async {
    final v = await pick(context, title, options, selected: now);
    if (v != null && mounted) setState(() => set(v));
  }

  @override
  Widget build(BuildContext context) => Watch<PagedQuery>(
    key: ValueKey('$_env/$_state'),
    create: () => deploymentsQuery(
      projectId: widget.projectId,
      target: _env.isEmpty ? null : _env,
      state: _state.isEmpty ? null : _state,
    ),
    builder: (context, q) => Body(
      storageKey: 'deployments:${widget.projectId}',
      onRefresh: q.refresh,
      onEnd: q.loadMore,
      children: [
        Row(
          children: [
            Expanded(
              child: SelectField(
                value: _envs[_env]!,
                onTap: () => _choose('Environment', _envs, _env, (v) => _env = v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SelectField(
                value: _states[_state]!,
                onTap: () => _choose('Status', _states, _state, (v) => _state = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ...queryState(q, skeleton: const SkeletonList(count: 7, height: 68)),
        if (q.data != null && q.items.isEmpty)
          const Empty(icon: LucideIcons.rocket, title: 'No deployments', text: 'Nothing matches these filters.'),
        if (q.items.isNotEmpty)
          GList(
            children: [
              for (final d in q.items)
                DeploymentRow(
                  Deployment(d),
                  showProject: widget.projectId == null,
                  current: widget.currentId != null && Deployment(d).id == widget.currentId,
                  onTap: () => push<void>(context, DeploymentScreen(id: Deployment(d).id, seed: Deployment(d))),
                ),
            ],
          ),
        if (q.loadingMore)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: Spinner()),
          ),
      ],
    ),
  );
}
