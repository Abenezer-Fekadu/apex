import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';
import 'logs.dart';
import 'project.dart';

/// Refresh everything a deployment change can affect.
void deploymentsChanged() {
  for (final k in const ['deployments:', 'deployment:', 'projects:', 'project:', 'activity']) {
    session.cache.invalidate(k);
  }
}

Future<void> redeploy(BuildContext context, Deployment d) async {
  var latest = false;
  final api = session.api!;
  final created = await sheet<Object>(
    context,
    'Redeploy',
    (_) => StatefulBuilder(
      builder: (_, set) => ActionForm(
        button: 'Redeploy',
        run: () => api.post(
          '/v13/deployments',
          query: {'forceNew': 1},
          body: {
            'name': d.name,
            'deploymentId': d.id,
            if (d.projectId != null) 'project': d.projectId,
            if (d.production) 'target': 'production',
            if (latest) 'withLatestCommit': true,
          },
        ),
        children: [
          if (d.branch != null)
            Row(
              children: [
                Expanded(
                  child: Text('Use the latest commit on ${d.branch}', style: sans(14, color: context.g.fg)),
                ),
                GSwitch(latest, (v) => set(() => latest = v), label: 'Use the latest commit'),
              ],
            ),
        ],
      ),
    ),
    description: 'Builds this deployment again for ${d.environment} with the current project settings and variables.',
  );
  if (created is! Map || !context.mounted) return;
  deploymentsChanged();
  toast(context, 'Redeploy started');
  final n = Deployment(Json.from(created));
  push<void>(context, DeploymentScreen(id: n.id, seed: n));
}

Future<bool> promote(BuildContext context, Deployment d, {required bool rollback}) async {
  final api = session.api!;
  final ok = await confirm(
    context,
    title: rollback ? 'Instant rollback' : 'Promote to production',
    text: rollback
        ? 'Production domains will point at this earlier deployment right away. New pushes will not go live on their own until you promote a deployment again.'
        : 'Production domains will point at this deployment. It is not rebuilt, so it keeps the environment variables it was built with.',
    button: rollback ? 'Roll back' : 'Promote',
    done: rollback ? 'Rollback requested' : 'Promotion requested',
    run: () async {
      await api.post(
        rollback ? '/v1/projects/${d.projectId}/rollback/${d.id}' : '/v10/projects/${d.projectId}/promote/${d.id}',
        body: rollback ? null : const <String, Object?>{},
      );
      return true;
    },
  );
  if (ok) deploymentsChanged();
  return ok;
}

class DeploymentScreen extends StatelessWidget {
  const DeploymentScreen({super.key, required this.id, this.seed});
  final String id;

  /// What the list already knew, shown until the full record arrives.
  final Deployment? seed;

  @override
  Widget build(BuildContext context) => Watch<Query<Json>>(
    create: () {
      final api = session.api!;
      return Query<Json>(
        session.cache,
        'deployment:$id',
        () async => await api.get('/v13/deployments/$id', query: {'withGitRepoInfo': 'true'}) as Json,
        poll: (d) => Deployment(d).active ? const Duration(seconds: 3) : null,
      );
    },
    builder: (context, q) {
      final full = q.data == null ? null : Deployment(q.data!);
      final d = full ?? seed;
      return Screen(
        title: d?.name.isNotEmpty == true ? d!.name : 'Deployment',
        subtitle: d == null ? null : [d.environment, if (d.shortSha.isNotEmpty) d.shortSha].join('  ·  '),
        actions: [if (d != null) IconBtn(LucideIcons.ellipsis, label: 'More actions', onTap: () => _more(context, d))],
        body: d == null
            ? Body(children: queryState(q, skeleton: const SkeletonList(count: 3)))
            : _content(context, q, d),
      );
    },
  );

