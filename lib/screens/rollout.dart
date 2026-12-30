import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';
import 'deployment.dart';

/// Reads '10, 50' as the steps before everyone gets the new version; null when they do not rise from 1 to 99.
List<int>? rolloutSteps(String text) {
  final n = [for (final p in text.split(RegExp(r'[\s,%]+')).where((p) => p.isNotEmpty)) int.tryParse(p) ?? 0];
  if (n.isEmpty || n.first < 1 || n.last > 99) return null;
  for (var i = 1; i < n.length; i++) {
    if (n[i] <= n[i - 1]) return null;
  }
  return n;
}

/// Gives a new production version to a share of visitors first.
class RolloutScreen extends StatelessWidget {
  const RolloutScreen(this.project, {super.key});
  final Project project;
  String get _v1 => '/v1/projects/${project.id}/rolling-release';

  void _changed() {
    session.cache.invalidate('rollout:${project.id}');
    session.cache.invalidate('rollout-config:${project.id}');
  }

  Future<void> _setup(BuildContext context, List<Json> now) async {
    final partial = now.where((s) => (s['targetPercentage'] as num) < 100).toList();
    final steps = TextEditingController(
      text: partial.isEmpty ? '10, 50' : partial.map((s) => '${s['targetPercentage']}').join(', '),
    );
    final wait = TextEditingController(text: '${partial.firstOrNull?['duration'] ?? 10}');
    var manual = partial.any((s) => s['requireApproval'] == true);
    final r = await sheet<Object>(
      context,
      'Rolling releases',
      (_) => StatefulBuilder(
        builder: (c, set) {
          final list = rolloutSteps(steps.text), minutes = int.tryParse(wait.text.trim()) ?? 0;
          return ActionForm(
            button: 'Save',
            enabled: list != null && (manual || minutes > 0),
            run: () => session.api!.patch(
              '$_v1/config',
              body: {
                'enabled': true,
                'advancementType': manual ? 'manual-approval' : 'automatic',
                'stages': [
                  for (final p in list!)
                    {'targetPercentage': p, if (manual) 'requireApproval': true else 'duration': minutes},
                  {'targetPercentage': 100},
                ],
              },
            ),
            children: [
              Segments<bool>(
                options: const {false: 'Go on by itself', true: 'Ask me each time'},
                value: manual,
                onTap: (v) => set(() => manual = v),
              ),
              GInput(
                controller: steps,
                label: 'Share of visitors at each step, in %',
                hint: '10, 50',
                help: 'Then everyone.',
                error: list == null ? 'Use rising numbers from 1 to 99' : null,
                onChanged: (_) => set(() {}),
              ),
              if (!manual)
                GInput(
                  controller: wait,
                  label: 'Minutes at each step',
                  keyboard: TextInputType.number,
                  onChanged: (_) => set(() {}),
                ),
            ],
          );
        },
      ),
      description: 'Counts from the next production deployment.',
    );
    if (r != null) _changed();
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: 'Rolling releases',
    subtitle: project.name,
    body: Body(
      onRefresh: () async => _changed(),
      children: [
        Panel<Json>(
          cacheKey: 'rollout:${project.id}',
          height: 120,
          poll: const Duration(seconds: 15),
          needs: 'Rolling releases need a Pro or Enterprise plan.',
          load: (api) async {
            try {
              final r = await api.get('/v2/projects/${project.id}/rolling-release');
              return Json.from(r['rollingRelease'] as Map? ?? const {});
            } on ApiException catch (e) {
              if (e.status == 404) return {}; // Never had one.
              rethrow;
            }
          },
          builder: (context, d, _) => d.isEmpty ? const SizedBox.shrink() : _live(context, d),
        ),
        const Section('Setup'),
        Panel<Json>(
          cacheKey: 'rollout-config:${project.id}',
          height: 120,
          needs: 'Rolling releases need a Pro or Enterprise plan.',
          load: (api) async {
            try {
              final r = await api.get('$_v1/config');
              return Json.from(r['rollingRelease'] as Map? ?? const {});
            } on ApiException catch (e) {
              if (e.status == 404) return {};
              rethrow;
            }
          },
          builder: (context, d, _) {
            final stages = listOf(d['stages']);
            if (stages.isEmpty) {
              return Empty(
                icon: LucideIcons.trafficCone,
                title: 'Everyone gets new versions at once',
                text: 'Give a new version to a few visitors first and go on when it holds up.',
                action: GButton('Turn on', kind: Kind.primary, onTap: () => _setup(context, stages)),
              );
            }
            return Column(
              children: [
                GList(
                  children: [
                    for (final (i, s) in stages.indexed)
                      Row2(
                        '${s['targetPercentage']}% of visitors',
                        subtitle: s['requireApproval'] == true
                            ? 'Waits for you'
                            : (s['duration'] != null ? 'for ${s['duration']} min' : 'Done'),
                        leading: Text('${i + 1}', style: sans(14, color: context.g.muted)),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: GButton('Change', expand: true, onTap: () => _setup(context, stages))),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GButton(
                        'Turn off',
                        expand: true,
                        onTap: () async {
                          final ok = await confirm(
                            context,
                            title: 'Turn rolling releases off?',
                            text: 'New versions go to everyone at once again.',
                            button: 'Turn off',
                            done: 'Rolling releases are off',
                            run: () => session.api!.delete('$_v1/config'),
                          );
                          if (ok) _changed();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _live(BuildContext context, Json d) {
    final g = context.g, stage = d['activeStage'] as Map?, next = d['nextStage'] as Map?;
    final canary = d['canaryDeployment'] as Map?, current = d['currentDeployment'] as Map?;
    final active = d['state'] == 'ACTIVE' && canary != null;
    final share = ((d['currentCanaryPercentage'] ?? stage?['targetPercentage'] ?? 100) as num).toDouble();
    if (!active) {
      return Note(d['state'] == 'ABORTED' ? 'The last rollout was stopped.' : 'The last rollout reached everyone.');
    }
    void open(Map x) => push<void>(context, DeploymentScreen(id: '${x['id']}'));
    return GCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${share.round()}%',
            style: sans(40, w: FontWeight.w500, color: g.fg, height: 1.1),
          ),
          Text('of visitors get the new version', style: sans(14, color: g.muted)),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: share / 100),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              builder: (_, v, _) =>
                  LinearProgressIndicator(value: v, minHeight: 10, color: g.blue, backgroundColor: g.g200),
            ),
          ),
          const SizedBox(height: 14),
          Press(
            onTap: () => open(canary),
            child: KV('New', Text('${canary['url']}', overflow: TextOverflow.ellipsis)),
          ),
          if (current != null)
            Press(
              onTap: () => open(current),
              child: KV('Current', Text('${current['url']}', overflow: TextOverflow.ellipsis)),
            ),
          const SizedBox(height: 14),
          if (next != null) ...[
            GButton(
              'Go to ${next['targetPercentage']}%',
              kind: Kind.primary,
              expand: true,
              onTap: () async {
                await act(
                  context,
                  () => session.api!.post(
                    '$_v1/approve-stage',
                    body: {'nextStageIndex': next['index'], 'canaryDeploymentId': canary['id']},
                  ),
                  done: 'Now at ${next['targetPercentage']}%',
                );
                _changed();
              },
            ),
            const SizedBox(height: 10),
          ],
          GButton(
            'Give it to everyone',
            expand: true,
            onTap: () async {
              final ok = await confirm(
                context,
                title: 'Finish the rollout?',
                text: 'All visitors get the new version now.',
                button: 'Give it to everyone',
                done: 'Rollout finished',
                run: () => session.api!.post('$_v1/complete', body: {'canaryDeploymentId': canary['id']}),
              );
              if (ok) _changed();
            },
          ),
        ],
      ),
    );
  }
}

/// Redirects that apply without a deployment. Edits are collected in a draft and published together.
class RedirectsScreen extends StatefulWidget {
  const RedirectsScreen(this.project, {super.key});
  final Project project;
  @override
  State<RedirectsScreen> createState() => _RedirectsScreenState();
}

class _RedirectsScreenState extends State<RedirectsScreen> {
  static const _path = '/v1/bulk-redirects';
  final _search = TextEditingController();
  String _term = '';
  String get _key => 'redirects:${widget.project.id}';
  Map<String, Object?> get _q => {'projectId': widget.project.id};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit([Json? r]) async {
    final from = TextEditingController(text: '${r?['source'] ?? ''}');
    final to = TextEditingController(text: '${r?['destination'] ?? ''}');
    var permanent = r?['permanent'] == true || r?['statusCode'] == 308 || r?['statusCode'] == 301;
    var keep = r?['preserveQueryParams'] == true;
    final ok = await sheet<Object>(
      context,
      r == null ? 'New redirect' : 'Edit redirect',
      (c) => StatefulBuilder(
        builder: (c, set) => ActionForm(
          button: 'Add to draft',
          enabled: from.text.trim().startsWith('/') && to.text.trim().isNotEmpty,
          run: () {
            final body = {
              'source': from.text.trim(),
              'destination': to.text.trim(),
              'permanent': permanent,
              'preserveQueryParams': keep,
            };
            return r == null
                ? session.api!.put(
                    _path,
                    body: {
                      'projectId': widget.project.id,
                      'teamId': session.scope!.id,
                      'overwrite': false,
                      'redirects': [body],
                    },
                  )
                : session.api!.patch(_path, query: _q, body: {'redirect': body});
          },
          secondary: r == null
              ? null
              : GButton(
                  'Remove redirect',
                  kind: Kind.danger,
                  expand: true,
                  onTap: () async {
                    final nav = Navigator.of(c);
                    final done = await confirm(
                      c,
                      title: 'Remove this redirect?',
                      text: '${r['source']} stops redirecting once you publish the draft.',
                      button: 'Remove redirect',
                      danger: true,
                      run: () => session.api!.delete(
                        _path,
                        query: _q,
                        body: {
                          'redirects': [r['source']],
                        },
                      ),
                    );
                    if (done) nav.pop(true);
                  },
                ),
          children: [
            GInput(
              controller: from,
              label: 'From',
              hint: '/old-page',
              monospace: true,
              enabled: r == null,
              onChanged: (_) => set(() {}),
            ),
            GInput(
              controller: to,
              label: 'To',
              hint: '/new-page or https://…',
              monospace: true,
              onChanged: (_) => set(() {}),
            ),
            GList(
              children: [
                Row2(
                  'Permanent',
                  subtitle: 'Browsers remember it',
                  trailing: GSwitch(permanent, label: 'Permanent', (v) => set(() => permanent = v)),
                ),
                Row2(
                  'Keep the query',
                  subtitle: 'Passes on ?utm=… and the like',
                  trailing: GSwitch(keep, label: 'Keep the query', (v) => set(() => keep = v)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (ok != null) session.cache.invalidate(_key);
  }

  Future<Object?> _version(Json draft, String action) =>
      session.api!.post('$_path/versions', query: _q, body: {'id': draft['id'], 'action': action});

  @override
  Widget build(BuildContext context) {
    final team = session.scope!.id != null;
    return Screen(
      title: 'Redirects',
      subtitle: widget.project.name,
      actions: [if (team) IconBtn(LucideIcons.plus, label: 'New redirect', onTap: _edit)],
      body: Body(
        onRefresh: () async => session.cache.invalidate(_key),
        children: !team
            ? const [Locked('Redirects need a project in a team.')]
            : [
                GInput(
                  controller: _search,
                  icon: LucideIcons.search,
                  hint: 'Find a redirect',
                  onSubmitted: (v) => setState(() => _term = v.trim()),
                ),
                const SizedBox(height: 14),
                Panel<(List<dynamic>, Json?, num)>(
                  cacheKey: '$_key:$_term',
                  needs: 'Bulk redirects need a Pro or Enterprise plan.',
                  load: (api) async {
                    try {
                      final v = listOf((await api.get('$_path/versions', query: _q))['versions']);
                      final draft = v.where((v) => v['isStaging'] == true).firstOrNull;
                      final r = await api.get(
                        _path,
                        query: {
                          ..._q,
                          'per_page': 100,
                          if (draft != null) 'versionId': draft['id'],
                          if (_term.isNotEmpty) 'q': _term,
                        },
                      );
                      final pages = (r['pagination']?['numPages'] ?? 1) as num;
                      return (r['redirects'] as List? ?? const [], draft, pages);
                    } on ApiException catch (e) {
                      if (e.status == 404) return (const [], null, 1);
                      rethrow;
                    }
                  },
                  builder: (context, d, _) {
                    final (list, draft, pages) = d;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (draft != null) ...[
                          GCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'You are looking at a draft',
                                  style: sans(15, w: FontWeight.w500, color: context.g.fg),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Visitors keep the published redirects until you publish it.',
                                  style: sans(13, color: context.g.muted),
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Expanded(
                                      child: GButton(
                                        'Publish',
                                        kind: Kind.primary,
                                        expand: true,
                                        onTap: () async {
                                          final ok = await confirm(
                                            context,
                                            title: 'Publish these redirects?',
                                            text:
                                                'They apply to production right away, with every change in the draft.',
                                            button: 'Publish',
                                            done: 'Redirects published',
                                            run: () => _version(draft, 'promote'),
                                          );
                                          if (ok) session.cache.invalidate(_key);
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: GButton(
                                        'Discard',
                                        expand: true,
                                        onTap: () async {
                                          final ok = await confirm(
                                            context,
                                            title: 'Discard the draft?',
                                            text: 'Its changes are lost. The published redirects stay.',
                                            button: 'Discard draft',
                                            danger: true,
                                            done: 'Draft discarded',
                                            run: () => _version(draft, 'discard'),
                                          );
                                          if (ok) session.cache.invalidate(_key);
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        if (list.isEmpty)
                          Empty(
                            icon: LucideIcons.cornerUpRight,
                            title: _term.isEmpty ? 'No redirects' : 'No redirect matches "$_term"',
                            text: 'Redirects from vercel.json or your framework are not listed here.',
                          )
                        else
                          GList(
                            children: [
                              for (final r in listOf(list))
                                Row2(
                                  '${r['source']}',
                                  subtitle: '→ ${r['destination']}',
                                  trailing: Badge2('${r['statusCode'] ?? (r['permanent'] == true ? 308 : 307)}'),
                                  onTap: () => _edit(r),
                                ),
                            ],
                          ),
                        if (pages > 1)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text(
                              'Showing the first 100. Search to find others.',
                              style: sans(12, color: context.g.g700),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
      ),
    );
  }
}
