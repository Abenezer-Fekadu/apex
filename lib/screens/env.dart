import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';

const _targets = {'production': 'Production', 'preview': 'Preview', 'development': 'Development'};

List<String> _targetsOf(Json e) {
  final t = e['target'];
  return t is List ? [for (final x in t) '$x'] : (t is String ? [t] : const []);
}

String _where(Json e) {
  final t = _targetsOf(e);
  final names = t.length == 3 ? 'All environments' : t.map((x) => _targets[x] ?? x).join(', ');
  final custom = (e['customEnvironmentIds'] as List?)?.length ?? 0;
  return [
    if (names.isNotEmpty) names,
    if (custom > 0) '$custom custom',
    if (e['gitBranch'] != null) 'branch ${e['gitBranch']}',
  ].join('  ·  ');
}

class EnvTab extends StatefulWidget {
  const EnvTab({super.key, required this.project});
  final Project project;
  @override
  State<EnvTab> createState() => _EnvTabState();
}

class _EnvTabState extends State<EnvTab> {
  final _search = TextEditingController();
  final _shown = <String, String>{};
  String? _loading;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<String> _value(Json e) async {
    final r = await session.api!.get('/v1/projects/${widget.project.id}/env/${e['id']}');
    return '${r['value'] ?? ''}';
  }

  Future<void> _reveal(Json e) async {
    final id = '${e['id']}';
    if (_shown.remove(id) != null) return setState(() {});
    setState(() => _loading = id);
    try {
      final v = await _value(e);
      if (mounted) setState(() => _shown[id] = v);
    } catch (x) {
      if (mounted) toast(context, messageOf(x), error: true);
    }
    if (mounted) setState(() => _loading = null);
  }

  Future<void> _edit(Json? e) async {
    String? value;
    if (e != null && e['type'] != 'sensitive') {
      final id = '${e['id']}';
      value = _shown[id];
      if (value == null) {
        setState(() => _loading = id);
        try {
          value = await _value(e);
        } catch (x) {
          if (mounted) toast(context, messageOf(x), error: true);
        }
        if (!mounted) return;
        setState(() => _loading = null);
        if (value == null) return;
      }
    }
    if (!mounted) return;
    final ok = await sheet<Object>(
      context,
      e == null ? 'Add variables' : 'Edit variable',
      (_) => _EnvForm(project: widget.project, existing: e, value: value),
      description: 'Changes apply to new deployments. Redeploy to use them.',
    );
    if (ok != null && mounted) {
      if (e != null) _shown.remove('${e['id']}');
      toast(context, 'Saved');
      session.cache.invalidate('env:${widget.project.id}');
    }
  }

