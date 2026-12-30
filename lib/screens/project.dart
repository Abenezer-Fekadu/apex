import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/numbers.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/charts.dart';
import '../widgets/glow.dart';
import '../widgets/motion.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';
import 'analytics.dart';
import 'deployment.dart';
import 'deployments.dart';
import 'env.dart';
import 'environments.dart';
import 'firewall.dart';
import 'flags.dart';
import 'logs.dart';
import 'observability.dart';
import 'project_domains.dart';
import 'project_settings.dart';
import 'rollout.dart';

/// The project as Vercel has it now, kept fresh while on screen.
class ProjectView extends StatelessWidget {
  const ProjectView(this.id, {super.key, required this.builder});
  final String id;
  final Widget Function(BuildContext, Project?, Query<Json>) builder;
  @override
  Widget build(BuildContext context) => Watch<Query<Json>>(
    create: () {
      final api = session.api!;
      return Query<Json>(
        session.cache,
        'project:$id',
        () async => await api.get('/v9/projects/$id') as Json,
        poll: (_) => const Duration(seconds: 60),
      );
    },
    builder: (context, q) => builder(context, q.data == null ? null : Project(q.data!), q),
  );
}

/// A project's overview, with everything else one tap away.
class ProjectScreen extends StatelessWidget {
  const ProjectScreen({super.key, required this.id, required this.name});
  final String id, name;

  @override
  Widget build(BuildContext context) => ProjectView(
    id,
    builder: (context, p, q) => Screen(
      title: p?.name ?? name,
      subtitle: p?.domain,
      leading: Tile(p?.name ?? name, size: 34),
      light: pairOf(p?.name ?? name),
      actions: [
        ListenableBuilder(
          listenable: session,
          builder: (context, _) {
            final on = session.pins.contains(id);
            return IconBtn(
              on ? LucideIcons.pinOff : LucideIcons.pin,
              label: on ? 'Unpin from Home' : 'Pin to Home',
              size: 18,
              color: on ? context.g.blue : context.g.muted,
              onTap: () {
                session.pin(id, !on);
                toast(context, on ? 'Removed from Home' : 'Pinned to Home');
              },
            );
          },
        ),
        if (p?.domain != null)
          IconBtn(LucideIcons.externalLink, label: 'Visit', size: 18, onTap: () => openUrl(context, p!.domain!)),
      ],
      body: p == null
          ? Body(children: queryState(q, skeleton: const SkeletonList(count: 3, height: 160)))
          : _Overview(p, q),
    ),
  );
}

/// Wraps one of the project's list screens with the standard header.
void _open(BuildContext context, Project p, String title, Widget Function(Project) body) => push<void>(
  context,
  ProjectView(
    p.id,
    builder: (context, now, _) => Screen(title: title, subtitle: p.name, body: body(now ?? p)),
  ),
);

class _Overview extends StatelessWidget {
  const _Overview(this.p, this.q);
  final Project p;
  final Query<Json> q;