  Widget _content(BuildContext context, Query<Json> q, Deployment d) {
    final g = context.g;
    final api = session.api!;
    final domains = <Widget>[
      const Section('Domains'),
      GList(
        children: [
          for (final u in {...d.aliases, d.url}.where((u) => u.isNotEmpty))
            Row2(
              u,
              titleStyle: sans(14, color: g.fg),
              onTap: () => openUrl(context, u),
              trailing: IconBtn(
                LucideIcons.copy,
                label: 'Copy $u',
                size: 16,
                color: g.muted,
                onTap: () => copy(context, 'https://$u'),
              ),
            ),
        ],
      ),
    ];
    final logs = <Widget>[
      Section(
        'Build logs',
        trailing: GButton(
          'Runtime logs',
          small: true,
          icon: LucideIcons.scrollText,
          onTap: d.projectId == null || !d.ready
              ? null
              : () => push<void>(context, RuntimeLogsScreen(projectId: d.projectId!, deployment: d)),
        ),
      ),
      BuildLogs(id: d.id, active: d.active),
    ];
    return Body(
      onRefresh: q.refresh,
      children: [
        if (q.error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ErrorNote(q.error!, onRetry: q.refresh),
          ),
        if (d.error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Note(d.error!, color: g.red, icon: LucideIcons.circleX),
          ),
        Row(
          children: [
            if (d.active)
              Expanded(
                child: GButton(
                  'Cancel build',
                  icon: LucideIcons.ban,
                  onTap: () async {
                    final ok = await confirm(
                      context,
                      title: 'Cancel this build?',
                      text: 'The build stops and nothing is deployed.',
                      button: 'Cancel build',
                      danger: true,
                      done: 'Build canceled',
                      run: () => api.patch('/v12/deployments/${d.id}/cancel'),
                    );
                    if (ok) deploymentsChanged();
                  },
                ),
              )
            else ...[
              if (d.ready) ...[
                Expanded(
                  child: GButton(
                    'Visit',
                    kind: Kind.primary,
                    icon: LucideIcons.externalLink,
                    onTap: () => openUrl(context, d.url),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: GButton('Redeploy', icon: LucideIcons.rotateCw, onTap: () => redeploy(context, d)),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        GCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KV(
                'Status',
                Row(
                  children: [
                    StatusDot(d.state, label: true),
                    if (d.substate != null) ...[const SizedBox(width: 8), Badge2(stateLabel(d.substate!))],
                  ],
                ),
              ),
              KV('Environment', Text(d.environment)),
              KV('Created', Text('${ago(d.created)}${d.creator.isEmpty ? '' : ' by ${d.creator}'}')),
              if (d.buildingAt != null && (d.readyAt != null || d.active))
                KV('Duration', Text(duration((d.readyAt ?? DateTime.now().millisecondsSinceEpoch) - d.buildingAt!))),
              if (d.branch != null) KV('Source', GitLine(d, time: false)),
              if (d.commit != null)
                KV(
                  '',
                  Press(
                    onTap: d.commitUrl == null ? null : () => openUrl(context, d.commitUrl!),
                    child: Text('${d.shortSha}  ${d.commit}', maxLines: 3, overflow: TextOverflow.ellipsis),
                  ),
                ),
            ],
          ),
        ),
        // A failed build is about its logs, so they come first.
        if (d.state == 'ERROR') ...[...logs, ...domains] else ...[...domains, ...logs],
      ],
    );
  }

  void _more(BuildContext context, Deployment d) {
    final api = session.api!;
    final canPromote = d.ready && d.projectId != null;
    menu(context, 'Deployment', [
      if (d.url.isNotEmpty) ...[
        MenuAction(LucideIcons.copy, 'Copy URL', () => copy(context, 'https://${d.url}')),
        MenuAction(
          LucideIcons.share2,
          'Share',
          () => SharePlus.instance.share(ShareParams(uri: Uri.parse('https://${d.url}'))),
        ),
      ],
      if (d.projectId != null)
        MenuAction(
          LucideIcons.layoutGrid,
          'Open project',
          () => push<void>(context, ProjectScreen(id: d.projectId!, name: d.name)),
        ),
      if (canPromote)
        MenuAction(LucideIcons.arrowUpToLine, 'Promote to production', () => promote(context, d, rollback: false)),
      if (canPromote && d.production)
        MenuAction(LucideIcons.undo2, 'Instant rollback to this', () => promote(context, d, rollback: true)),
      if (d.j['inspectorUrl'] is String)
        MenuAction(
          LucideIcons.externalLink,
          'Open on vercel.com',
          () => openUrl(context, d.j['inspectorUrl'] as String),
        ),
      MenuAction(LucideIcons.trash2, 'Delete deployment', () async {
        final nav = Navigator.of(context);
        final ok = await confirm(
          context,
          title: 'Delete deployment?',
          text: '${d.url} will stop working. This cannot be undone.',
          button: 'Delete deployment',
          danger: true,
          done: 'Deployment deleted',
          run: () => api.delete('/v13/deployments/${d.id}'),
        );
        if (ok) {
          nav.pop();
          deploymentsChanged();
        }
      }, danger: true),
    ]);
  }
}
