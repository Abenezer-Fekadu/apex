import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/numbers.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';

class DomainsTab extends StatelessWidget {
  const DomainsTab({super.key});

  Future<void> _add(BuildContext context) async {
    final name = TextEditingController(), api = session.api!;
    final r = await sheet<Object>(
      context,
      'Add domain',
      (_) => ListenableBuilder(
        listenable: name,
        builder: (_, _) => ActionForm(
          button: 'Add domain',
          enabled: name.text.trim().contains('.'),
          run: () => api.post('/v7/domains', body: {'name': name.text.trim().toLowerCase(), 'method': 'add'}),
          children: [
            GInput(controller: name, label: 'Domain you already own', hint: 'example.com', keyboard: TextInputType.url),
          ],
        ),
      ),
      description: 'To put a domain on a site, add it from that project instead.',
    );
    if (r != null && context.mounted) {
      toast(context, 'Domain added');
      session.cache.invalidate('domains');
    }
  }

  @override
  Widget build(BuildContext context) => Watch<PagedQuery>(
    create: () {
      final api = session.api!;
      return PagedQuery(session.cache, 'domains', (until) async {
        final r = await api.get('/v5/domains', query: {'limit': 50, 'until': until});
        return {'items': r['domains'], 'next': r['pagination']?['next']};
      }, idOf: (d) => '${d['name']}');
    },
    builder: (context, q) {
      final g = context.g;
      return Body(
        storageKey: 'domains',
        onRefresh: q.refresh,
        onEnd: q.loadMore,
        children: [
          Row(
            children: [
              Expanded(
                child: GButton(
                  'Add domain',
                  icon: LucideIcons.plus,
                  kind: Kind.primary,
                  expand: true,
                  onTap: () => _add(context),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GButton(
                  'Find a new one',
                  icon: LucideIcons.search,
                  expand: true,
                  onTap: () => sheet<void>(context, 'Find a domain', (_) => const _Finder()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...queryState(q, skeleton: const SkeletonList(count: 4, height: 68)),
          if (q.data != null && q.items.isEmpty)
            const Empty(
              icon: LucideIcons.globe,
              title: 'No domains in this scope',
              text: 'Addresses ending in vercel.app are listed on each project.',
            ),
          if (q.items.isNotEmpty)
            GList(
              children: [
                for (final d in q.items)
                  Row2(
                    '${d['name']}',
                    subtitle: [
                      d['serviceType'] == 'zeit.world' ? 'Vercel DNS' : 'External DNS',
                      if (d['expiresAt'] != null)
                        '${d['renew'] == true ? 'Renews' : 'Expires'} ${date(d['expiresAt'] as num)}',
                    ].join('  ·  '),
                    onTap: () => push<void>(context, DomainScreen(d)),
                    trailing: d['verified'] == false
                        ? Badge2('Unverified', color: g.amber)
                        : Icon(LucideIcons.chevronRight, size: 18, color: g.g700),
                  ),
              ],
            ),
          if (q.loadingMore)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: Spinner()),
            ),
        ],
      );
    },
  );
}

/// Checks whether a name is free and what it costs. Buying needs contact details, so that stays on vercel.com.
class _Finder extends StatefulWidget {
  const _Finder();
  @override
  State<_Finder> createState() => _FinderState();
}

class _FinderState extends State<_Finder> {
  final _name = TextEditingController();
  bool _busy = false;
  Object? _error;
  String? _asked;
  bool _free = false;
  Json _price = {};

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    final name = _name.text.trim().toLowerCase(), api = session.api!;
    setState(() {
      _busy = true;
      _error = null;
      _asked = null;
    });
    try {
      final a = await api.get('/v1/registrar/domains/$name/availability');
      _free = a is Map && a['available'] == true;
      _price = _free ? Json.from(await api.get('/v1/registrar/domains/$name/price') as Map) : {};
      _asked = name;
    } catch (e) {
      _error = e;
    }
    if (mounted) setState(() => _busy = false);
  }

  String _cost(Object? v) => num.tryParse('$v') == null ? 'unknown' : money(num.parse('$v'));

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GInput(
          controller: _name,
          hint: 'example.com',
          keyboard: TextInputType.url,
          autofocus: true,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        GButton(
          'Check',
          kind: Kind.primary,
          expand: true,
          busy: _busy,
          onTap: RegExp(r'^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$').hasMatch(_name.text.trim()) ? _look : null,
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: ErrorNote(_error!)),
        if (_asked != null) ...[
          const SizedBox(height: 14),
          Note(
            _free
                ? '$_asked is free: ${_cost(_price['purchasePrice'])} for ${_price['years']} year${_price['years'] == 1 ? '' : 's'}, then ${_cost(_price['renewalPrice'])}.'
                : '$_asked is taken.',
            color: _free ? g.green : g.amber,
            icon: _free ? LucideIcons.circleCheck : LucideIcons.circleX,
          ),
          if (_free) ...[
            const SizedBox(height: 12),
            GButton(
              'Buy on vercel.com',
              icon: LucideIcons.externalLink,
              expand: true,
              onTap: () => openUrl(context, 'https://vercel.com/domains/search?q=$_asked'),
            ),
          ],
        ],
      ],
    );
  }
}

/// DNS records of one domain.
class DomainScreen extends StatelessWidget {
  const DomainScreen(this.domain, {super.key});
  final Json domain;
  String get name => '${domain['name']}';
  String get _key => 'dns:$name';

