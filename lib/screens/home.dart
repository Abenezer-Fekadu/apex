import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/numbers.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/charts.dart';
import '../widgets/glow.dart';
import '../widgets/motion.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';
import 'appearance.dart';
import 'billing.dart';
import 'deployment.dart';
import 'new_project.dart';
import 'projects.dart';

const homeNames = {
  'status': ('Status', 'One look at whether everything is fine'),
  'attention': ('Needs attention', 'Failed production builds, paused projects, attacks'),
  'numbers': ('Last 24 hours', 'Deployments, failures and build time'),
  'building': ('Building now', 'Live progress of running builds'),
  'projects': ('Projects', 'Swipe through them, pinned ones first'),
  'activity': ('Deployment activity', 'Two weeks of deployments as a chart'),
  'recent': ('Recent deployments', 'The latest across all projects'),
  'spend': ('This month', 'What your usage adds up to'),
};

/// Colours of the light behind the tabs. Home sets them from the state of the scope.
final mood = ValueNotifier<(Color, Color)>(calm);
const calm = (Color(0xFF2DD4A7), Color(0xFF5B6CFF));
const busyMood = (Color(0xFFFFB224), Color(0xFFFF6FA8));
const badMood = (Color(0xFFFF5D5D), Color(0xFFFF9F1C));

/// Newest production build of each project that ended in an error. An older failure is already fixed.
List<Deployment> brokenIn(List<Deployment> all) {
  final seen = <String>{};
  return [
    for (final d in all)
      if (d.production && !d.active && d.state != 'CANCELED' && seen.add(d.projectId ?? d.name) && d.state == 'ERROR')
        d,
  ];
}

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
      builder: (context, ps) => ListenableBuilder(
        listenable: Listenable.merge([session, watcher.held]),
        builder: (context, _) => _content(context, q, ps),
      ),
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
        for (final d in brokenIn(all)) {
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
        if (watcher.held.value) {
          rows.add(
            _alert(
              context,
              LucideIcons.bellRing,
              g.amber,
              'Alerts may arrive late',
              'Let Apex run without battery limits',
              () => push<void>(context, const NotificationsScreen()),
            ),
          );
        }
        if (rows.isEmpty) {
          if (session.look.home.contains('status')) return const [];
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
                for (final d in busy)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _Building(d, typical: _typical(all, d), onTap: () => open(d)),
                  ),
              ],
            ),
          ),
        ];
      case 'status':
        final bad = brokenIn(all), busy = all.where((d) => d.active).length;
        final off = projects.where((p) => p.paused || p.attackMode).length;
        final colors = bad.isNotEmpty ? badMood : (busy > 0 ? busyMood : calm);
        if (mood.value != colors) {
          SchedulerBinding.instance.addPostFrameCallback((_) => mood.value = colors);
        }
        final week = all.where((d) => d.created >= now - 7 * 86400000).length;
        return [
          _Status(
            colors: colors,
            busy: busy > 0,
            icon: bad.isNotEmpty ? LucideIcons.x : (busy > 0 ? LucideIcons.hammer : LucideIcons.check),
            title: bad.isNotEmpty
                ? (bad.length == 1 ? '${bad.first.name} is failing' : '${bad.length} projects are failing')
                : busy > 0
                ? '${count(busy, 'build')} running'
                : off > 0
                ? '${count(off, 'project')} to check'
                : 'Everything is live',
            note:
                '${count(projects.length, 'project')}, ${count(week, 'deployment')}'
                '${q.hasMore && week == all.length ? ' or more' : ''} this week',
          ),
        ];
      case 'projects':
        if (projects.isEmpty) return const [];
        final pins = session.pins;
        final list = [...projects.where((p) => pins.contains(p.id)), ...projects.where((p) => !pins.contains(p.id))];
        return [
          Section(
            'Projects',
            trailing: Press(
              onTap: () => widget.openTab(1),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text('View all', style: sans(13, color: g.muted)),
              ),
            ),
          ),
          _Carousel([
            for (final p in list.take(8))
              ProjectCard(p, history: all.where((d) => d.projectId == p.id).take(10).toList()),
          ]),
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

  /// How long this project's builds usually take, to pace the progress line.
  num _typical(List<Deployment> all, Deployment d) {
    final t = [
      for (final o in all)
        if (o.projectId == d.projectId && o.ready && o.readyAt != null && o.buildingAt != null)
          o.readyAt! - o.buildingAt!,
    ]..sort();
    return t.isEmpty ? 60000 : t[t.length ~/ 2];
  }

  Widget _alert(BuildContext context, IconData icon, Color c, String title, String note, VoidCallback onTap) => Row2(
    title,
    subtitle: note,
    leading: Icon(icon, size: 19, color: c),
    trailing: Icon(LucideIcons.chevronRight, size: 17, color: context.g.g700),
    onTap: onTap,
  );
}

