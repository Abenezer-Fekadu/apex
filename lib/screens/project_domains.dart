import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';

/// A DNS record the user has to create somewhere, with one-tap copies.
class RecordCard extends StatelessWidget {
  const RecordCard({super.key, required this.type, required this.name, required this.value});
  final String type, name, value;
  @override
  Widget build(BuildContext context) => GList(
    children: [
      Row2(
        'Type',
        trailing: Text(type, style: mono(13, color: context.g.fg)),
      ),
      for (final (l, v) in [('Name', name), ('Value', value)])
        Row2(
          l,
          subtitle: v,
          onTap: () => copy(context, v, '$l copied'),
          trailing: Icon(LucideIcons.copy, size: 16, color: context.g.muted),
        ),
    ],
  );
}

class ProjectDomainsTab extends StatelessWidget {
  const ProjectDomainsTab({super.key, required this.project});
  final Project project;

  void _changed() {
    session.cache.invalidate('pdomains:${project.id}');
    session.cache.invalidate('project:${project.id}');
  }

  Future<void> _add(BuildContext context) async {
    final name = TextEditingController(), branch = TextEditingController();
    final api = session.api!;
    final r = await sheet<Object>(
      context,
      'Add domain',
      (_) => ListenableBuilder(
        listenable: name,
        builder: (_, _) => ActionForm(
          button: 'Add domain',
          enabled: name.text.trim().contains('.'),
          run: () => api.post(
            '/v10/projects/${project.id}/domains',
            body: {
              'name': name.text
                  .trim()
                  .toLowerCase()
                  .replaceFirst(RegExp(r'^https?://'), '')
                  .replaceFirst(RegExp(r'/.*$'), ''),
              if (branch.text.trim().isNotEmpty) 'gitBranch': branch.text.trim(),
            },
          ),
          children: [
            GInput(
              controller: name,
              label: 'Domain',
              hint: 'example.com',
              keyboard: TextInputType.url,
              autofocus: true,
            ),
            GInput(controller: branch, label: 'Git branch (optional)', hint: 'Production', monospace: true),
          ],
        ),
      ),
    );
    if (r == null || !context.mounted) return;
    _changed();
    if (r is Map) _open(context, Json.from(r));
  }

  void _open(BuildContext context, Json d) =>
      sheet<void>(context, '${d['name']}', (_) => _DomainSheet(project, d, _changed));

  @override
  Widget build(BuildContext context) => Watch<Query<List<dynamic>>>(
    create: () {
      final api = session.api!;
      return Query<List<dynamic>>(session.cache, 'pdomains:${project.id}', () async {
        final r = await api.get('/v9/projects/${project.id}/domains', query: {'limit': 100});
        final list = listOf(r['domains']);
        // DNS health is a separate call per domain; one failing must not hide the list.
        await Future.wait([
          for (final d in list)
            if (!'${d['name']}'.endsWith('.vercel.app'))
              api
                  .get('/v6/domains/${d['name']}/config', query: {'projectIdOrName': project.id})
                  .then<void>((c) => d['config'] = c, onError: (Object _) {}),
        ]);
        return list;
      });
    },
    builder: (context, q) {
      final g = context.g, list = listOf(q.data);
      return Body(
        onRefresh: q.refresh,
        children: [
          GButton('Add domain', icon: LucideIcons.plus, kind: Kind.primary, expand: true, onTap: () => _add(context)),
          const SizedBox(height: 16),
          ...queryState(q, skeleton: const SkeletonList(count: 3, height: 68)),
          if (q.data != null && list.isEmpty) const Empty(icon: LucideIcons.globe, title: 'No domains on this project'),
          if (list.isNotEmpty)
            GList(
              children: [
                for (final d in list)
                  Row2(
                    '${d['name']}',
                    subtitle: d['redirect'] != null
                        ? 'Redirects to ${d['redirect']}'
                        : (d['gitBranch'] != null ? 'Branch ${d['gitBranch']}' : 'Production'),
                    onTap: () => _open(context, d),
                    trailing: switch (_health(d)) {
                      _Health.ok => Icon(LucideIcons.circleCheck, size: 18, color: g.blue),
                      _Health.unknown => Icon(LucideIcons.chevronRight, size: 18, color: g.g700),
                      _Health.verify => Badge2('Verify', color: g.amber),
                      _Health.dns => Badge2('Invalid DNS', color: g.red),
                    },
                  ),
              ],
            ),
        ],
      );
    },
  );
}

enum _Health { ok, unknown, verify, dns }

_Health _health(Json d) {
  if (d['verified'] == false) return _Health.verify;
  if ('${d['name']}'.endsWith('.vercel.app')) return _Health.ok;
  final c = d['config'];
  if (c is! Map) return _Health.unknown;
  return c['misconfigured'] == true ? _Health.dns : _Health.ok;
}

