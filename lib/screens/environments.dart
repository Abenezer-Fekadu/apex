import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';
import 'deployment.dart';
import 'deployments.dart';

const _match = {'equals': 'is exactly', 'startsWith': 'starts with', 'endsWith': 'ends with'};

/// Production, Preview, Development and any custom environments, each with what it is running.
class EnvironmentsScreen extends StatelessWidget {
  const EnvironmentsScreen(this.project, {super.key});
  final Project project;
  String get _key => 'environments:${project.id}';

  Future<void> _edit(BuildContext context, [Json? e]) async {
    final slug = TextEditingController(text: '${e?['slug'] ?? ''}');
    final about = TextEditingController(text: '${e?['description'] ?? ''}');
    final m = e?['branchMatcher'] as Map?;
    final branch = TextEditingController(text: '${m?['pattern'] ?? ''}');
    var type = '${m?['type'] ?? 'equals'}', from = '';
    final ok = await sheet<Object>(
      context,
      e == null ? 'New environment' : 'Edit ${e['slug']}',
      (_) => StatefulBuilder(
        builder: (c, set) => ActionForm(
          button: e == null ? 'Create environment' : 'Save',
          enabled: RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(slug.text.trim()),
          run: () {
            final body = {
              'slug': slug.text.trim(),
              'description': about.text.trim(),
              if (branch.text.trim().isNotEmpty) 'branchMatcher': {'type': type, 'pattern': branch.text.trim()},
              if (from.isNotEmpty) 'copyEnvVarsFrom': from,
            };
            final path = '/v9/projects/${project.id}/custom-environments';
            return e == null ? session.api!.post(path, body: body) : session.api!.patch('$path/${e['id']}', body: body);
          },
          children: [
            GInput(controller: slug, label: 'Name', hint: 'staging', monospace: true, onChanged: (_) => set(() {})),
            GInput(controller: about, label: 'Description (optional)'),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Deploy when the branch name', style: sans(13, color: c.g.muted)),
                const SizedBox(height: 8),
                Segments<String>(options: _match, value: type, onTap: (v) => set(() => type = v)),
                const SizedBox(height: 8),
                GInput(controller: branch, hint: 'staging', monospace: true),
              ],
            ),
            if (e == null)
              SelectField(
                label: 'Copy variables from',
                value: from.isEmpty ? 'Nothing' : stateLabel(from.toUpperCase()),
                onTap: () async {
                  final v = await pick(c, 'Copy variables from', const {
                    '': 'Nothing',
                    'production': 'Production',
                    'preview': 'Preview',
                    'development': 'Development',
                  }, selected: from);
                  if (v != null) set(() => from = v);
                },
              ),
          ],
        ),
      ),
      description: e == null ? 'A place between preview and production, with its own domains and variables.' : null,
    );
    if (ok == null || !context.mounted) return;
    toast(context, 'Saved');
    session.cache.invalidate(_key);
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: 'Environments',
    subtitle: project.name,
    actions: [IconBtn(LucideIcons.plus, label: 'New environment', onTap: () => _edit(context))],
    body: Watch<Query<Json>>(
      create: () {
        final api = session.api!;
        return Query<Json>(
          session.cache,
          _key,
          () async => Json.from(await api.get('/v9/projects/${project.id}/custom-environments') as Map),
        );
      },
      builder: (context, q) {
        final custom = listOf(q.data?['environments']);
        final total = (q.data?['accountLimit'] as Map?)?['total'];
        void deployments(String target) => push<void>(
          context,
          Screen(
            title: '${stateLabel(target.toUpperCase())} deployments',
            subtitle: project.name,
            body: DeploymentList(projectId: project.id, env: target, currentId: project.production?.id),
          ),
        );
        return Body(
          onRefresh: q.refresh,
          children: [
            _EnvCard(
              icon: LucideIcons.globe,
              name: 'Production',
              about: 'Your live site, from the ${project.productionBranch} branch',
              latest: project.production,
              project: project,
              onTap: () => deployments('production'),
            ),
            _EnvCard(
              icon: LucideIcons.gitPullRequest,
              name: 'Preview',
              about: 'Every other branch and pull request',
              project: project,
              onTap: () => deployments('preview'),
            ),
            const _EnvCard(
              icon: LucideIcons.squareTerminal,
              name: 'Development',
              about: 'Variables for running the project on your computer',
            ),
            Section(
              'Custom',
              trailing: total == null
                  ? null
                  : Text('${custom.length} of $total used', style: sans(13, color: context.g.muted)),
            ),
            if (q.data == null && q.error == null) const Skeleton(height: 96, radius: 14),
            if (q.error != null)
              refused(q.error!)
                  ? Locked('Custom environments need a Pro or Enterprise plan.', detail: messageOf(q.error!))
                  : ErrorNote(q.error!, onRetry: q.refresh),
            if (q.data != null && custom.isEmpty)
              Empty(
                icon: LucideIcons.layers,
                title: 'No custom environments',
                text: 'Add one for staging or QA. They are included with Pro and Enterprise.',
                action: GButton('New environment', kind: Kind.primary, onTap: () => _edit(context)),
              ),
            for (final e in custom)
              _EnvCard(
                icon: LucideIcons.layers,
                name: '${e['slug']}',
                about: [
                  if ('${e['description'] ?? ''}'.isNotEmpty) '${e['description']}',
                  if (e['branchMatcher'] is Map)
                    'Branch ${_match[e['branchMatcher']['type']]} ${e['branchMatcher']['pattern']}'
                  else
                    'No branch connected',
                ].join('. '),
                domains: [for (final d in listOf(e['domains'])) '${d['name']}'],
                onTap: () => menu(context, '${e['slug']}', [
                  MenuAction(LucideIcons.pencil, 'Edit', () => _edit(context, e)),
                  for (final d in listOf(e['domains']))
                    MenuAction(LucideIcons.externalLink, 'Open ${d['name']}', () => openUrl(context, '${d['name']}')),
                  MenuAction(LucideIcons.trash2, 'Delete environment', danger: true, () async {
                    final ok = await confirm(
                      context,
                      title: 'Delete ${e['slug']}?',
                      text: 'Its domains stop pointing at this project. Variables used only by it stay until you delete them.',
                      button: 'Delete environment',
                      danger: true,
                      typeToConfirm: '${e['slug']}',
                      done: 'Environment deleted',
                      run: () => session.api!.delete(
                        '/v9/projects/${project.id}/custom-environments/${e['id']}',
                        body: const <String, Object?>{},
                      ),
                    );
                    if (ok) session.cache.invalidate(_key);
                  }),
                ]),
              ),
          ],
        );
      },
    ),
  );
}