  Future<void> _edit(BuildContext context, Json? r) async {
    final ok = await sheet<Object>(
      context,
      r == null ? 'Add DNS record' : 'Edit DNS record',
      (_) => _RecordForm(name, r),
    );
    if (ok != null && context.mounted) {
      toast(context, 'Record saved');
      session.cache.invalidate(_key);
    }
  }

  void _actions(BuildContext context, Json r) {
    final api = session.api!;
    final host = '${r['name']}'.isEmpty ? name : '${r['name']}.$name';
    menu(context, '${r['type']}  $host', [
      MenuAction(LucideIcons.copy, 'Copy value', () => copy(context, '${r['value']}')),
      if (!const {'SRV', 'HTTPS'}.contains(r['type'])) MenuAction(LucideIcons.pencil, 'Edit', () => _edit(context, r)),
      MenuAction(LucideIcons.trash2, 'Delete', () async {
        final ok = await confirm(
          context,
          title: 'Delete this record?',
          text: '${r['type']} $host → ${r['value']}',
          button: 'Delete record',
          danger: true,
          done: 'Record deleted',
          run: () => api.delete('/v2/domains/$name/records/${r['id']}'),
        );
        if (ok) session.cache.invalidate(_key);
      }, danger: true),
    ]);
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: name,
    subtitle: domain['serviceType'] == 'zeit.world' ? 'Vercel DNS' : 'External DNS',
    actions: [
      IconBtn(
        LucideIcons.trash2,
        label: 'Delete domain',
        size: 18,
        onTap: () async {
          final nav = Navigator.of(context), api = session.api!;
          final ok = await confirm(
            context,
            title: 'Delete $name?',
            text: 'It is removed from this scope and from every project using it, along with its DNS records.',
            button: 'Delete domain',
            danger: true,
            typeToConfirm: name,
            done: 'Domain deleted',
            run: () => api.delete('/v6/domains/$name'),
          );
          if (ok) {
            nav.pop();
            session.cache.invalidate('domains');
          }
        },
      ),
    ],
    body: Watch<PagedQuery>(
      create: () {
        final api = session.api!;
        return PagedQuery(session.cache, _key, (until) async {
          final r = await api.get('/v5/domains/$name/records', query: {'limit': 50, 'until': until});
          return {'items': r['records'], 'next': r['pagination']?['next']};
        }, idOf: (r) => '${r['id']}');
      },
      builder: (context, q) {
        final g = context.g;
        return Body(
          onRefresh: q.refresh,
          onEnd: q.loadMore,
          children: [
            if (domain['serviceType'] != 'zeit.world')
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Note(
                  'This domain uses another DNS provider. Records here only apply if you switch it to Vercel nameservers.',
                ),
              ),
            GButton(
              'Add record',
              icon: LucideIcons.plus,
              kind: Kind.primary,
              expand: true,
              onTap: () => _edit(context, null),
            ),
            const SizedBox(height: 16),
            ...queryState(q, skeleton: const SkeletonList(count: 5, height: 68)),
            if (q.data != null && q.items.isEmpty) const Empty(icon: LucideIcons.list, title: 'No DNS records'),
            if (q.items.isNotEmpty)
              GList(
                children: [
                  for (final r in q.items)
                    Press(
                      onTap: r['creator'] == 'system'
                          ? () => copy(context, '${r['value']}')
                          : () => _actions(context, r),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 58,
                              child: Text(
                                '${r['type']}',
                                style: mono(12, w: FontWeight.w600, color: g.fg),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${r['name']}'.isEmpty ? '@' : '${r['name']}',
                                    style: sans(14, w: FontWeight.w500, color: g.fg),
                                  ),
                                  Text(
                                    '${r['value']}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: mono(12, color: g.muted),
                                  ),
                                ],
                              ),
                            ),
                            if (r['creator'] == 'system')
                              const Badge2('Default')
                            else
                              Text('${r['ttl'] ?? 60}s', style: sans(12, color: g.g700)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    ),
  );
}

class _RecordForm extends StatefulWidget {
  const _RecordForm(this.domain, this.record);
  final String domain;
  final Json? record;
  @override
  State<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<_RecordForm> {
  late final r = widget.record;
  late String _type = '${r?['type'] ?? 'A'}';
  late final _name = TextEditingController(text: '${r?['name'] ?? ''}');
  late final _value = TextEditingController(text: '${r?['value'] ?? ''}');
  late final _ttl = TextEditingController(text: '${r?['ttl'] ?? 60}');
  late final _prio = TextEditingController(text: '${r?['mxPriority'] ?? r?['priority'] ?? 10}');
  static const _hints = {
    'A': '76.76.21.21',
    'AAAA': '2001:db8::1',
    'CNAME': 'target.example.com',
    'ALIAS': 'target.example.com',
    'MX': 'mail.example.com',
    'TXT': 'v=spf1 include:…',
    'NS': 'ns1.example.com',
    'CAA': '0 issue "letsencrypt.org"',
  };

  @override
  void dispose() {
    for (final c in [_name, _value, _ttl, _prio]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final api = session.api!;
    final ttl = int.tryParse(_ttl.text), prio = int.tryParse(_prio.text);
    return ActionForm(
      button: 'Save record',
      enabled: _value.text.trim().isNotEmpty && ttl != null && ttl >= 60 && (_type != 'MX' || prio != null),
      run: () {
        final body = {
          'name': _name.text.trim() == '@' ? '' : _name.text.trim(),
          'type': _type,
          'value': _value.text.trim(),
          'ttl': ttl,
          if (_type == 'MX') 'mxPriority': prio,
        };
        return r == null
            ? api.post('/v2/domains/${widget.domain}/records', body: body)
            : api.patch('/v1/domains/records/${r!['id']}', body: body);
      },
      children: [
        SelectField(
          label: 'Type',
          value: _type,
          onTap: () async {
            final v = await pick(context, 'Record type', {for (final k in _hints.keys) k: k}, selected: _type);
            if (v != null && mounted) setState(() => _type = v);
          },
        ),
        GInput(controller: _name, label: 'Name', hint: '@ for ${widget.domain}', monospace: true),
        GInput(
          controller: _value,
          label: 'Value',
          hint: _hints[_type],
          monospace: true,
          onChanged: (_) => setState(() {}),
        ),
        if (_type == 'MX')
          GInput(
            controller: _prio,
            label: 'Priority',
            keyboard: TextInputType.number,
            onChanged: (_) => setState(() {}),
          ),
        GInput(
          controller: _ttl,
          label: 'TTL in seconds',
          keyboard: TextInputType.number,
          error: ttl == null || ttl < 60 ? 'Use 60 or more' : null,
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }
}
