import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/numbers.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/glow.dart';
import '../widgets/motion.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';
import 'files.dart';
import 'logs.dart';
import 'project.dart';

/// The newest shareable-link secret anywhere in Vercel's answer.
String? shareSecret(Object? r) {
  (num, String)? best;
  void walk(Object? v) {
    if (v is! Map) return;
    v.forEach((k, x) {
      if (x is Map && x['scope'] == 'shareable-link') {
        final at = (x['createdAt'] as num?) ?? 0;
        if (best == null || at > best!.$1) best = (at, '$k');
      } else {
        walk(x);
      }
    });
  }

  walk(r);
  return best?.$2;
}

/// Makes a link that opens a protected preview without a Vercel login.
Future<void> shareProtected(BuildContext context, Deployment d) async {
  const times = {86400: '1 day', 604800: '1 week', 2592000: '30 days', 0: 'Always'};
  var ttl = 604800;
  final api = session.api!;
  final secret = await sheet<Object>(
    context,
    'Share past the login',
    (_) => StatefulBuilder(
      builder: (c, set) => ActionForm(
        button: 'Create link',
        run: () async {
          final r = await api.patch('/aliases/${d.id}/protection-bypass', body: {if (ttl > 0) 'ttl': ttl});
          final s = shareSecret(r);
          if (s == null) {
            throw const ApiException(500, 'no_link', 'Vercel did not return the link. Look for it on vercel.com.');
          }
          return s;
        },
        children: [Segments<int>(options: times, value: ttl, onTap: (v) => set(() => ttl = v))],
      ),
    ),
    description: 'Anyone with this link can open the deployment, even when it is protected. How long should it work?',
  );
  if (secret is! String) return;
  final link = Uri.https(d.url, '/', {'_vercel_share': secret});
  await SharePlus.instance.share(ShareParams(uri: link));
}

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

class DeploymentScreen extends StatefulWidget {
  const DeploymentScreen({super.key, required this.id, this.seed});
  final String id;

  /// What the list already knew, shown until the full record arrives.
  final Deployment? seed;
  @override
  State<DeploymentScreen> createState() => _DeploymentScreenState();
}

class _DeploymentScreenState extends State<DeploymentScreen> {
  int _tab = 0;
  static const _tabs = ['Overview', 'Build', 'Runtime', 'Resources', 'Files'];

  @override
  Widget build(BuildContext context) => Watch<Query<Json>>(
    create: () {
      final api = session.api!, id = widget.id;
      return Query<Json>(
        session.cache,
        'deployment:$id',
        () async => await api.get('/v13/deployments/$id', query: {'withGitRepoInfo': 'true'}) as Json,
        poll: (d) => Deployment(d).active ? const Duration(seconds: 3) : null,
      );
    },
    builder: (context, q) {
      final d = q.data == null ? widget.seed : Deployment(q.data!);
      return Screen(
        title: d?.name.isNotEmpty == true ? d!.name : 'Deployment',
        subtitle: d == null ? null : [d.environment, if (d.shortSha.isNotEmpty) d.shortSha].join('  ·  '),
        light: d == null ? null : (stateColor(context.g, d.state), pairOf(d.name).$1),
        actions: [if (d != null) IconBtn(LucideIcons.ellipsis, label: 'More actions', onTap: () => _more(context, d))],
        below: GTabs(tabs: _tabs, index: _tab, onTap: (i) => setState(() => _tab = i)),
        fade: _tab != 1 && _tab != 2,
        body: d == null
            ? Body(children: queryState(q, skeleton: const SkeletonList(count: 3)))
            : Swap(
                child: KeyedSubtree(
                  key: ValueKey(_tab),
                  child: switch (_tab) {
                    0 => _overview(context, q, d),
                    1 => BuildLogs(id: d.id, active: d.active, full: true),
                    2 =>
                      d.ready && d.projectId != null
                          ? RuntimeLogs(projectId: d.projectId!, liveId: d.id, only: true)
                          : const Body(
                              children: [
                                Empty(
                                  icon: LucideIcons.scrollText,
                                  title: 'Nothing is running',
                                  text: 'Runtime logs appear once this deployment is ready.',
                                ),
                              ],
                            ),
                    3 => _Resources(d, q),
                    _ => FilesTab(d),
                  },
                ),
              ),
      );
    },
  );

