import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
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
              const SizedBox(width: 8),
              IconBtn(
                LucideIcons.plus,
                label: 'New project',
                boxed: true,
                onTap: () => push<void>(context, const NewProjectScreen()),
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
              for (final p in q.items)
                Padding(padding: const EdgeInsets.only(bottom: 12), child: _ProjectCard(Project(p))),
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

class _ProjectCard extends StatelessWidget {
  const _ProjectCard(this.p);
  final Project p;
  @override
  Widget build(BuildContext context) {
    final g = context.g, d = p.latest;
    return GCard(
      onTap: () => push<void>(context, ProjectScreen(id: p.id, name: p.name)),
      onLongPress: p.domain == null ? null : () => openUrl(context, p.domain!),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Tile(p.name),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sans(14, w: FontWeight.w600, color: g.fg),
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
              const SizedBox(width: 8),
              if (p.paused) Badge2('Paused', color: g.amber) else if (d != null) StatusDot(d.state),
            ],
          ),
          if (p.repo != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Badge2(p.repo!, icon: p.link?['type'] == 'github' ? LucideIcons.gitFork : LucideIcons.gitMerge),
            ),
          const SizedBox(height: 12),
          if (d == null)
            Text('Not deployed yet', style: sans(13, color: g.muted))
          else ...[
            if (d.commit != null)
              Text(
                d.commit!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sans(13, w: FontWeight.w500, color: g.fg),
              ),
            GitLine(d),
          ],
        ],
      ),
    );
  }
}
