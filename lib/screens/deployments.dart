import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';
import 'deployment.dart';

const _envs = {'': 'All', 'production': 'Production', 'preview': 'Preview'};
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
  const DeploymentList({super.key, this.projectId, this.currentId, this.env = ""});
  final String env;
  final String? projectId, currentId;
  @override
  State<DeploymentList> createState() => _DeploymentListState();
}

class _DeploymentListState extends State<DeploymentList> {
  late String _env = widget.env;
  String _state = '', _branch = '';

  Future<void> _filters() async {
    final branch = TextEditingController(text: _branch);
    await sheet<void>(
      context,
      'Filter deployments',
      (_) => StatefulBuilder(
        builder: (c, set) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Status', style: sans(13, color: c.g.muted)),
            const SizedBox(height: 8),
            Chips<String>(options: _states, selected: {_state}, onTap: (v) => set(() => _state = v)),
            const SizedBox(height: 18),
            GInput(controller: branch, label: 'Branch', hint: 'Any branch', monospace: true),
            const SizedBox(height: 20),
            GButton(
              'Show deployments',
              kind: Kind.primary,
              expand: true,
              onTap: () {
                _branch = branch.text.trim();
                Navigator.pop(c);
              },
            ),
            const SizedBox(height: 8),
            GButton(
              'Clear filters',
              expand: true,
              onTap: () {
                _branch = '';
                _state = '';
                Navigator.pop(c);
              },
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(gutter, 12, gutter - 6, 4),
        child: Row(
          children: [
            Expanded(
              child: Segments<String>(options: _envs, value: _env, onTap: (v) => setState(() => _env = v)),
            ),
            const SizedBox(width: 2),
            IconBtn(
              LucideIcons.listFilter,
              label: 'Filter by status or branch',
              size: 19,
              color: _state.isEmpty && _branch.isEmpty ? context.g.muted : context.g.blue,
              onTap: _filters,
            ),
          ],
        ),
      ),
      Expanded(child: _list(context)),
    ],
  );

  Widget _list(BuildContext context) => Watch<PagedQuery>(
    key: ValueKey('$_env/$_state/$_branch'),
    create: () => deploymentsQuery(
      projectId: widget.projectId,
      target: _env.isEmpty ? null : _env,
      state: _state.isEmpty ? null : _state,
      branch: _branch.isEmpty ? null : _branch,
    ),
    builder: (context, q) {
      final g = context.g, all = q.items.map(Deployment.new).toList();
      // What is still running comes first; the rest is grouped by day.
      final groups = <String, List<Deployment>>{};
      for (final d in all) {
        (groups[d.active ? 'In progress' : dayName(d.created)] ??= []).add(d);
      }
      final names = groups.keys.toList();
      if (names.remove('In progress')) names.insert(0, 'In progress');
      return Body(
        top: 8,
        storageKey: 'deployments:${widget.projectId}',
        onRefresh: q.refresh,
        onEnd: q.loadMore,
        children: [
          if (_state.isNotEmpty || _branch.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 8,
                children: [
                  if (_state.isNotEmpty)
                    GButton(
                      _states[_state]!,
                      small: true,
                      icon: LucideIcons.x,
                      onTap: () => setState(() => _state = ''),
                    ),
                  if (_branch.isNotEmpty)
                    GButton(_branch, small: true, icon: LucideIcons.x, onTap: () => setState(() => _branch = '')),
                ],
              ),
            ),
          const SizedBox(height: 4),
          ...queryState(q, skeleton: const SkeletonList(count: 7, height: 68)),
          if (q.data != null && all.isEmpty)
            const Empty(icon: LucideIcons.rocket, title: 'No deployments', text: 'Nothing matches these filters.'),
          for (final n in names) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      n,
                      style: sans(13, w: FontWeight.w600, color: g.fg),
                    ),
                  ),
                  if (groups[n]!.where((d) => d.state == 'ERROR').length case final int bad when bad > 0)
                    Text('$bad failed', style: sans(12, color: g.red)),
                ],
              ),
            ),
            GList(
              children: [
                for (final d in groups[n]!)
                  DeploymentRow(
                    d,
                    key: ValueKey(d.id),
                    showProject: widget.projectId == null,
                    current: widget.currentId != null && d.id == widget.currentId,
                    onTap: () => push<void>(context, DeploymentScreen(id: d.id, seed: d)),
                  ),
              ],
            ),
          ],
          if (q.loadingMore)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: Spinner()),
            ),
        ],
      );
    },
  );
}