  @override
  Widget build(BuildContext context) {
    final g = context.g, live = p.production, j = p.j;
    final security = j['security'] is Map ? j['security'] as Map : const {};
    final crons = listOf((j['crons'] as Map?)?['definitions']);
    final custom = (j['customEnvironments'] as List?)?.length ?? 0;
    final sso = j['ssoProtection'] is Map || j['passwordProtection'] is Map;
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
              Press(
                onTap: () => push<void>(context, DeploymentScreen(id: d.id, seed: _named(d))),
                child: Glow(
                  color: d.ready ? pairOf(p.name).$1 : stateColor(g, d.state),
                  live: d.active,
                  edge: d.state == 'ERROR' ? g.red : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                StatusDot(d.state),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    d.ready ? 'Live in production' : 'Production: ${stateLabel(d.state)}',
                                    style: sans(13, color: g.muted),
                                  ),
                                ),
                                Text(ago(d.created), style: sans(13, color: g.muted)),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              p.domain ?? d.url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: sans(18, w: FontWeight.w600, color: g.fg),
                            ),
                            if (d.commit != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  d.commit!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: sans(14, color: g.fg),
                                ),
                              ),
                            if (d.branch != null)
                              Padding(padding: const EdgeInsets.only(top: 4), child: GitLine(d, time: false)),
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
                            Expanded(
                              child: GButton('Redeploy', small: true, onTap: () => redeploy(context, _named(d))),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: GButton(
                                'Rollback',
                                small: true,
                                onTap: previous == null
                                    ? null
                                    : () => promote(context, _named(previous), rollback: true),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (featureOn(p, 'webAnalytics')) ...[const SizedBox(height: 10), VisitorsCard(p)],
            const Section('Observe'),
            HubGrid([
              HubTile(
                LucideIcons.chartNoAxesColumn,
                'Analytics',
                featureOn(p, 'webAnalytics') ? 'Visitors and pages' : 'Off',
                () => push<void>(context, AnalyticsScreen(p)),
              ),
              HubTile(
                LucideIcons.gauge,
                'Speed Insights',
                j['speedInsights'] is Map ? 'Core Web Vitals' : 'Off',
                () => push<void>(context, SpeedScreen(p)),
              ),
              HubTile(
                LucideIcons.activity,
                'Observability',
                'Requests and functions',
                () => push<void>(context, ObservabilityScreen(p)),
              ),
              HubTile(
                LucideIcons.scrollText,
                'Logs',
                'Requests and output',
                () => live == null
                    ? toast(context, 'Logs appear once something is live')
                    : push<void>(context, RuntimeLogsScreen(p, live)),
              ),
            ]),
            const Section('Ship'),
            HubGrid([
              HubTile(
                LucideIcons.rocket,
                'Deployments',
                list.items.any((x) => Deployment(x).active) ? 'Building now' : 'History and filters',
                () => _open(
                  context,
                  p,
                  'Deployments',
                  (p) => DeploymentList(projectId: p.id, currentId: p.production?.id),
                ),
                const Color(0xFF9B6BFF),
              ),
              HubTile(
                LucideIcons.keyRound,
                'Variables',
                'Per environment',
                () => _open(context, p, 'Environment variables', (p) => EnvTab(project: p)),
                const Color(0xFF9B6BFF),
              ),
              HubTile(
                LucideIcons.layers,
                'Environments',
                custom == 0 ? 'Production, Preview' : '$custom custom',
                () => push<void>(context, EnvironmentsScreen(p)),
                const Color(0xFF9B6BFF),
              ),
              HubTile(
                LucideIcons.flag,
                'Flags',
                'Turn features on',
                () => push<void>(context, FlagsScreen(p)),
                const Color(0xFF9B6BFF),
              ),
              HubTile(
                LucideIcons.globe,
                'Domains',
                p.domain ?? 'None yet',
                () => _open(context, p, 'Domains', (p) => ProjectDomainsTab(project: p)),
                const Color(0xFF9B6BFF),
              ),
              HubTile(
                LucideIcons.clock,
                'Cron jobs',
                crons.isEmpty ? 'None' : '${crons.length} scheduled',
                () => _open(context, p, 'Cron jobs', CronsBody.new),
                const Color(0xFF9B6BFF),
              ),
              HubTile(
                LucideIcons.trafficCone,
                'Rolling releases',
                'A few visitors first',
                () => push<void>(context, RolloutScreen(p)),
                const Color(0xFF9B6BFF),
              ),
              HubTile(
                LucideIcons.cornerUpRight,
                'Redirects',
                'Without a deployment',
                () => push<void>(context, RedirectsScreen(p)),
                const Color(0xFF9B6BFF),
              ),
            ]),
            const Section('Protect and configure'),
            HubGrid([
              HubTile(
                LucideIcons.brickWallShield,
                'Firewall',
                p.attackMode ? 'Attack mode on' : (security['firewallEnabled'] == true ? 'Rules on' : 'Rules and IPs'),
                () => push<void>(context, FirewallScreen(p)),
                const Color(0xFF22B07D),
              ),
              HubTile(
                LucideIcons.lock,
                'Protection',
                sso ? 'Login required' : 'Open to anyone',
                () => push<void>(context, ProjectSettingsScreen(p, tab: 'Security')),
                const Color(0xFF22B07D),
              ),
              HubTile(
                LucideIcons.settings2,
                'Settings',
                frameworkName(p.framework),
                () => push<void>(context, ProjectSettingsScreen(p)),
                const Color(0xFF22B07D),
              ),
              if (p.link != null)
                HubTile(
                  LucideIcons.gitBranch,
                  'Deploy a branch',
                  p.repo ?? '',
                  () => deployBranch(context, p),
                  const Color(0xFF22B07D),
                ),
            ]),
            const Section('Recent deployments'),
            ...queryState(list, skeleton: const SkeletonList(count: 3, height: 68)),
            if (list.data != null && list.items.isEmpty) Text('No deployments yet.', style: sans(14, color: g.muted)),
            if (list.items.isNotEmpty)
              GList(
                children: [
                  for (final x in list.items.take(4).map(Deployment.new))
                    DeploymentRow(
                      x,
                      current: x.id == live?.id,
                      onTap: () => push<void>(context, DeploymentScreen(id: x.id, seed: x)),
                    ),
                  NavRow(
                    LucideIcons.list,
                    'All deployments',
                    onTap: () => _open(
                      context,
                      p,
                      'Deployments',
                      (p) => DeploymentList(projectId: p.id, currentId: p.production?.id),
                    ),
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

class HubTile {
  const HubTile(this.icon, this.title, this.note, this.onTap, [this.tint = const Color(0xFF3B9EFF)]);
  final Color tint;
  final IconData icon;
  final String title, note;
  final VoidCallback onTap;
}

/// Two columns of tappable tiles.
class HubGrid extends StatelessWidget {
  const HubGrid(this.tiles, {super.key});
  final List<HubTile> tiles;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return StatGrid([
      for (final t in tiles)
        GCard(
          padding: EdgeInsets.all(g.compact ? 12 : 14),
          onTap: t.onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              HubIcon(t.icon, t.tint),
              SizedBox(height: g.compact ? 8 : 14),
              Text(
                t.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sans(14, w: FontWeight.w600, color: g.fg),
              ),
              Text(
                t.note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sans(12, color: g.muted),
              ),
            ],
          ),
        ),
    ]);
  }
}

/// Last seven days of visitors, leading to Analytics.
class VisitorsCard extends StatelessWidget {
  const VisitorsCard(this.p, {super.key});
  final Project p;
  @override
  Widget build(BuildContext context) => Panel<List<dynamic>>(
    cacheKey: 'analytics:${p.id}:card',
    height: 128,
    needs: 'This token cannot read Web Analytics for this project.',
    load: (api) async {
      final (from, to) = Range.week.window();
      final r = await api.get(
        '/v1/query/web-analytics/visits/aggregate',
        query: {'projectId': p.id, 'since': iso(from), 'until': iso(to), 'by': 'day', 'limit': 100},
      );
      return r['data'] as List;
    },
    builder: (context, d, _) {
      final g = context.g;
      final (from, to) = Range.week.window();
      final points = fill(from, to, Range.week.step, [
        for (final r in listOf(d))
          if (DateTime.tryParse('${r['timestamp']}') case final DateTime t)
            (t, [double.tryParse('${r['pageviews']}') ?? 0]),
      ], width: 1);
      return GCard(
        onTap: () => push<void>(context, AnalyticsScreen(p)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Page views, last 7 days', style: sans(13, color: g.muted)),
                  const SizedBox(height: 4),
                  CountUp(
                    points.fold(0.0, (a, x) => a + x.total),
                    format: compact,
                    style: sans(26, w: FontWeight.w600, color: g.fg, height: 1.2),
                  ),
                ],
              ),
            ),
            SizedBox(width: 130, height: 48, child: Spark(points)),
          ],
        ),
      );
    },
  );
}

