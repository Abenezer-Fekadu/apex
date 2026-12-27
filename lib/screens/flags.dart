import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';

const _envs = ['production', 'preview', 'development'];

Json _env(Json flag, String e) {
  final all = flag['environments'];
  return all is Map && all[e] is Map ? Json.from(all[e] as Map) : {};
}

String _show(Object? v) => v is String ? v : (v == null ? 'null' : '$v');

String _variant(Json flag, Object? id) {
  final v = listOf(flag['variants']).where((v) => v['id'] == id).firstOrNull;
  if (v == null) return '${id ?? 'nothing'}';
  final label = '${v['label'] ?? ''}';
  return label.isEmpty ? _show(v['value']) : label;
}

/// What visitors get in one environment right now.
String _serving(Json flag, Json env) {
  if (env['active'] != true) return _variant(flag, (env['pausedOutcome'] as Map?)?['variantId']);
  final f = env['fallthrough'] as Map?;
  final rules = listOf(env['rules']).length;
  final base = switch (f?['type']) {
    'split' => 'a percentage split',
    'rollout' => 'a gradual rollout',
    _ => _variant(flag, f?['variantId']),
  };
  return rules == 0 ? base : '$base, plus $rules rule${rules == 1 ? '' : 's'}';
}

Future<void> _patch(Project p, Json flag, Json body) async {
  await session.api!.patch('/v1/projects/${p.id}/feature-flags/flags/${flag['id']}', body: body);
  session.cache.invalidate('flags:${p.id}');
}

/// An environment's settings go back whole, with the one change.
Future<void> _patchEnv(Project p, Json flag, String e, Json change) => _patch(p, flag, {
  'environments': {
    e: {
      for (final k in const ['active', 'reuse', 'targets', 'pausedOutcome', 'rules', 'fallthrough', 'revision'])
        if (_env(flag, e)[k] != null) k: _env(flag, e)[k],
      ...change,
    },
  },
});

Future<void> _toggle(BuildContext context, Project p, Json flag, String e, bool on) async {
  Future<void> run() => _patchEnv(p, flag, e, {'active': on});
  final done = '${flag['slug']} is ${on ? 'on' : 'off'} in $e';
  if (e != 'production') return act(context, run, done: done);
  // Production changes reach visitors within seconds, so they are confirmed.
  final next = {..._env(flag, e), 'active': on};
  await confirm(
    context,
    title: '${on ? 'Turn on' : 'Turn off'} ${flag['slug']} in production?',
    text: 'Visitors will get ${_serving(flag, next)}.',
    button: on ? 'Turn on' : 'Turn off',
    done: done,
    run: () async {
      await run();
      return true;
    },
  );
}

class FlagsScreen extends StatefulWidget {
  const FlagsScreen(this.project, {super.key});
  final Project project;
  @override
  State<FlagsScreen> createState() => _FlagsScreenState();
}