  Widget _overview(BuildContext context, Query<Json> q, Deployment d) {
    final g = context.g;
    final api = session.api!;
    final hosts = {...d.aliases, d.url}.where((u) => u.isNotEmpty).toList();
    final failed = d.state == 'ERROR';
    return Body(
      onRefresh: q.refresh,
      children: [
        if (q.error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ErrorNote(q.error!, onRetry: q.refresh),
          ),
        _Progress(d),
        const SizedBox(height: 12),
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
        // A failed or running build is about its logs, so they come first.
        if (failed || d.active) ...[const Section('Build logs'), BuildLogs(id: d.id, active: d.active, title: d.url)],
        const Section('Source'),
        GCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (d.commit != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    d.commit!,
                    style: sans(15, w: FontWeight.w500, color: g.fg),
                  ),
                ),
              if (d.branch != null) KV('Branch', GitLine(d, time: false)),
              if (d.shortSha.isNotEmpty)
                KV(
                  'Commit',
                  Press(
                    onTap: d.commitUrl == null ? null : () => openUrl(context, d.commitUrl!),
                    child: Text(d.shortSha, style: mono(13, color: d.commitUrl == null ? g.fg : g.blue)),
                  ),
                ),
              if (d.pullRequestUrl != null)
                KV(
                  'Pull request',
                  Press(
                    onTap: () => openUrl(context, d.pullRequestUrl!),
                    child: Text('#${d.pullRequest}', style: mono(13, color: g.blue)),
                  ),
                ),
              if (d.source != null) KV('Started by', Text(d.source!)),
              if (d.creator.isNotEmpty)
                KV(
                  'Person',
                  Row(
                    children: [
                      Avatar(
                        hash: d.j['creator'] is Map ? d.j['creator']['avatar'] as String? : null,
                        seed: d.creator,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Flexible(child: Text(d.creator)),
                    ],
                  ),
                ),
              KV('Created', Text('${date(d.created)}, ${clock(d.created)}  (${ago(d.created)})')),
            ],
          ),
        ),
        Section(
          'Domains',
          trailing: Text('${hosts.length}', style: sans(13, color: g.muted)),
        ),
        GList(
          children: [
            for (final u in hosts)
              Row2(
                u,
                titleStyle: sans(14, color: g.fg),
                subtitle: u == d.url ? 'This deployment only' : null,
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
        _Checks(d.id),
        if (d.projectId != null && d.ready) ...[
          const Section('Promote'),
          GList(
            children: [
              if (!(d.production && d.substate == 'PROMOTED'))
                NavRow(
                  LucideIcons.arrowUpToLine,
                  'Promote to production',
                  subtitle: 'Point production domains here, without rebuilding',
                  onTap: () => promote(context, d, rollback: false),
                ),
              if (d.production)
                NavRow(
                  LucideIcons.undo2,
                  'Roll back to this',
                  subtitle: 'Undo later releases right away',
                  onTap: () => promote(context, d, rollback: true),
                ),
            ],
          ),
        ],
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
        MenuAction(LucideIcons.link2, 'Share past the login', () => shareProtected(context, d)),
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

/// Queued, built, ready: where the deployment is and how long each step took.
class _Progress extends StatelessWidget {
  const _Progress(this.d);
  final Deployment d;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final now = DateTime.now().millisecondsSinceEpoch;
    final start = d.buildingAt, end = d.readyAt;
    final bad = const {'ERROR', 'BLOCKED', 'CANCELED'}.contains(d.state);
    Widget step(
      String label,
      String time, {
      required bool done,
      bool now = false,
      bool failed = false,
      bool last = false,
    }) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                SizedBox(
                  height: 20,
                  child: now
                      ? const Spinner(size: 16)
                      : Icon(
                          failed ? LucideIcons.circleX : (done ? LucideIcons.circleCheck : LucideIcons.circle),
                          size: 17,
                          color: failed ? g.red : (done ? g.green : g.g500),
                        ),
                ),
                if (!last) Expanded(child: Container(width: 2, color: done ? g.green.withValues(alpha: .4) : g.border)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 14),
              child: Text(
                label,
                style: sans(14, w: FontWeight.w500, color: done || now || failed ? g.fg : g.muted),
              ),
            ),
          ),
          Text(time, style: mono(13, color: g.muted)),
        ],
      ),
    );
    return Glow(
      color: stateColor(g, d.state),
      live: d.active,
      edge: bad && d.state != 'CANCELED' ? g.red : null,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusDot(d.state),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  stateLabel(d.state),
                  style: sans(18, w: FontWeight.w600, color: g.fg),
                ),
              ),
              if (d.substate != null) ...[Badge2(stateLabel(d.substate!)), const SizedBox(width: 6)],
              Badge2(d.environment, color: d.production ? g.blue : null),
            ],
          ),
          if (d.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Note(d.error!, color: g.red, icon: LucideIcons.circleX),
            ),
          const SizedBox(height: 16),
          step(
            'Queued',
            start == null ? (d.active ? duration(now - d.created) : '') : duration(start - d.created),
            done: start != null,
            now: start == null && d.active,
            failed: start == null && bad,
          ),
          step(
            bad && start != null ? (d.state == 'CANCELED' ? 'Build canceled' : 'Build failed') : 'Build',
            start == null ? '' : duration((end ?? (d.active ? now : start)) - start),
            done: end != null && !bad,
            now: start != null && end == null && d.active,
            failed: start != null && bad,
          ),
          step('Ready', d.ready && end != null ? clock(end) : '', done: d.ready, last: true),
        ],
      ),
    );
  }
}