class _Status extends StatelessWidget {
  const _Status({
    required this.colors,
    required this.busy,
    required this.icon,
    required this.title,
    required this.note,
  });
  final (Color, Color) colors;
  final bool busy;
  final IconData icon;
  final String title, note;
  @override
  Widget build(BuildContext context) {
    final g = context.g, quick = Duration(milliseconds: still(context) ? 0 : 450);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      child: Row(
        children: [
          Pulse(
            colors: colors,
            busy: busy,
            child: AnimatedSwitcher(
              duration: quick,
              switchInCurve: Curves.easeOutBack,
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: Icon(icon, key: ValueKey(icon), size: 26, color: Colors.white),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: AnimatedSwitcher(
              duration: quick,
              layoutBuilder: (now, before) => Stack(alignment: Alignment.centerLeft, children: [...before, ?now]),
              child: Column(
                key: ValueKey(title),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: sans(26, w: FontWeight.w500, color: g.fg, height: 1.12),
                  ),
                  const SizedBox(height: 6),
                  Text(note, style: sans(14, color: g.muted)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A running build. The line follows the usual build time and never claims to be finished.
class _Building extends StatelessWidget {
  const _Building(this.d, {required this.typical, required this.onTap});
  final Deployment d;
  final num typical;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final g = context.g, c = pairOf(d.name);
    final past = d.buildingAt == null ? 0 : DateTime.now().millisecondsSinceEpoch - d.buildingAt!;
    final done = d.buildingAt == null ? .02 : (past / (past + typical * .6)).clamp(.04, .95).toDouble();
    return Press(
      onTap: onTap,
      child: Glow(
        color: c.$1,
        live: true,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Tile(d.name, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sans(15, w: FontWeight.w500, color: g.fg),
                      ),
                      Text(
                        [d.name, ?d.branch].join('  ·  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sans(13, color: g.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(stateLabel(d.state), style: sans(13, color: g.muted)),
              ],
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: SizedBox(
                height: 6,
                child: ColoredBox(
                  color: g.g200,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: done),
                    duration: Duration(milliseconds: still(context) ? 0 : 1400),
                    curve: swift,
                    builder: (_, v, _) => FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: v,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          gradient: LinearGradient(colors: [c.$1, c.$2]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cards to swipe through. The one in front is full size and the next one peeks in.
class _Carousel extends StatefulWidget {
  const _Carousel(this.cards);
  final List<Widget> cards;
  @override
  State<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends State<_Carousel> {
  final _c = PageController(viewportFraction: .9);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g, n = widget.cards.length;
    if (n == 1) return widget.cards.first;
    double at() => _c.hasClients && _c.position.haveDimensions ? _c.page ?? 0 : 0;
    return Column(
      children: [
        SizedBox(
          height: 152 * MediaQuery.textScalerOf(context).scale(14) / 14,
          child: PageView.builder(
            controller: _c,
            padEnds: false,
            clipBehavior: Clip.none,
            itemCount: n,
            itemBuilder: (_, i) => AnimatedBuilder(
              animation: _c,
              builder: (_, child) {
                final away = (i - at()).abs().clamp(0.0, 1.0);
                return Transform.scale(
                  scale: 1 - away * .06,
                  alignment: Alignment.centerLeft,
                  child: Opacity(opacity: 1 - away * .35, child: child),
                );
              },
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(padding: const EdgeInsets.only(right: 12), child: widget.cards[i]),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        ExcludeSemantics(
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, _) => Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < n; i++)
                  Builder(
                    builder: (_) {
                      final near = 1 - (i - at()).abs().clamp(0.0, 1.0);
                      return Container(
                        width: 6 + 14 * near,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(9),
                          color: Color.lerp(g.g300, g.fg, near),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