class CronsBody extends StatelessWidget {
  const CronsBody(this.p, {super.key});
  final Project p;
  @override
  Widget build(BuildContext context) {
    final g = context.g, c = p.j['crons'] is Map ? p.j['crons'] as Map : const {};
    final list = listOf(c['definitions']);
    final off = c['disabledAt'] is num && (c['disabledAt'] as num) > ((c['enabledAt'] as num?) ?? 0);
    return Body(
      children: [
        if (off)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Note('Cron jobs are turned off for this project.', color: g.amber, icon: LucideIcons.circlePause),
          ),
        if (list.isEmpty)
          const Empty(
            icon: LucideIcons.clock,
            title: 'No cron jobs',
            text: 'Add them under "crons" in vercel.json and deploy to production.',
          )
        else
          GList(
            children: [
              for (final x in list)
                Row2(
                  '${x['path']}',
                  titleStyle: mono(13, w: FontWeight.w500, color: g.fg),
                  subtitle: cronText('${x['schedule']}'),
                  leading: Icon(LucideIcons.clock, size: 18, color: g.muted),
                  trailing: Text('${x['schedule']}', style: mono(12, color: g.g700)),
                  onTap: () => copy(context, 'https://${x['host']}${x['path']}', 'URL copied'),
                ),
            ],
          ),
        const SizedBox(height: 12),
        Text(
          list.isEmpty
              ? 'A cron job calls one of your functions on schedule, so a site without functions has nothing to call.'
              : 'They call your production site on schedule. Each run shows up under Logs.',
          style: sans(12, color: g.g700),
        ),
      ],
    );
  }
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