class _Checks extends StatelessWidget {
  const _Checks(this.id);
  final String id;
  @override
  Widget build(BuildContext context) => Watch<Query<List<dynamic>>>(
    create: () {
      final api = session.api!;
      return Query<List<dynamic>>(
        session.cache,
        'checks:$id',
        () async => (await api.get('/v2/deployments/$id/check-runs'))['runs'] as List? ?? const [],
      );
    },
    builder: (context, q) {
      final g = context.g, runs = listOf(q.data);
      if (runs.isEmpty) return const SizedBox();
      return Column(
        children: [
          const Section('Checks'),
          GList(
            children: [
              for (final c in runs)
                Row2(
                  '${c['name']}',
                  subtitle: c['conclusionText'] as String?,
                  trailing: Badge2(
                    stateLabel('${c['conclusion'] ?? c['status']}'.toUpperCase()),
                    color: switch (c['conclusion']) {
                      'succeeded' => g.green,
                      'failed' || 'timeout' => g.red,
                      null => g.amber,
                      _ => null,
                    },
                  ),
                  onTap: c['externalUrl'] is String ? () => openUrl(context, c['externalUrl'] as String) : null,
                ),
            ],
          ),
        ],
      );
    },
  );
}

/// What the build produced and how it is configured to run.
class _Resources extends StatelessWidget {
  const _Resources(this.d, this.q);
  final Deployment d;
  final Query<Json> q;
  @override
  Widget build(BuildContext context) {
    final g = context.g, j = d.j;
    final settings = j['projectSettings'] is Map ? j['projectSettings'] as Map : const {};
    final config = j['config'] is Map ? j['config'] as Map : const {};
    final machine = j['resourceConfig'] is Map ? (j['resourceConfig'] as Map)['buildMachine'] : null;
    final regions = [for (final r in (j['regions'] as List?) ?? const []) '$r'];
    final paths = <String>{
      for (final l in listOf(j['lambdas']))
        for (final o in listOf(l['output'])) '${o['path']}',
    }.toList()..sort();
    final crons = listOf(j['crons']);
    Widget line(String k, Object? v) => KV(k, Text('$v'));
    return Body(
      onRefresh: q.refresh,
      children: [
        Text(
          'Functions',
          style: sans(16, w: FontWeight.w600, color: g.fg),
        ),
        const SizedBox(height: 12),
        GCard(
          child: Column(
            children: [
              if (regions.isNotEmpty) line('Regions', regions.map(regionName).join(', ')),
              if (config['functionType'] != null)
                line('Compute', config['functionType'] == 'fluid' ? 'Fluid compute' : 'Standard'),
              if (config['functionMemoryType'] != null)
                line('Size', stateLabel('${config['functionMemoryType']}'.replaceAll('_', ' ').toUpperCase())),
              if (config['functionTimeout'] != null)
                line('Time limit', duration((config['functionTimeout'] as num) * 1000)),
              line('Outputs', paths.isEmpty ? 'None listed' : '${paths.length}'),
            ],
          ),
        ),
        if (paths.isNotEmpty) ...[
          const SizedBox(height: 10),
          GList(
            children: [
              for (final p in paths.take(60))
                Row2(
                  p,
                  titleStyle: mono(12, color: g.fg),
                  onTap: () => copy(context, p),
                ),
            ],
          ),
        ],
        if (crons.isNotEmpty) ...[
          const Section('Cron jobs'),
          GList(
            children: [
              for (final c in crons)
                Row2(
                  '${c['path']}',
                  titleStyle: mono(13, color: g.fg),
                  subtitle: cronText('${c['schedule']}'),
                ),
            ],
          ),
        ],
        const Section('Build'),
        GCard(
          child: Column(
            children: [
              line('Framework', frameworkName(settings['framework'] as String?)),
              if ((settings['nodeVersion'] ?? j['nodeVersion']) != null)
                line('Node.js', settings['nodeVersion'] ?? j['nodeVersion']),
              for (final (k, f) in const [
                ('Install', 'installCommand'),
                ('Build', 'buildCommand'),
                ('Output', 'outputDirectory'),
              ])
                if (settings[f] != null) KV(k, Text('${settings[f]}', style: mono(13, color: g.fg))),
              if (machine is Map && machine['purchaseType'] != null)
                line(
                  'Machine',
                  [
                    stateLabel('${machine['purchaseType']}'.toUpperCase()),
                    if (machine['cores'] != null) '${machine['cores']} CPUs',
                    if (machine['memory'] != null) '${machine['memory']} GB',
                  ].join(', '),
                ),
              if (j['oomReport'] != null) KV('Memory', Text('Ran out of memory', style: sans(14, color: g.red))),
              if (j['buildSkipped'] == true) line('Skipped', 'Yes, by the ignored build step'),
            ],
          ),
        ),
        const Section('Identifiers'),
        GList(
          children: [
            Row2(
              'Deployment ID',
              subtitle: d.id,
              trailing: Icon(LucideIcons.copy, size: 15, color: g.g700),
              onTap: () => copy(context, d.id, 'Deployment ID copied'),
            ),
            if (d.sha != null)
              Row2(
                'Commit',
                subtitle: d.sha,
                trailing: Icon(LucideIcons.copy, size: 15, color: g.g700),
                onTap: () => copy(context, d.sha!, 'Commit copied'),
              ),
          ],
        ),
      ],
    );
  }
}
