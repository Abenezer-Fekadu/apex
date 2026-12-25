import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';
import 'deployment.dart';
import 'deployments.dart';
import 'env.dart';
import 'logs.dart';
import 'project_domains.dart';
import 'project_settings.dart';

class ProjectScreen extends StatefulWidget {
  const ProjectScreen({super.key, required this.id, required this.name});
  final String id, name;
  @override
  State<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends State<ProjectScreen> {
  int _tab = 0;
  static const _tabs = ['Overview', 'Deployments', 'Logs', 'Variables', 'Domains', 'Settings'];

  @override
  Widget build(BuildContext context) => Watch<Query<Json>>(
    create: () {
      final api = session.api!;
      return Query<Json>(
        session.cache,
        'project:${widget.id}',
        () async => await api.get('/v9/projects/${widget.id}') as Json,
        disk: false,
        poll: (_) => const Duration(seconds: 60),
      );
    },
    builder: (context, q) {
      final p = q.data == null ? null : Project(q.data!);
      return Screen(
        title: p?.name ?? widget.name,
        actions: [
          if (p?.domain != null)
            IconBtn(LucideIcons.externalLink, label: 'Visit', size: 18, onTap: () => openUrl(context, p!.domain!)),
        ],
        below: GTabs(tabs: _tabs, index: _tab, onTap: (i) => setState(() => _tab = i)),
        body: p == null
            ? Body(children: queryState(q, skeleton: const SkeletonList(count: 3, height: 160)))
            : switch (_tab) {
                0 => _Overview(p, q, openDeployments: () => setState(() => _tab = 1)),
                1 => DeploymentList(projectId: p.id, currentId: p.production?.id),
                2 =>
                  p.production == null
                      ? const Body(
                          children: [
                            Empty(
                              icon: LucideIcons.scrollText,
                              title: 'No production deployment',
                              text: 'Runtime logs appear once something is live. For a preview, open it and choose Runtime logs.',
                            ),
                          ],
                        )
                      : RuntimeLogs(key: ValueKey(p.production!.id), projectId: p.id, deploymentId: p.production!.id),
                3 => EnvTab(project: p),
                4 => ProjectDomainsTab(project: p),
                _ => ProjectSettingsTab(project: p),
              },
      );
    },
  );
}

class _Overview extends StatelessWidget {
  const _Overview(this.p, this.q, {required this.openDeployments});
  final Project p;
  final Query<Json> q;
  final VoidCallback openDeployments;