class _FlagsScreenState extends State<FlagsScreen> {
  String _state = 'active', _term = '';
  final _search = TextEditingController();
  Timer? _debounce;
  Project get p => widget.project;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final slug = TextEditingController(), about = TextEditingController();
    final on = {'development'};
    final ok = await sheet<Object>(
      context,
      'New flag',
      (_) => StatefulBuilder(
        builder: (c, set) => ActionForm(
          button: 'Create flag',
          enabled: RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(slug.text.trim()),
          run: () async {
            Json env(String e) => {
              'active': on.contains(e),
              'pausedOutcome': {'type': 'variant', 'variantId': 'off'},
              'rules': <Object>[],
              'fallthrough': {'type': 'variant', 'variantId': 'on'},
            };
            await session.api!.put(
              '/v1/projects/${p.id}/feature-flags/flags',
              body: {
                'slug': slug.text.trim(),
                'kind': 'boolean',
                if (about.text.trim().isNotEmpty) 'description': about.text.trim(),
                'variants': [
                  {'id': 'on', 'label': 'On', 'value': true},
                  {'id': 'off', 'label': 'Off', 'value': false},
                ],
                'environments': {for (final e in _envs) e: env(e)},
              },
            );
            session.cache.invalidate('flags:${p.id}');
            return true;
          },
          children: [
            GInput(
              controller: slug,
              label: 'Name in code',
              hint: 'new-checkout',
              monospace: true,
              help: 'Letters, numbers, dashes and underscores.',
              onChanged: (_) => set(() {}),
            ),
            GInput(controller: about, label: 'Description (optional)', hint: 'Shows the new checkout'),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Starts on in', style: sans(13, color: c.g.muted)),
                const SizedBox(height: 8),
                Chips<String>(
                  options: {for (final e in _envs) e: stateLabel(e.toUpperCase())},
                  selected: on,
                  onTap: (e) => set(() {
                    if (!on.remove(e)) on.add(e);
                  }),
                ),
              ],
            ),
          ],
        ),
      ),
      description: 'An on/off flag. Text, number and JSON flags can be created on vercel.com and controlled here.',
    );
    if (ok != null && mounted) toast(context, 'Flag created');
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: 'Flags',
    subtitle: p.name,
    actions: [IconBtn(LucideIcons.plus, label: 'New flag', onTap: _create)],
    below: Padding(
      padding: const EdgeInsets.fromLTRB(gutter, 4, gutter, 12),
      child: GInput(
        controller: _search,
        icon: LucideIcons.search,
        hint: 'Search flags…',
        onChanged: (v) {
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 300), () => setState(() => _term = v.trim()));
        },
      ),
    ),
    body: Watch<PagedQuery>(
      key: ValueKey('$_state/$_term'),
      create: () {
        final api = session.api!, state = _state, term = _term;
        return PagedQuery(session.cache, 'flags:${p.id}:$state:$term', (cursor) async {
          final r = await api.get(
            '/v2/projects/${p.id}/feature-flags/flags',
            query: {'state': state, 'limit': 50, 'cursor': cursor, 'search': term},
          );
          final next = r['pagination']?['next'];
          return {'items': r['data'], 'next': '${next ?? ''}'.isEmpty ? null : next};
        }, idOf: (f) => '${f['id']}');
      },
      builder: (context, q) {
        final g = context.g;
        return Body(
          onRefresh: q.refresh,
          onEnd: q.loadMore,
          children: [
            Segments<String>(
              options: const {'active': 'Active', 'archived': 'Archived'},
              value: _state,
              onTap: (v) => setState(() => _state = v),
            ),
            const SizedBox(height: 16),
            if (q.error != null)
              refused(q.error!)
                  ? Locked('Flags are not available to this token or plan.', detail: messageOf(q.error!))
                  : ErrorNote(q.error!, onRetry: q.refresh),
            if (q.data == null && q.error == null) const SkeletonList(count: 4, height: 96),
            if (q.data != null && q.items.isEmpty)
              Empty(
                icon: LucideIcons.flag,
                title: _term.isNotEmpty ? 'No flags match' : (_state == 'active' ? 'No flags yet' : 'Nothing archived'),
                text: _state == 'active' ? 'Flags turn features on and off without a new deployment.' : null,
                action: _state == 'active' ? GButton('New flag', kind: Kind.primary, onTap: _create) : null,
              ),
            for (final f in q.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: f['typeName'] == 'marketplaceFlag'
                    ? GCard(
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${f['name'] ?? f['slug']}',
                                style: mono(14, w: FontWeight.w600, color: g.fg),
                              ),
                            ),
                            const Badge2('From an integration'),
                          ],
                        ),
                      )
                    : _FlagCard(p, f),
              ),
          ],
        );
      },
    ),
  );
}