class _DomainSheet extends StatefulWidget {
  const _DomainSheet(this.project, this.domain, this.changed);
  final Project project;
  final Json domain;
  final VoidCallback changed;
  @override
  State<_DomainSheet> createState() => _DomainSheetState();
}

class _DomainSheetState extends State<_DomainSheet> {
  late Json d = {...widget.domain};
  bool _busy = false;
  Object? _error;
  String get _path => '/v9/projects/${widget.project.id}/domains/${d['name']}';

  @override
  void initState() {
    super.initState();
    if (d['config'] == null) _check(verify: false);
  }

  Future<void> _check({bool verify = true}) async {
    final api = session.api!;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      Json next = d;
      if (verify && d['verified'] == false) next = {...d, ...Json.from(await api.post('$_path/verify') as Map)};
      final config = '${d['name']}'.endsWith('.vercel.app')
          ? null
          : await api.get('/v6/domains/${d['name']}/config', query: {'projectIdOrName': widget.project.id});
      if (mounted) setState(() => d = {...next, 'config': config});
      widget.changed();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
    if (mounted) setState(() => _busy = false);
  }

  (String, String, String)? get _record {
    final c = d['config'];
    if (c is! Map || c['misconfigured'] != true) return null;
    final name = '${d['name']}', apex = '${d['apexName'] ?? name}';
    String? first(String key) {
      final l = listOf(c[key])..sort((a, b) => (a['rank'] as num).compareTo(b['rank'] as num));
      final v = l.firstOrNull?['value'];
      return v is List ? v.firstOrNull as String? : v as String?;
    }

    if (name == apex) {
      final ip = first('recommendedIPv4');
      return ip == null ? null : ('A', '@', ip);
    }
    final cname = first('recommendedCNAME');
    return cname == null ? null : ('CNAME', name.substring(0, name.length - apex.length - 1), cname);
  }

  Future<void> _redirect() async {
    final api = session.api!, to = TextEditingController(text: '${d['redirect'] ?? ''}');
    var code = (d['redirectStatusCode'] as num?)?.toInt() ?? 308;
    final r = await sheet<Object>(
      context,
      'Redirect ${d['name']}',
      (_) => StatefulBuilder(
        builder: (_, set) => ActionForm(
          button: 'Save',
          run: () => api.patch(
            _path,
            body: {
              'redirect': to.text.trim().isEmpty ? null : to.text.trim(),
              'redirectStatusCode': to.text.trim().isEmpty ? null : code,
            },
          ),
          children: [
            GInput(
              controller: to,
              label: 'Redirect to',
              hint: 'www.example.com',
              keyboard: TextInputType.url,
              help: 'Must be another domain on this project. Leave empty to serve the project.',
            ),
            Chips<int>(
              options: const {308: '308 Permanent', 307: '307 Temporary', 301: '301', 302: '302'},
              selected: {code},
              onTap: (v) => set(() => code = v),
            ),
          ],
        ),
      ),
    );
    if (r is Map && mounted) {
      setState(() => d = {...d, ...Json.from(r)});
      widget.changed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g, api = session.api!, health = _health(d), rec = _record;
    final challenges = d['verified'] == false ? listOf(d['verification']) : const <Json>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 16), child: ErrorNote(_error!)),
        if (health == _Health.ok) Note('Valid configuration', color: g.blue, icon: LucideIcons.circleCheck),
        for (final c in challenges) ...[
          Text(
            'Prove you own this domain by adding this record at your DNS provider.',
            style: sans(14, color: g.muted),
          ),
          const SizedBox(height: 12),
          RecordCard(type: '${c['type']}', name: '${c['domain']}', value: '${c['value']}'),
          const SizedBox(height: 16),
        ],
        if (rec != null) ...[
          Text(
            'Point the domain at Vercel by setting this record at your DNS provider.',
            style: sans(14, color: g.muted),
          ),
          const SizedBox(height: 12),
          RecordCard(type: rec.$1, name: rec.$2, value: rec.$3),
        ],
        const SizedBox(height: 16),
        GButton('Visit', icon: LucideIcons.externalLink, expand: true, onTap: () => openUrl(context, '${d['name']}')),
        const SizedBox(height: 8),
        if (health != _Health.ok) ...[
          GButton('Check again', icon: LucideIcons.refreshCw, expand: true, busy: _busy, onTap: _check),
          const SizedBox(height: 8),
        ],
        GButton('Edit redirect', icon: LucideIcons.cornerUpRight, expand: true, onTap: _redirect),
        const SizedBox(height: 8),
        GButton(
          'Remove from project',
          icon: LucideIcons.trash2,
          expand: true,
          onTap: () async {
            final nav = Navigator.of(context);
            final ok = await confirm(
              context,
              title: 'Remove ${d['name']}?',
              text: 'It will stop serving ${widget.project.name} right away.',
              button: 'Remove domain',
              danger: true,
              done: 'Domain removed',
              run: () => api.delete(_path),
            );
            if (ok) {
              widget.changed();
              nav.pop();
            }
          },
        ),
      ],
    );
  }
}
