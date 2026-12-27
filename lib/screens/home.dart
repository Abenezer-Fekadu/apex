import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/numbers.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/charts.dart';
import '../widgets/motion.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';
import 'appearance.dart';
import 'billing.dart';
import 'deployment.dart';
import 'new_project.dart';
import 'projects.dart';

const homeNames = {
  'attention': ('Needs attention', 'Failed production builds, paused projects, attacks'),
  'numbers': ('Last 24 hours', 'Deployments, failures and build time'),
  'building': ('Building now', 'Live progress of running builds'),
  'pinned': ('Pinned projects', 'Projects you pinned from their page'),
  'activity': ('Deployment activity', 'Two weeks of deployments as a chart'),
  'recent': ('Recent deployments', 'The latest across all projects'),
  'spend': ('This month', 'What your usage adds up to'),
};

/// The state of everything in this scope at a glance. Cards and their order are the user's choice.
class HomeTab extends StatefulWidget {
  const HomeTab({super.key, required this.openTab});
  final ValueChanged<int> openTab;
  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  int _round = 0;

  @override
  Widget build(BuildContext context) => Watch<PagedQuery>(
    create: () {
      final api = session.api!;
      return PagedQuery(
        session.cache,
        'home:deployments',
        (until) async {
          final r = await api.get('/v7/deployments', query: {'limit': 100, 'until': until});
          return {'items': r['deployments'], 'next': r['pagination']?['next']};
        },
        idOf: (d) => Deployment(d).id,
        disk: true,
        poll: deploymentPoll,
      );
    },
    builder: (context, q) => Watch<PagedQuery>(
      create: () {
        final api = session.api!;
        return PagedQuery(
          session.cache,
          'projects:home',
          (from) async {
            final r = await api.get('/v10/projects', query: {'limit': 100, 'from': from});
            return {'items': r['projects'], 'next': r['pagination']?['next']};
          },
          idOf: (p) => Project(p).id,
          disk: true,
          poll: (_) => const Duration(minutes: 2),
        );
      },
      builder: (context, ps) =>
          ListenableBuilder(listenable: session, builder: (context, _) => _content(context, q, ps)),
    ),
  );