class _EnvCard extends StatelessWidget {
  const _EnvCard({
    required this.icon,
    required this.name,
    required this.about,
    this.latest,
    this.project,
    this.domains = const [],
    this.onTap,
  });
  final IconData icon;
  final String name, about;
  final Deployment? latest;
  final Project? project;
  final List<String> domains;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final g = context.g, d = latest;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GCard(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 19, color: g.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: sans(15, w: FontWeight.w600, color: g.fg),
                      ),
                      Text(about, style: sans(13, color: g.muted)),
                    ],
                  ),
                ),
                if (onTap != null) Icon(LucideIcons.chevronRight, size: 17, color: g.g700),
              ],
            ),
            if (domains.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10, left: 31),
                child: Wrap(spacing: 6, runSpacing: 6, children: [for (final d in domains) Badge2(d)]),
              ),
            if (d != null)
              Padding(
                padding: const EdgeInsets.only(top: 12, left: 31),
                child: Press(
                  onTap: () => push<void>(
                    context,
                    DeploymentScreen(
                      id: d.id,
                      seed: Deployment({...d.j, 'name': project!.name, 'projectId': project!.id}),
                    ),
                  ),
                  child: Row(
                    children: [
                      StatusDot(d.state),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${d.commit ?? d.url}  ·  ${ago(d.created)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(13, color: g.fg),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
