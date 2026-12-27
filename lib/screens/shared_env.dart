import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';

const _targets = {'production': 'Production', 'preview': 'Preview', 'development': 'Development'};

/// Fails with Vercel's reason when it accepted the call but refused the change.
Object? _checked(Object? r) {
  final failed = listOf(r is Map ? r['failed'] : null);
  if (failed.isEmpty) return r;
  throw ApiException(400, 'failed', '${(failed.first['error'] as Map?)?['message'] ?? 'Vercel refused this change.'}');
}

/// Variables shared by several projects of a team.
class SharedEnvScreen extends StatefulWidget {
  const SharedEnvScreen({super.key});
  @override
  State<SharedEnvScreen> createState() => _SharedEnvScreenState();
}

class _SharedEnvScreenState extends State<SharedEnvScreen> {
  final _search = TextEditingController();
  final _shown = <String, String>{};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _reveal(Json e) => act(context, () async {
    final r = await session.api!.get('/v1/env/${e['id']}');
    if (mounted) setState(() => _shown['${e['id']}'] = '${r['value'] ?? ''}');
    return true;
  }, done: 'Value shown');

  Future<void> _edit([Json? e]) async {
    final key = TextEditingController(text: '${e?['key'] ?? ''}');
    final value = TextEditingController(), note = TextEditingController(text: '${e?['comment'] ?? ''}');
    final on = e == null ? {'production', 'preview'} : {for (final t in (e['target'] as List?) ?? const []) '$t'};
    final projects = {for (final p in (e?['projectId'] as List?) ?? const []) '$p'};
    var sensitive = e?['type'] == 'sensitive';
    final before = {...projects};
    final ok = await sheet<Object>(
      context,
      e == null ? 'New shared variable' : 'Edit ${e['key']}',
      (_) => StatefulBuilder(
        builder: (c, set) => ActionForm(
          button: 'Save',
          enabled: key.text.trim().isNotEmpty && on.isNotEmpty && (e != null || value.text.isNotEmpty),
          run: () async {
            final api = session.api!;
            if (e == null) {
              return _checked(
                await api.post(
                  '/v1/env',
                  body: {
                    'evs': [
                      {
                        'key': key.text.trim(),
                        'value': value.text,
                        if (note.text.trim().isNotEmpty) 'comment': note.text.trim(),
                      },
                    ],
                    'type': sensitive ? 'sensitive' : 'encrypted',
                    'target': on.toList(),
                    if (projects.isNotEmpty) 'projectId': projects.toList(),
                  },
                ),
              );
            }
            return _checked(
              await api.patch(
                '/v1/env',
                body: {
                  'updates': {
                    '${e['id']}': {
                      'key': key.text.trim(),
                      if (value.text.isNotEmpty) 'value': value.text,
                      'target': on.toList(),
                      'projectIdUpdates': {
                        'link': projects.difference(before).toList(),
                        'unlink': before.difference(projects).toList(),
                      },
                      if (note.text.trim() != '${e['comment'] ?? ''}') 'comment': note.text.trim(),
                    },
                  },
                },
              ),
            );
          },
          children: [
            GInput(controller: key, label: 'Name', hint: 'API_KEY', monospace: true, onChanged: (_) => set(() {})),
            GInput(
              controller: value,
              label: 'Value',
              monospace: true,
              lines: 2,
              hint: e == null ? null : 'Leave empty to keep the current value',
              onChanged: (_) => set(() {}),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Environments', style: sans(13, color: c.g.muted)),
                const SizedBox(height: 8),
                Chips<String>(
                  options: _targets,
                  selected: on,
                  onTap: (t) => set(() {
                    if (!on.remove(t)) on.add(t);
                    if (on.contains('development') && e == null) sensitive = false;
                  }),
                ),
              ],
            ),
            SelectField(
              label: 'Projects',
              value: projects.isEmpty ? 'None yet' : '${projects.length} project${projects.length == 1 ? '' : 's'}',
              onTap: () async {
                await sheet<void>(c, 'Projects using it', (_) => _ProjectPicker(projects));
                set(() {});
              },
            ),
            if (e == null)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      on.contains('development')
                          ? 'Sensitive (not for Development)'
                          : 'Sensitive: nobody can read it later',
                      style: sans(14, color: c.g.fg),
                    ),
                  ),
                  GSwitch(
                    sensitive,
                    on.contains('development') ? null : (v) => set(() => sensitive = v),
                    label: 'Sensitive',
                  ),
                ],
              ),
            GInput(controller: note, label: 'Note (optional)'),
          ],
        ),
      ),
    );
    if (ok == null || !mounted) return;
    _shown.remove('${e?['id']}');
    toast(context, 'Saved. It applies to new deployments.');
    session.cache.invalidate('shared-env');
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: 'Shared variables',
    subtitle: session.scope!.name,
    actions: [IconBtn(LucideIcons.plus, label: 'New shared variable', onTap: _edit)],
    body: Watch<PagedQuery>(
      create: () {
        final api = session.api!;
        return PagedQuery(session.cache, 'shared-env', (until) async {
          final r = await api.get('/v1/env', query: {'until': until});
          return {'items': r['data'], 'next': r['pagination']?['next']};
        }, idOf: (e) => '${e['id']}');
      },
      builder: (context, q) {
        final g = context.g;
        final list = q.items.where((e) => '${e['key']}'.toLowerCase().contains(_search.text.toLowerCase())).toList();
        return Body(
          onRefresh: q.refresh,
          onEnd: q.loadMore,
          children: [
            GInput(
              controller: _search,
              icon: LucideIcons.search,
              hint: 'Search variables…',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            if (q.error != null)
              refused(q.error!)
                  ? Locked(
                      'Shared variables need a team on a paid plan and a role that can manage them.',
                      detail: messageOf(q.error!),
                    )
                  : ErrorNote(q.error!, onRetry: q.refresh),
            if (q.data == null && q.error == null) const SkeletonList(count: 5, height: 68),
            if (q.data != null && q.items.isEmpty)
              Empty(
                icon: LucideIcons.keyRound,
                title: 'No shared variables',
                text: 'Set a value once and use it in many projects.',
                action: GButton('New shared variable', kind: Kind.primary, onTap: _edit),
              ),
            if (list.isNotEmpty)
              GList(
                children: [
                  for (final e in list)
                    Row2(
                      '${e['key']}',
                      titleStyle: mono(13, w: FontWeight.w500, color: g.fg),
                      subtitle:
                          _shown['${e['id']}'] ??
                          [
                            [for (final t in (e['target'] as List?) ?? const []) _targets[t] ?? '$t'].join(', '),
                            count((e['projectId'] as List?)?.length ?? 0, 'project'),
                          ].join('  ·  '),
                      trailing: e['type'] == 'sensitive'
                          ? const Badge2('Sensitive')
                          : Icon(LucideIcons.ellipsis, size: 17, color: g.g700),
                      onTap: () => menu(context, '${e['key']}', [
                        if (e['type'] != 'sensitive')
                          _shown['${e['id']}'] == null
                              ? MenuAction(LucideIcons.eye, 'Show value', () => _reveal(e))
                              : MenuAction(
                                  LucideIcons.eyeOff,
                                  'Hide value',
                                  () => setState(() => _shown.remove('${e['id']}')),
                                ),
                        if (_shown['${e['id']}'] case final String v)
                          MenuAction(LucideIcons.copy, 'Copy value', () => copy(context, v)),
                        MenuAction(LucideIcons.pencil, 'Edit', () => _edit(e)),
                        MenuAction(LucideIcons.trash2, 'Delete', danger: true, () async {
                          final ok = await confirm(
                            context,
                            title: 'Delete ${e['key']}?',
                            text: 'It is removed from every project that uses it. Running deployments keep the value they were built with.',
                            button: 'Delete variable',
                            danger: true,
                            done: 'Variable deleted',
                            run: () async => _checked(
                              await session.api!.delete(
                                '/v1/env',
                                body: {
                                  'ids': ['${e['id']}'],
                                },
                              ),
                            ),
                          );
                          if (ok) session.cache.invalidate('shared-env');
                        }),
                      ]),
                    ),
                ],
              ),
          ],
        );
      },
    ),
  );
}

class _ProjectPicker extends StatefulWidget {
  const _ProjectPicker(this.chosen);
  final Set<String> chosen;
  @override
  State<_ProjectPicker> createState() => _ProjectPickerState();
}

class _ProjectPickerState extends State<_ProjectPicker> {
  @override
  Widget build(BuildContext context) => Panel<List<dynamic>>(
    cacheKey: 'projects-all',
    load: (api) async => (await api.get('/v10/projects', query: {'limit': 100}))['projects'] as List,
    builder: (context, d, _) => Column(
      children: [
        for (final p in listOf(d).map(Project.new))
          Row2(
            p.name,
            leading: Tile(p.name, size: 26),
            trailing: Icon(
              widget.chosen.contains(p.id) ? LucideIcons.squareCheckBig : LucideIcons.square,
              size: 19,
              color: widget.chosen.contains(p.id) ? context.g.fg : context.g.g500,
            ),
            onTap: () => setState(() {
              if (!widget.chosen.remove(p.id)) widget.chosen.add(p.id);
            }),
          ),
        const SizedBox(height: 12),
        GButton('Done', kind: Kind.primary, expand: true, onTap: () => Navigator.pop(context)),
      ],
    ),
  );
}