  Widget _content(BuildContext context, PagedQuery q, PagedQuery ps) {
    final g = context.g;
    final all = q.items.map(Deployment.new).toList(), projects = ps.items.map(Project.new).toList();
    final cards = [for (final id in session.look.home) ..._card(context, id, all, projects, q)];
    return Body(
      storageKey: 'home',
      onRefresh: () async {
        setState(() => _round++);
        await Future.wait([q.refresh(), ps.refresh()]);
      },
      children: [
        ...queryState(q, skeleton: const SkeletonList(count: 4, height: 120)),
        if (q.data != null && ps.data != null && projects.isEmpty && all.isEmpty)
          Empty(
            icon: LucideIcons.layoutGrid,
            title: 'Nothing here yet',
            text: 'Import a Git repository to deploy your first project.',
            action: GButton(
              'New project',
              kind: Kind.primary,
              onTap: () => push<void>(context, const NewProjectScreen()),
            ),
          )
        else if (q.data != null) ...[
          ...cards,
          const SizedBox(height: 20),
          Center(
            child: GButton(
              'Customize Home',
              small: true,
              icon: LucideIcons.slidersHorizontal,
              onTap: () => push<void>(context, const AppearanceScreen()),
            ),
          ),
          if (cards.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                'All cards are hidden.',
                textAlign: TextAlign.center,
                style: sans(14, color: g.muted),
              ),
            ),
        ],
      ],
    );
  }

  List<Widget> _card(BuildContext context, String id, List<Deployment> all, List<Project> projects, PagedQuery q) {
    final g = context.g;
    final now = DateTime.now().millisecondsSinceEpoch, day = now - 86400000;
    void open(Deployment d) => push<void>(context, DeploymentScreen(id: d.id, seed: d));
    switch (id) {
      case 'attention':
        final rows = <Widget>[];
        for (final p in projects) {
          if (p.paused) {
            rows.add(
              _alert(
                context,
                LucideIcons.circlePause,
                g.amber,
                '${p.name} is paused',
                'Visitors see an error',
                () => openProject(context, p),
              ),
            );
          }
          if (p.attackMode) {
            rows.add(
              _alert(
                context,
                LucideIcons.shieldAlert,
                g.amber,
                'Attack mode is on',
                p.name,
                () => openProject(context, p),
              ),
            );
          }
        }
        // Only the newest production build per project counts; an old failure is already fixed.
        final seen = <String>{};
        for (final d in all.where((d) => d.production && !d.active && d.state != 'CANCELED')) {
          if (seen.add(d.projectId ?? d.name) && d.state == 'ERROR') {
            rows.add(
              _alert(
                context,
                LucideIcons.circleX,
                g.red,
                '${d.name} failed in production',
                '${d.commit ?? d.url}, ${ago(d.created)}',
                () => open(d),
              ),
            );
          }
        }
        final left = session.account!.expiresAt == null ? null : (session.account!.expiresAt! - now) / 86400000;
        if (left != null && left < 14) {
          rows.add(
            _alert(
              context,
              LucideIcons.keyRound,
              g.amber,
              left < 0 ? 'Your token has expired' : 'Your token expires in ${left.ceil()} days',
              'Create a new one on vercel.com',
              () => widget.openTab(4),
            ),
          );
        }
        if (rows.isEmpty) {
          return [
            GCard(
              child: Row(
                children: [
                  Icon(LucideIcons.circleCheckBig, size: 20, color: g.green),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Everything looks fine',
                      style: sans(15, w: FontWeight.w600, color: g.fg),
                    ),
                  ),
                  Text(count(projects.length, 'project'), style: sans(13, color: g.muted)),
                ],
              ),
            ),
          ];
        }
        return [GList(children: rows)];
      case 'numbers':
        final today = all.where((d) => d.created >= day).toList();
        final built = [
          for (final d in today)
            if (d.ready && d.readyAt != null && d.buildingAt != null) d.readyAt! - d.buildingAt!,
        ]..sort();
        final more = q.hasMore && today.length == all.length;
        return [
          const SizedBox(height: 12),
          StatGrid(across: 3, [
            Stat(
              'Deploys',
              today.length.toDouble(),
              format: (v) => '${compact(v)}${more ? '+' : ''}',
              note: 'last 24h',
              onTap: () => widget.openTab(2),
            ),
            Stat(
              'Failed',
              today.where((d) => d.state == 'ERROR').length.toDouble(),
              note: 'last 24h',
              color: today.any((d) => d.state == 'ERROR') ? g.red : null,
            ),
            Stat(
              'Build time',
              built.isEmpty ? null : built[built.length ~/ 2].toDouble(),
              format: duration,
              note: 'typical',
            ),
          ]),
        ];
      case 'building':
        final busy = all.where((d) => d.active).toList();
        return [
          Expand(
            open: busy.isNotEmpty,
            child: Column(
              children: [
                const Section('Building now'),
                GList(children: [for (final d in busy) DeploymentRow(d, showProject: true, onTap: () => open(d))]),
              ],
            ),
          ),
        ];
      case 'pinned':
        final pins = session.pins;
        final list = projects.where((p) => pins.contains(p.id)).toList();
        if (list.isEmpty) return const [];
        return [
          const Section('Pinned'),
          GList(children: [for (final p in list) ProjectRow(p)]),
        ];
      case 'activity':
        if (all.length < 2) return const [];
        // The list holds 100 deployments; the chart only covers days it is complete for.
        const step = Duration(days: 1);
        final today = DateTime.now().toUtc();
        final end = DateTime.utc(today.year, today.month, today.day + 1);
        var days = 14;
        if (q.hasMore) {
          final oldest = DateTime.fromMillisecondsSinceEpoch(all.last.created.toInt(), isUtc: true);
          days = end.difference(oldest).inDays.clamp(1, 14);
        }
        if (days < 3) return const [];
        final points = fill(end.subtract(step * days), end, step, [
          for (final d in all)
            (
              DateTime.fromMillisecondsSinceEpoch(d.created.toInt(), isUtc: true),
              [1.0, if (d.state == 'ERROR') 1.0 else 0.0],
            ),
        ], width: 2);
        return [
          const SizedBox(height: 12),
          ChartCard(
            title: 'Deployments, last $days days',
            value: points.fold<double>(0, (a, p) => a + p.values[0]),
            chart: TimeChart(points: points, step: step, names: const ['All', 'Failed'], bars: true, height: 110),
          ),
        ];
      case 'recent':
        final done = all.where((d) => !d.active).take(5).toList();
        if (done.isEmpty) return const [];
        return [
          Section(
            'Recent deployments',
            trailing: Press(
              onTap: () => widget.openTab(2),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text('View all', style: sans(13, color: g.muted)),
              ),
            ),
          ),
          GList(children: [for (final d in done) DeploymentRow(d, showProject: true, onTap: () => open(d))]),
        ];
      case 'spend':
        // Free and personal scopes have no charges to show.
        if (session.scope!.id == null || session.scope!.plan == 'hobby') return const [];
        return [
          const SizedBox(height: 12),
          BillView(
            back: 0,
            round: _round,
            quiet: true,
            builder: (context, b) => GCard(
              onTap: () => push<void>(context, const BillingScreen()),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Usage in ${monthName(0)}', style: sans(13, color: g.muted)),
                        const SizedBox(height: 4),
                        CountUp(
                          b.usage,
                          format: money,
                          style: sans(26, w: FontWeight.w600, color: g.fg, height: 1.2),
                        ),
                        Text('${money(b.billed)} to be invoiced', style: sans(12, color: g.muted)),
                      ],
                    ),
                  ),
                  SizedBox(width: 130, height: 48, child: Spark(b.days)),
                ],
              ),
            ),
          ),
        ];
    }
    return const [];
  }

  Widget _alert(BuildContext context, IconData icon, Color c, String title, String note, VoidCallback onTap) => Row2(
    title,
    subtitle: note,
    leading: Icon(icon, size: 19, color: c),
    trailing: Icon(LucideIcons.chevronRight, size: 17, color: context.g.g700),
    onTap: onTap,
  );
}