class _FlagCard extends StatelessWidget {
  const _FlagCard(this.p, this.flag);
  final Project p;
  final Json flag;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final live = _env(flag, 'production')['active'] == true;
    return GCard(
      onTap: () => push<void>(context, FlagScreen(p, flag)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${flag['slug']}',
                      style: mono(14, w: FontWeight.w600, color: g.fg),
                    ),
                    if ('${flag['description'] ?? ''}'.isNotEmpty)
                      Text(
                        '${flag['description']}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: sans(13, color: g.muted),
                      ),
                  ],
                ),
              ),
              if (flag['state'] == 'active')
                GSwitch(
                  live,
                  (v) => _toggle(context, p, flag, 'production', v),
                  label: '${flag['slug']} in production',
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final e in _envs)
                Badge2(
                  '${stateLabel(e.toUpperCase())}: ${_serving(flag, _env(flag, e))}',
                  color: _env(flag, e)['active'] == true ? g.green : null,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class FlagScreen extends StatelessWidget {
  const FlagScreen(this.project, this.seed, {super.key});
  final Project project;
  final Json seed;

  @override
  Widget build(BuildContext context) => Watch<Query<Json>>(
    create: () {
      final api = session.api!;
      return Query<Json>(
        session.cache,
        'flags:${project.id}:one:${seed['id']}',
        () async => await api.get('/v1/projects/${project.id}/feature-flags/flags/${seed['id']}') as Json,
      );
    },
    builder: (context, q) {
      final g = context.g, f = q.data ?? seed;
      final archived = f['state'] == 'archived';
      return Screen(
        title: '${f['slug']}',
        subtitle: project.name,
        actions: [
          IconBtn(
            LucideIcons.ellipsis,
            label: 'More actions',
            onTap: () => menu(context, '${f['slug']}', [
              MenuAction(LucideIcons.copy, 'Copy name', () => copy(context, '${f['slug']}')),
              MenuAction(
                archived ? LucideIcons.archiveRestore : LucideIcons.archive,
                archived ? 'Restore flag' : 'Archive flag',
                () => act(
                  context,
                  () => _patch(project, f, {'state': archived ? 'active' : 'archived'}),
                  done: archived ? 'Flag restored' : 'Flag archived',
                ),
              ),
              if (archived)
                MenuAction(LucideIcons.trash2, 'Delete flag', danger: true, () async {
                  final nav = Navigator.of(context);
                  final ok = await confirm(
                    context,
                    title: 'Delete ${f['slug']}?',
                    text: 'Code that still reads this flag falls back to its default. This cannot be undone.',
                    button: 'Delete flag',
                    danger: true,
                    done: 'Flag deleted',
                    run: () => session.api!.delete('/v1/projects/${project.id}/feature-flags/flags/${f['id']}'),
                  );
                  if (ok) {
                    nav.pop();
                    session.cache.invalidate('flags:${project.id}');
                  }
                }),
            ]),
          ),
        ],
        body: Body(
          onRefresh: q.refresh,
          children: [
            if (q.error != null) ErrorNote(q.error!, onRetry: q.refresh),
            if ('${f['description'] ?? ''}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text('${f['description']}', style: sans(14, color: g.muted)),
              ),
            for (final e in _envs) ...[
              GCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            stateLabel(e.toUpperCase()),
                            style: sans(15, w: FontWeight.w600, color: g.fg),
                          ),
                        ),
                        GSwitch(
                          _env(f, e)['active'] == true,
                          archived ? null : (v) => _toggle(context, project, f, e, v),
                          label: e,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('Serves ${_serving(f, _env(f, e))}', style: sans(14, color: g.muted)),
                    if (!archived && (_env(f, e)['fallthrough'] as Map?)?['type'] == 'variant')
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: SelectField(
                          label: 'When on, serve',
                          value: _variant(f, (_env(f, e)['fallthrough'] as Map)['variantId']),
                          onTap: () async {
                            final v = await pick(context, 'Serve in $e', {
                              for (final v in listOf(f['variants'])) '${v['id']}': _variant(f, v['id']),
                            }, selected: '${(_env(f, e)['fallthrough'] as Map)['variantId']}');
                            if (v == null || !context.mounted) return;
                            await act(
                              context,
                              () => _patchEnv(project, f, e, {
                                'fallthrough': {'type': 'variant', 'variantId': v},
                              }),
                            );
                          },
                        ),
                      ),
                    if (listOf(_env(f, e)['rules']).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Note(
                          '${listOf(_env(f, e)['rules']).length} targeting rule${listOf(_env(f, e)['rules']).length == 1 ? '' : 's'} apply first. Edit them on vercel.com.',
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            const Section('Variants'),
            GList(
              children: [
                for (final v in listOf(f['variants']))
                  Row2(
                    '${v['label'] ?? v['id']}',
                    subtitle: '${v['description'] ?? ''}'.isEmpty ? null : '${v['description']}',
                    trailing: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: Text(
                        _show(v['value']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: mono(13, color: g.muted),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Updated ${ago(f['updatedAt'] as num?)}. ${f['seenInProduction'] == true ? 'Seen in production.' : 'Not seen in production yet.'}',
              style: sans(12, color: g.g700),
            ),
          ],
        ),
      );
    },
  );
}
