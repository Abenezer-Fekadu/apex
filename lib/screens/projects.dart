import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/charts.dart';
import '../widgets/glow.dart';
import '../widgets/motion.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';
import 'new_project.dart';
import 'project.dart';

class ProjectsTab extends StatefulWidget {
  const ProjectsTab({super.key});
  @override
  State<ProjectsTab> createState() => _ProjectsTabState();
}

class _ProjectsTabState extends State<ProjectsTab> {
  final _search = TextEditingController();
  String _term = '';
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _typed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => setState(() => _term = v.trim()));
  }

  @override
  Widget build(BuildContext context) => Watch<PagedQuery>(
    key: ValueKey(_term),
    create: () {
      final api = session.api!, term = _term;
      return PagedQuery(
        session.cache,
        'projects:$term',
        (from) async {
          final r = await api.get('/v10/projects', query: {'limit': 20, 'search': term, 'from': from});
          return {'items': r['projects'], 'next': r['pagination']?['next']};
        },
        idOf: (p) => Project(p).id,
        disk: term.isEmpty,
        poll: (items) => Duration(seconds: items.any((p) => Project(p).latest?.active ?? false) ? 6 : 60),
      );
    },
    builder: (context, q) => Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(gutter, 16, gutter, 4),
          child: Row(
            children: [
              Expanded(
                child: GInput(
                  controller: _search,
                  icon: LucideIcons.search,
                  hint: 'Search projects…',
                  onChanged: _typed,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Body(
            top: 12,
            storageKey: 'projects',
            onRefresh: q.refresh,
            onEnd: q.loadMore,
            children: [
              ...queryState(q, skeleton: const SkeletonList(height: 132)),
              if (q.data != null && q.items.isEmpty)
                _term.isEmpty
                    ? Empty(
                        icon: LucideIcons.layoutGrid,
                        title: 'No projects yet',
                        text: 'Import a Git repository to deploy your first one.',
                        action: GButton(
                          'New project',
                          kind: Kind.primary,
                          onTap: () => push<void>(context, const NewProjectScreen()),
                        ),
                      )
                    : Empty(icon: LucideIcons.search, title: 'No projects match "$_term"'),
              if (q.items.isNotEmpty)
                switch (session.look.projects) {
                  'list' => GList(children: [for (final p in _sorted(q.items)) ProjectRow(p)]),
                  'grid' => StatGrid([for (final p in _sorted(q.items)) _ProjectTile(p)]),
                  _ => Column(
                    children: [
                      for (final p in _sorted(q.items))
                        Padding(
                          padding: EdgeInsets.only(bottom: context.g.compact ? 8 : 12),
                          child: ProjectCard(p, history: _history(p)),
                        ),
                    ],
                  ),
                },
              if (q.loadingMore)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: Spinner()),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

void openProject(BuildContext context, Project p) => push<void>(context, ProjectScreen(id: p.id, name: p.name));

/// Pinned projects first, otherwise in Vercel's order.
List<Project> _sorted(List<Json> items) {
  final pins = session.pins, all = items.map(Project.new).toList();
  return [...all.where((p) => pins.contains(p.id)), ...all.where((p) => !pins.contains(p.id))];
}

class ProjectRow extends StatelessWidget {
  const ProjectRow(this.p, {super.key});
  final Project p;
  @override
  Widget build(BuildContext context) => Row2(
    p.name,
    subtitle: p.paused
        ? 'Paused'
        : p.latest == null
        ? 'Not deployed yet'
        : '${p.domain ?? ''}  ·  ${ago(p.latest!.created)}',
    leading: Tile(p.name, size: 32),
    trailing: p.latest == null ? null : StatusDot(p.latest!.state),
    onTap: () => openProject(context, p),
  );
}

/// Recent deployments that Home already loaded; none until it has.
List<Deployment> _history(Project p) => [
  for (final d in listOf((session.cache.read('home:deployments') as Map?)?['items']).map(Deployment.new))
    if (d.projectId == p.id) d,
].take(10).toList();

/// Colour of a project's card: its own, unless its state needs attention.
Color _light(Geist g, Project p) => p.latest == null || p.latest!.ready || p.latest!.state == 'CANCELED'
    ? pairOf(p.name).$1
    : stateColor(g, p.latest!.state);

class _ProjectTile extends StatelessWidget {
  const _ProjectTile(this.p);
  final Project p;
  @override
  Widget build(BuildContext context) {
    final g = context.g, d = p.latest;
    return Press(
      onTap: () => openProject(context, p),
      child: Glow(
        color: _light(g, p),
        live: d?.active ?? false,
        edge: d?.state == 'ERROR' ? g.red : null,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [Tile(p.name, size: 38), const Spacer(), if (d != null) StatusDot(d.state)]),
            const SizedBox(height: 16),
            Text(
              p.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sans(15, w: FontWeight.w500, color: g.fg),
            ),
            Text(
              p.paused ? 'Paused' : (d == null ? 'Not deployed yet' : ago(d.created)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sans(12, color: g.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// A project at full width. [history] holds its recent deployments, newest first.
class ProjectCard extends StatelessWidget {
  const ProjectCard(this.p, {super.key, this.history = const []});
  final Project p;
  final List<Deployment> history;
  @override
  Widget build(BuildContext context) {
    final g = context.g, d = p.latest;
    return Press(
      onTap: () => openProject(context, p),
      onLongPress: p.domain == null ? null : () => openUrl(context, p.domain!),
      child: Glow(
        color: _light(g, p),
        live: d?.active ?? false,
        edge: d?.state == 'ERROR' ? g.red : null,
        padding: EdgeInsets.all(g.compact ? 14 : 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Tile(p.name, size: 44),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sans(17, w: FontWeight.w500, color: g.fg),
                      ),
                      Text(
                        p.domain ?? 'No production deployment',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sans(13, color: g.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (p.paused)
                  Badge2('Paused', color: g.amber)
                else if (history.length > 1)
                  HistoryBars(history)
                else if (d != null)
                  StatusDot(d.state),
              ],
            ),
            if (d != null) ...[
              SizedBox(height: g.compact ? 10 : 16),
              Text(
                d.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sans(14, color: g.fg),
              ),
              const SizedBox(height: 2),
              GitLine(d),
            ],
          ],
        ),
      ),
    );
  }
}

/// One bar per deployment, oldest first: height is build time, colour is the outcome.
class HistoryBars extends StatelessWidget {
  const HistoryBars(this.list, {super.key});
  final List<Deployment> list;
  @override
  Widget build(BuildContext context) {
    final g = context.g, l = list.take(10).toList().reversed.toList();
    num took(Deployment d) => d.readyAt != null && d.buildingAt != null ? d.readyAt! - d.buildingAt! : 0;
    final top = l.map(took).fold<num>(1, (a, b) => a > b ? a : b);
    return Semantics(
      label: 'Last ${l.length} deployments, ${l.where((d) => d.state == 'ERROR').length} failed',
      child: SizedBox(
        height: 30,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: Duration(milliseconds: still(context) ? 0 : 900),
          builder: (_, t, _) => Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, d) in l.indexed)
                Container(
                  width: 4,
                  margin: const EdgeInsets.only(left: 3),
                  // Each bar rises a little after the one before it.
                  height:
                      4 +
                      (d.ready ? 8 + 18 * took(d) / top : 16) *
                          Curves.easeOutBack.transform(((t * 1.6) - i * .06).clamp(0.0, 1.0)),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: stateColor(g, d.state).withValues(alpha: i == l.length - 1 ? 1 : .55),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