  @override
  Widget build(BuildContext context) {
    final g = context.g, live = p.production;
    return Watch<PagedQuery>(
      create: () => deploymentsQuery(projectId: p.id),
      builder: (context, list) {
        // The list carries commit details that the project's own target record may lack.
        final row = list.items.map(Deployment.new).where((d) => d.id == live?.id).firstOrNull;
        final d = row ?? live;
        final previous = list.items
            .map(Deployment.new)
            .where((x) => x.production && x.ready && x.id != live?.id && x.rollbackCandidate)
            .firstOrNull;
        return Body(
          storageKey: 'project:${p.id}',
          onRefresh: () => Future.wait([q.refresh(), list.refresh()]),
          children: [
            if (q.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ErrorNote(q.error!, onRetry: q.refresh),
              ),
            if (p.paused)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Note(
                  'This project is paused. Visitors see an error until you resume it in Settings.',
                  color: g.amber,
                  icon: LucideIcons.circlePause,
                ),
              ),
            if (p.attackMode)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Note(
                  'Attack mode is on. Visitors are challenged before they reach your site.',
                  color: g.amber,
                  icon: LucideIcons.shieldAlert,
                ),
              ),
            Text(
              'Production deployment',
              style: sans(16, w: FontWeight.w600, color: g.fg),
            ),
            const SizedBox(height: 12),
            if (d == null)
              Empty(
                icon: LucideIcons.rocket,
                title: 'Nothing in production',
                text: p.link == null
                    ? 'Connect a Git repository, or deploy with the Vercel CLI.'
                    : 'Deploy ${p.productionBranch} to go live.',
                action: p.link == null
                    ? null
                    : GButton('Deploy', kind: Kind.primary, onTap: () => deployBranch(context, p)),
              )
            else
              GCard(
                padding: EdgeInsets.zero,
                onTap: () => push<void>(context, DeploymentScreen(id: d.id, seed: d)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                      child: Column(
                        children: [
                          KV(
                            'Domain',
                            Text(
                              p.domain ?? d.url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: sans(14, w: FontWeight.w500, color: g.fg),
                            ),
                          ),
                          KV('Status', StatusDot(d.state, label: true)),
                          KV('Created', Text('${ago(d.created)}${d.creator.isEmpty ? '' : ' by ${d.creator}'}')),
                          if (d.branch != null) KV('Source', GitLine(d, time: false)),
                          if (d.commit != null)
                            KV('', Text('${d.shortSha}  ${d.commit}', maxLines: 2, overflow: TextOverflow.ellipsis)),
                        ],
                      ),
                    ),
                    const Hairline(),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: GButton(
                              'Visit',
                              kind: Kind.primary,
                              small: true,
                              onTap: () => openUrl(context, p.domain ?? d.url),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: GButton('Redeploy', small: true, onTap: () => redeploy(context, _named(d)))),
                          const SizedBox(width: 8),
                          Expanded(
                            child: GButton(
                              'Rollback',
                              small: true,
                              onTap: previous == null ? null : () => promote(context, _named(previous), rollback: true),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (d != null && p.link != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: GButton(
                  'Deploy a branch',
                  icon: LucideIcons.gitBranch,
                  expand: true,
                  onTap: () => deployBranch(context, p),
                ),
              ),
            Section(
              'Recent deployments',
              trailing: Press(
                onTap: openDeployments,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text('View all', style: sans(13, color: g.muted)),
                ),
              ),
            ),
            ...queryState(list, skeleton: const SkeletonList(count: 3, height: 68)),
            if (list.data != null && list.items.isEmpty) Text('No deployments yet.', style: sans(14, color: g.muted)),
            if (list.items.isNotEmpty)
              GList(
                children: [
                  for (final x in list.items.take(5).map(Deployment.new))
                    DeploymentRow(
                      x,
                      current: x.id == live?.id,
                      onTap: () => push<void>(context, DeploymentScreen(id: x.id, seed: x)),
                    ),
                ],
              ),
            const Section('Project'),
            GList(
              children: [
                Row2(
                  'Framework',
                  trailing: Text(frameworkName(p.framework), style: sans(14, color: g.muted)),
                ),
                if (p.repo != null)
                  Row2(
                    p.repo!,
                    leading: Icon(LucideIcons.gitFork, size: 16, color: g.muted),
                    onTap: p.repoUrl == null ? null : () => openUrl(context, p.repoUrl!),
                    trailing: p.repoUrl == null ? null : Icon(LucideIcons.externalLink, size: 15, color: g.g700),
                  ),
                Row2(
                  'Project ID',
                  subtitle: p.id,
                  onTap: () => copy(context, p.id, 'Project ID copied'),
                  trailing: Icon(LucideIcons.copy, size: 15, color: g.g700),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  /// `targets.production` records can omit the name and project the actions need.
  Deployment _named(Deployment d) => Deployment({...d.j, 'name': p.name, 'projectId': p.id});
}

/// Builds the head of a branch from the connected repository.
Future<void> deployBranch(BuildContext context, Project p) async {
  final branch = TextEditingController(text: p.productionBranch);
  final api = session.api!;
  var production = true;
  final made = await sheet<Object>(
    context,
    'Deploy a branch',
    (_) => StatefulBuilder(
      builder: (_, set) => ActionForm(
        button: 'Deploy',
        enabled: branch.text.trim().isNotEmpty,
        run: () {
          final source = p.gitSourceFor(branch.text.trim());
          if (source == null) {
            throw const ApiException(400, 'git', 'Deploying this kind of Git connection is not supported here.');
          }
          return api.post(
            '/v13/deployments',
            query: {'forceNew': 1, 'skipAutoDetectionConfirmation': 1},
            body: {'name': p.name, 'project': p.id, 'gitSource': source, if (production) 'target': 'production'},
          );
        },
        children: [
          GInput(
            controller: branch,
            label: 'Branch',
            monospace: true,
            icon: LucideIcons.gitBranch,
            onChanged: (_) => set(() {}),
          ),
          Chips<bool>(
            options: const {true: 'Production', false: 'Preview'},
            selected: {production},
            onTap: (v) => set(() => production = v),
          ),
        ],
      ),
    ),
    description: 'Builds the latest commit of ${p.repo ?? 'the connected repository'}.',
  );
  if (made is! Map || !context.mounted) return;
  deploymentsChanged();
  final d = Deployment(Json.from(made));
  push<void>(context, DeploymentScreen(id: d.id, seed: d));
}