  void _actions(Json e) {
    final api = session.api!, key = '${e['key']}', sensitive = e['type'] == 'sensitive';
    menu(context, key, [
      MenuAction(LucideIcons.copy, 'Copy name', () => copy(context, key)),
      if (!sensitive)
        MenuAction(LucideIcons.clipboardCopy, 'Copy value', () async {
          try {
            final v = await _value(e);
            if (mounted) await copy(context, v, 'Value copied');
          } catch (x) {
            if (mounted) toast(context, messageOf(x), error: true);
          }
        }),
      if (e['type'] != 'system') MenuAction(LucideIcons.pencil, 'Edit', () => _edit(e)),
      MenuAction(LucideIcons.trash2, 'Delete', () async {
        final ok = await confirm(
          context,
          title: 'Delete $key?',
          text: 'New deployments will no longer receive it. This cannot be undone.',
          button: 'Delete variable',
          danger: true,
          done: '$key deleted',
          run: () => api.delete('/v9/projects/${widget.project.id}/env/${e['id']}'),
        );
        if (ok) session.cache.invalidate('env:${widget.project.id}');
      }, danger: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return Watch<Query<List<dynamic>>>(
      create: () {
        final api = session.api!, id = widget.project.id;
        return Query<List<dynamic>>(session.cache, 'env:$id', () async {
          final r = await api.get('/v10/projects/$id/env');
          return (r is List ? r : r['envs'] as List?) ?? const [];
        });
      },
      builder: (context, q) {
        final all = listOf(q.data)
          ..sort((a, b) => ((b['updatedAt'] ?? 0) as num).compareTo((a['updatedAt'] ?? 0) as num));
        final list = all.where((e) => '${e['key']}'.toLowerCase().contains(_search.text.toLowerCase())).toList();
        return Body(
          onRefresh: q.refresh,
          children: [
            Row(
              children: [
                Expanded(
                  child: GInput(
                    controller: _search,
                    icon: LucideIcons.search,
                    hint: 'Search variables…',
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                IconBtn(LucideIcons.plus, label: 'Add variables', boxed: true, onTap: () => _edit(null)),
              ],
            ),
            const SizedBox(height: 16),
            ...queryState(q, skeleton: const SkeletonList(count: 6, height: 68)),
            if (q.data != null && all.isEmpty)
              Empty(
                icon: LucideIcons.keyRound,
                title: 'No environment variables',
                text: 'Add them one at a time, or paste a whole .env file.',
                action: GButton('Add variables', kind: Kind.primary, onTap: () => _edit(null)),
              ),
            if (all.isNotEmpty && list.isEmpty) Text('No variables match.', style: sans(14, color: g.muted)),
            if (list.isNotEmpty)
              GList(
                children: [
                  for (final e in list)
                    Press(
                      onTap: () => _actions(e),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${e['key']}',
                                    style: mono(13, w: FontWeight.w500, color: g.fg),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(_where(e), style: sans(13, color: g.muted)),
                                  if (_shown[e['id']] != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: SelectableText(
                                        _shown[e['id']]!.isEmpty ? '(empty)' : _shown[e['id']]!,
                                        style: mono(12, color: g.fg),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (e['type'] == 'sensitive')
                              const Padding(padding: EdgeInsets.only(right: 10), child: Badge2('Sensitive'))
                            else if (_loading == e['id'])
                              const SizedBox(width: 44, child: Center(child: Spinner(size: 16)))
                            else
                              IconBtn(
                                _shown[e['id']] == null ? LucideIcons.eye : LucideIcons.eyeOff,
                                label: 'Show or hide ${e['key']}',
                                size: 17,
                                color: g.muted,
                                onTap: () => _reveal(e),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}

class _EnvForm extends StatefulWidget {
  const _EnvForm({required this.project, this.existing, this.value});
  final Project project;
  final Json? existing;
  final String? value;
  @override
  State<_EnvForm> createState() => _EnvFormState();
}

class _EnvFormState extends State<_EnvForm> {
  late final e = widget.existing;
  late final _key = TextEditingController(text: '${e?['key'] ?? ''}');
  late final _val = TextEditingController(text: widget.value ?? '');
  late final _branch = TextEditingController(text: '${e?['gitBranch'] ?? ''}');
  late final _note = TextEditingController(text: '${e?['comment'] ?? ''}');
  final _bulk = TextEditingController();
  late var _on = e == null ? {'production', 'preview'} : _targetsOf(e!).toSet();
  late bool _sensitive = e == null ? false : e!['type'] == 'sensitive';
  bool _paste = false;

  @override
  void dispose() {
    for (final c in [_key, _val, _branch, _note, _bulk]) {
      c.dispose();
    }
    super.dispose();
  }

  late final _custom = {for (final c in (e?['customEnvironmentIds'] as List?) ?? const []) '$c'};
  late final _before = {..._custom};

  /// Custom environments of the project; ones without a name yet still count.
  late final _options = {
    for (final c in listOf(widget.project.j['customEnvironments']))
      if (c['id'] != null) '${c['id']}': '${c['slug'] ?? 'Custom'}',
  };
  Map<String, String> get _pairs => _paste ? parseDotenv(_bulk.text) : {_key.text.trim(): _val.text};

  Future<Object?> _save() async {
    final api = session.api!, path = '/projects/${widget.project.id}/env';
    final onlyPreview = _on.length == 1 && _on.contains('preview');
    final branch = _branch.text.trim();
    if (e != null) {
      final wasSensitive = e!['type'] == 'sensitive';
      await api.patch(
        '/v9$path/${e!['id']}',
        body: {
          'key': _key.text.trim(),
          'target': _on.toList(),
          if (_custom.length != _before.length || !_custom.containsAll(_before))
            'customEnvironmentIds': _custom.toList(),
          // An untouched sensitive value cannot be read back, so it is left alone.
          if (!wasSensitive || _val.text.isNotEmpty) 'value': _val.text,
          if (!wasSensitive && _sensitive) 'type': 'sensitive',
          if (onlyPreview || e!['gitBranch'] != null) 'gitBranch': onlyPreview && branch.isNotEmpty ? branch : null,
          if (_note.text.trim() != '${e!['comment'] ?? ''}') 'comment': _note.text.trim(),
        },
      );
      return true;
    }
    final r = await api.post(
      '/v10$path',
      query: {if (_paste) 'upsert': 'true'},
      body: [
        for (final p in _pairs.entries)
          {
            'key': p.key,
            'value': p.value,
            'type': _sensitive ? 'sensitive' : 'encrypted',
            'target': _on.toList(),
            if (_custom.isNotEmpty) 'customEnvironmentIds': _custom.toList(),
            if (onlyPreview && branch.isNotEmpty) 'gitBranch': branch,
            if (_note.text.trim().isNotEmpty) 'comment': _note.text.trim(),
          },
      ],
    );
    // Vercel answers 201 even when some of them were refused.
    final failed = listOf(r is Map ? r['failed'] : null);
    if (failed.isNotEmpty) {
      final err = failed.first['error'] as Map?;
      session.cache.invalidate('env:${widget.project.id}');
      throw ApiException(
        400,
        '${err?['code']}',
        '${failed.length} not saved: ${err?['message'] ?? 'Vercel refused ${err?['envVarKey'] ?? 'a variable'}'}',
      );
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final names = _pairs.keys.where((k) => k.isNotEmpty);
    return ActionForm(
      button: _paste ? 'Save ${names.length} variable${names.length == 1 ? '' : 's'}' : 'Save',
      enabled: names.isNotEmpty && (_on.isNotEmpty || _custom.isNotEmpty),
      run: _save,
      children: [
        if (e == null)
          Chips<bool>(
            options: const {false: 'One variable', true: 'Paste .env'},
            selected: {_paste},
            onTap: (v) => setState(() => _paste = v),
          ),
        if (_paste)
          GInput(
            controller: _bulk,
            label: '.env contents',
            hint: 'API_URL=https://…\nAPI_KEY=…',
            lines: 6,
            monospace: true,
            help: names.isEmpty ? 'Existing variables with the same name are replaced.' : 'Found: ${names.join(', ')}',
            onChanged: (_) => setState(() {}),
          )
        else ...[
          GInput(controller: _key, label: 'Name', hint: 'API_KEY', monospace: true, onChanged: (_) => setState(() {})),
          GInput(
            controller: _val,
            label: 'Value',
            monospace: true,
            lines: 2,
            hint: e?['type'] == 'sensitive' ? 'Leave empty to keep the current value' : null,
          ),
        ],
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Environments', style: sans(13, color: g.muted)),
            const SizedBox(height: 8),
            Chips<String>(
              options: _targets,
              selected: _on,
              onTap: (t) => setState(() {
                if (!_on.remove(t)) _on = {..._on, t};
                if (_on.contains('development') && e == null) _sensitive = false;
              }),
            ),
            if (_options.isNotEmpty) ...[
              const SizedBox(height: 8),
              Chips<String>(
                options: _options,
                selected: _custom,
                onTap: (t) => setState(() {
                  if (!_custom.remove(t)) _custom.add(t);
                }),
              ),
            ],
          ],
        ),
        if (_on.length == 1 && _on.contains('preview'))
          GInput(
            controller: _branch,
            label: 'Preview branch (optional)',
            hint: 'All preview branches',
            monospace: true,
          ),
        if (e?['type'] != 'sensitive')
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sensitive',
                      style: sans(14, w: FontWeight.w500, color: g.fg),
                    ),
                    Text(
                      _on.contains('development')
                          ? 'Not available for Development.'
                          : 'Nobody can read the value after saving.',
                      style: sans(13, color: g.muted),
                    ),
                  ],
                ),
              ),
              GSwitch(
                _sensitive,
                _on.contains('development') ? null : (v) => setState(() => _sensitive = v),
                label: 'Sensitive',
              ),
            ],
          ),
        GInput(controller: _note, label: 'Note (optional)', hint: 'What this is for'),
      ],
    );
  }
}
