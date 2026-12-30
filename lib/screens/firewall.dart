import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/charts.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';

const _managed = {
  'bot_protection': ('Bot protection', 'Challenges traffic that does not come from a browser', ['log', 'challenge']),
  'ai_bots': ('AI bots', 'Crawlers that collect data for AI models', ['log', 'deny']),
  'vercel_ruleset': ('Vercel ruleset', 'Rules Vercel maintains against known threats', ['log', 'challenge', 'deny']),
  'owasp': ('OWASP core rules', 'Common attacks such as SQL injection', ['log', 'challenge', 'deny']),
  'traffic_sources': ('Traffic sources', 'Rules by where traffic comes from', ['log', 'challenge', 'deny']),
};
const _actions = {'deny': 'Deny', 'challenge': 'Challenge', 'log': 'Log only', 'bypass': 'Bypass'};
String _act(Object? a) => _actions[a] ?? stateLabel('${a ?? ''}'.replaceAll('_', ' ').toUpperCase());

Color _tone(Geist g, Object? a) => switch (a) {
  'deny' || 'block' => g.red,
  'challenge' || 'rate_limit' => g.amber,
  'bypass' || 'allow' => g.green,
  _ => g.muted,
};

const _ops = {
  'eq': 'is',
  'neq': 'is not',
  'inc': 'is one of',
  'ninc': 'is not one of',
  'pre': 'starts with',
  'suf': 'ends with',
  'sub': 'contains',
  're': 'matches',
  'ex': 'exists',
  'nex': 'does not exist',
  'gt': '>',
  'gte': '≥',
  'lt': '<',
  'lte': '≤',
};

/// A rule's conditions as a sentence.
String ruleText(Json rule) => [
  for (final grp in listOf(rule['conditionGroup']))
    [
      for (final c in listOf(grp['conditions']))
        [
          '${c['type']}'.replaceAll('_', ' '),
          if (c['key'] != null) '${c['key']}',
          if (c['neg'] == true) 'not',
          _ops[c['op']] ?? '${c['op']}',
          if (c['value'] is List) (c['value'] as List).join(', ') else if (c['value'] != null) '${c['value']}',
        ].join(' '),
    ].join(' and '),
].where((s) => s.isNotEmpty).join(', or ');

class FirewallScreen extends StatelessWidget {
  const FirewallScreen(this.project, {super.key});
  final Project project;

  Future<void> _write(String action, {String? id, Object? value}) async {
    await session.api!.patch(
      '/v1/security/firewall/config',
      query: {'projectId': project.id},
      // Everything but a plain setting names the rule it is about, null for a new one.
      body: {'action': action, if (action != 'firewallEnabled') 'id': id, 'value': value},
    );
    session.cache.invalidate('firewall:${project.id}');
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return Screen(
      title: 'Firewall',
      subtitle: project.name,
      body: Watch<Query<Json>>(
        create: () {
          final api = session.api!;
          return Query<Json>(session.cache, 'firewall:${project.id}:config', () async {
            try {
              final r = await api.get('/v1/security/firewall/config/active', query: {'projectId': project.id});
              return r is Map ? Json.from(r) : <String, dynamic>{};
            } on ApiException catch (e) {
              // Nothing was ever set up for this project.
              if (e.status == 404) return <String, dynamic>{};
              rethrow;
            }
          });
        },
        builder: (context, q) {
          final c = q.data;
          final on = c?['firewallEnabled'] == true;
          return Body(
            onRefresh: () async {
              session.cache.invalidate('firewall:${project.id}');
              await q.refresh();
            },
            children: [
              if (c == null && q.error == null) const SkeletonList(count: 4, height: 120),
              if (q.error != null)
                refused(q.error!)
                    ? Locked('This token cannot manage the firewall.', detail: messageOf(q.error!))
                    : ErrorNote(q.error!, onRetry: q.refresh),
              if (c != null) ...[
                _Attack(project),
                _Traffic(project),
                const Section('Protection'),
                GList(
                  children: [
                    Row2(
                      'Firewall rules',
                      subtitle: on
                          ? 'Your rules are applied to every request'
                          : 'Rules below are saved but not applied',
                      leading: Icon(LucideIcons.brickWallShield, size: 19, color: on ? g.green : g.muted),
                      trailing: GSwitch(
                        on,
                        label: 'Firewall rules',
                        (v) => v
                            ? act(context, () => _write('firewallEnabled', value: true), done: 'Firewall on')
                            : confirm(
                                context,
                                title: 'Turn off firewall rules?',
                                text: 'Your custom, IP and managed rules stop applying. Vercel’s automatic DDoS protection stays on.',
                                button: 'Turn off',
                                danger: true,
                                done: 'Firewall rules off',
                                run: () async {
                                  await _write('firewallEnabled', value: false);
                                  return true;
                                },
                              ),
                      ),
                    ),
                    AttackModeRow(project),
                  ],
                ),
                const Section('Managed rules'),
                GList(
                  children: [
                    for (final e in _managed.entries)
                      if (e.key != 'traffic_sources' || c['managedRules']?[e.key] != null)
                        _managedRow(
                          context,
                          e.key,
                          e.value,
                          c['managedRules'] is Map ? c['managedRules'][e.key] : null,
                        ),
                  ],
                ),
                Section(
                  'Custom rules',
                  trailing: GButton('Add', icon: LucideIcons.plus, small: true, onTap: () => _addRule(context)),
                ),
                if (listOf(c['rules']).isEmpty)
                  GCard(
                    child: Text(
                      'No custom rules. Add one to block a path, a country or a user agent.',
                      style: sans(14, color: g.muted),
                    ),
                  )
                else
                  GList(children: [for (final r in listOf(c['rules'])) _ruleRow(context, r)]),
                Section(
                  'IP rules',
                  trailing: GButton('Add', icon: LucideIcons.plus, small: true, onTap: () => _addIp(context)),
                ),
                if (listOf(c['ips']).isEmpty)
                  GCard(
                    child: Text('No addresses are blocked or allowed.', style: sans(14, color: g.muted)),
                  )
                else
                  GList(
                    children: [
                      for (final ip in listOf(c['ips']))
                        Row2(
                          '${ip['ip']}',
                          titleStyle: mono(13, w: FontWeight.w500, color: g.fg),
                          subtitle: [
                            '${ip['hostname'] ?? ''}'.isEmpty || ip['hostname'] == '*'
                                ? 'All domains'
                                : '${ip['hostname']}',
                            if ('${ip['notes'] ?? ''}'.isNotEmpty) '${ip['notes']}',
                          ].join('  ·  '),
                          trailing: Badge2(_act(ip['action']), color: _tone(g, ip['action'])),
                          onTap: () => menu(context, '${ip['ip']}', [
                            MenuAction(LucideIcons.copy, 'Copy address', () => copy(context, '${ip['ip']}')),
                            MenuAction(
                              LucideIcons.trash2,
                              'Remove rule',
                              danger: true,
                              () => act(context, () => _write('ip.remove', id: '${ip['id']}'), done: 'Rule removed'),
                            ),
                          ]),
                        ),
                    ],
                  ),
                _Bypass(project),
                const Section('Recent events'),
                _Events(project),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _managedRow(BuildContext context, String id, (String, String, List<String>) info, Object? now) {
    final g = context.g;
    final active = now is Map && now['active'] == true;
    final action = now is Map ? now['action'] : null;
    return Row2(
      info.$1,
      subtitle: info.$2,
      trailing: Badge2(active ? _act(action ?? 'log') : 'Off', color: active ? _tone(g, action) : null),
      onTap: () async {
        final v = await pick(context, info.$1, {
          'off': 'Off',
          for (final a in info.$3) a: _actions[a]!,
        }, selected: active ? '${action ?? 'log'}' : 'off');
        if (v == null || !context.mounted) return;
        await act(
          context,
          () => _write(
            'managedRules.update',
            id: id,
            value: v == 'off' ? {'active': false} : {'active': true, 'action': v},
          ),
        );
      },
    );
  }

  Widget _ruleRow(BuildContext context, Json r) {
    final g = context.g;
    final m = r['action'] is Map ? (r['action'] as Map)['mitigate'] : null;
    final a = m is Map ? m['action'] : null;
    final active = r['active'] == true;
    Future<void> toggle(bool v) => act(context, () {
      final value = Json.from(r)
        ..removeWhere((k, x) => k == 'id' || k == 'valid' || k == 'validationErrors' || x == null);
      return _write('rules.update', id: '${r['id']}', value: {...value, 'active': v});
    }, done: v ? 'Rule on' : 'Rule off');
    return Row2(
      '${r['name']}',
      subtitle: '${_act(a)} when ${ruleText(r)}',
      leading: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(shape: BoxShape.circle, color: active ? _tone(g, a) : g.g500),
      ),
      trailing: GSwitch(active, toggle, label: '${r['name']}'),
      onTap: () => sheet<void>(
        context,
        '${r['name']}',
        (c) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if ('${r['description'] ?? ''}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text('${r['description']}', style: sans(14, color: g.muted)),
              ),
            KV('Then', Text(_act(a))),
            KV('When', Text(ruleText(r))),
            if (m is Map && m['rateLimit'] is Map)
              KV('Limit', Text('${m['rateLimit']['limit']} requests per ${m['rateLimit']['window']}s')),
            const SizedBox(height: 16),
            GButton(
              'Delete rule',
              kind: Kind.danger,
              expand: true,
              onTap: () async {
                Navigator.pop(c);
                await act(context, () => _write('rules.remove', id: '${r['id']}'), done: 'Rule deleted');
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addIp(BuildContext context) async {
    final ip = TextEditingController(), note = TextEditingController();
    var action = 'deny';
    final ok = await sheet<Object>(
      context,
      'Add an IP rule',
      (_) => StatefulBuilder(
        builder: (c, set) => ActionForm(
          button: 'Add rule',
          enabled: RegExp(r'^[0-9a-fA-F.:]+(/\d{1,3})?$').hasMatch(ip.text.trim()),
          run: () async {
            await _write(
              'ip.insert',
              value: {
                'ip': ip.text.trim(),
                'hostname': '*',
                'action': action,
                if (note.text.trim().isNotEmpty) 'notes': note.text.trim(),
              },
            );
            return true;
          },
          children: [
            Segments<String>(options: _actions, value: action, onTap: (v) => set(() => action = v)),
            GInput(
              controller: ip,
              label: 'Address or range',
              hint: '203.0.113.7 or 203.0.113.0/24',
              monospace: true,
              onChanged: (_) => set(() {}),
            ),
            GInput(controller: note, label: 'Note (optional)', hint: 'Why this rule exists'),
          ],
        ),
      ),
      description: 'Applies to every domain of ${project.name}.',
    );
    if (ok != null && context.mounted) toast(context, 'Rule added');
  }

  Future<void> _addRule(BuildContext context) async {
    const types = {
      'path': ('Path', 'pre', '/admin'),
      'geo_country': ('Country', 'eq', 'US'),
      'user_agent': ('User agent', 'sub', 'curl'),
      'method': ('Method', 'eq', 'POST'),
      'host': ('Domain', 'eq', 'example.com'),
      'geo_as_number': ('Network (ASN)', 'eq', '13335'),
    };
    final name = TextEditingController(), value = TextEditingController();
    var type = 'path', action = 'deny';
    final ok = await sheet<Object>(
      context,
      'New firewall rule',
      (_) => StatefulBuilder(
        builder: (c, set) {
          final t = types[type]!;
          final v = type == 'geo_country' || type == 'method' ? value.text.trim().toUpperCase() : value.text.trim();
          return ActionForm(
            button: 'Add rule',
            enabled: name.text.trim().isNotEmpty && v.isNotEmpty,
            run: () async {
              await _write(
                'rules.insert',
                value: {
                  'name': name.text.trim(),
                  'active': true,
                  'conditionGroup': [
                    {
                      'conditions': [
                        {'type': type, 'op': t.$2, 'value': v},
                      ],
                    },
                  ],
                  'action': {
                    'mitigate': {'action': action},
                  },
                },
              );
              return true;
            },
            children: [
              GInput(controller: name, label: 'Name', hint: 'Block admin', onChanged: (_) => set(() {})),
              SelectField(
                label: 'When',
                value: '${t.$1} ${_ops[t.$2]}',
                onTap: () async {
                  final p = await pick(c, 'When', {
                    for (final e in types.entries) e.key: '${e.value.$1} ${_ops[e.value.$2]}',
                  }, selected: type);
                  if (p != null) set(() => type = p);
                },
              ),
              GInput(controller: value, label: 'Value', hint: t.$3, monospace: true, onChanged: (_) => set(() {})),
              Segments<String>(options: _actions, value: action, onTap: (a) => set(() => action = a)),
            ],
          );
        },
      ),
      description:
          'Goes live right away. Rules with several conditions can be built on vercel.com and switched on or off here.',
    );
    if (ok != null && context.mounted) toast(context, 'Rule added');
  }
}

/// Challenge-everyone switch, shared with project settings.
class AttackModeRow extends StatelessWidget {
  const AttackModeRow(this.project, {super.key});
  final Project project;
  @override
  Widget build(BuildContext context) => Watch<Query<Json>>(
    // Reads the project again so the switch follows its own changes.
    create: () {
      final api = session.api!;
      return Query<Json>(
        session.cache,
        'project:${project.id}',
        () async => await api.get('/v9/projects/${project.id}') as Json,
      );
    },
    builder: (context, q) {
      final on = Project(q.data ?? project.j).attackMode;
      return Row2(
        'Attack mode',
        subtitle: 'Challenge every visitor for the next 24 hours',
        leading: Icon(LucideIcons.shieldAlert, size: 19, color: on ? context.g.amber : context.g.muted),
        trailing: GSwitch(on, label: 'Attack mode', (on) async {
          final ok = await confirm(
            context,
            title: on ? 'Turn on attack mode?' : 'Turn off attack mode?',
            text: on
                ? 'All visitors see a browser check first. API clients and webhooks may be blocked while it is on. It ends by itself after 24 hours.'
                : 'Visitors reach your site directly again.',
            button: on ? 'Turn on' : 'Turn off',
            done: on ? 'Attack mode on' : 'Attack mode off',
            run: () => session.api!.post(
              '/v1/security/attack-mode',
              body: {
                'projectId': project.id,
                'attackModeEnabled': on,
                if (on) 'attackModeActiveUntil': DateTime.now().add(const Duration(hours: 24)).millisecondsSinceEpoch,
              },
            ),
          );
          if (ok) {
            session.cache.invalidate('project:${project.id}');
            session.cache.invalidate('projects:');
          }
        }),
      );
    },
  );
}

class _Attack extends StatelessWidget {
  const _Attack(this.project);
  final Project project;
  @override
  Widget build(BuildContext context) => Watch<Query<List<dynamic>>>(
    create: () {
      final api = session.api!;
      return Query<List<dynamic>>(session.cache, 'firewall:${project.id}:attack', () async {
        final r = await api.get('/v1/security/firewall/attack-status', query: {'projectId': project.id, 'since': 1});
        return r is Map ? (r['anomalies'] as List? ?? const []) : const [];
      });
    },
    builder: (context, q) {
      final g = context.g, list = listOf(q.data);
      if (q.data == null) return const SizedBox();
      return Note(
        list.isEmpty
            ? 'No attacks detected in the last 24 hours.'
            : '${list.length} traffic spike${list.length == 1 ? '' : 's'} flagged in the last 24 hours, the latest ${ago(list.map((a) => a['startTime'] as num).reduce((a, b) => a > b ? a : b))}.',
        color: list.isEmpty ? g.green : g.red,
        icon: list.isEmpty ? LucideIcons.shieldCheck : LucideIcons.shieldAlert,
      );
    },
  );
}

/// Counts of what the firewall did in the last day.
class _Traffic extends StatelessWidget {
  const _Traffic(this.project);
  final Project project;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Panel<Map<String, dynamic>>(
      cacheKey: 'firewall:${project.id}:summary',
      height: 84,
      needs: 'Firewall events are not included for this token or plan.',
      load: (api) async {
        final now = DateTime.now().millisecondsSinceEpoch;
        return Json.from(
          await api.get(
            '/v1/security/firewall/events/summary',
            query: {'projectId': project.id, 'startTimestamp': now - 86400000, 'endTimestamp': now},
          ) as Map,
        );
      },
      builder: (context, d, _) {
        final by = d['byAction'] is Map ? d['byAction'] as Map : const {};
        double n(Object? v) => v is num ? v.toDouble() : 0;
        return StatGrid(across: 3, [
          Stat('Blocks', n(by['deny']), color: context.g.red, note: 'last 24h'),
          Stat('Challenges', n(by['challenge']), color: context.g.amber, note: 'last 24h'),
          Stat('Blocked IPs', n(d['blockingIps']), note: 'last 24h'),
        ]);
      },
    ),
  );
}

class _Events extends StatelessWidget {
  const _Events(this.project);
  final Project project;
  @override
  Widget build(BuildContext context) => Panel<List<dynamic>>(
    cacheKey: 'firewall:${project.id}:events',
    height: 160,
    needs: 'Firewall events are not included for this token or plan.',
    load: (api) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final r = await api.get(
        '/v1/security/firewall/events',
        query: {'projectId': project.id, 'startTimestamp': now - 86400000 * 3, 'endTimestamp': now, 'limit': 30},
      );
      return r['actions'] as List? ?? const [];
    },
    builder: (context, d, _) {
      final g = context.g, list = listOf(d);
      if (list.isEmpty) {
        return GCard(
          child: Text('Nothing in the last 3 days.', style: sans(14, color: g.muted)),
        );
      }
      return GList(
        children: [
          for (final e in list)
            Row2(
              '${e['public_ip']}',
              titleStyle: mono(13, w: FontWeight.w500, color: g.fg),
              subtitle: [
                if ('${e['ruleName'] ?? ''}'.isNotEmpty) '${e['ruleName']}',
                '${e['host']}',
                ago(DateTime.tryParse('${e['startTime']}')?.millisecondsSinceEpoch),
              ].join('  ·  '),
              trailing: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Badge2(_act(e['action']), color: _tone(g, e['action'])),
                  const SizedBox(height: 4),
                  Text('${e['count']}×', style: mono(12, color: g.muted)),
                ],
              ),
              onTap: () => copy(context, '${e['public_ip']}', 'Address copied'),
            ),
        ],
      );
    },
  );
}

/// Addresses that Vercel's own attack protection never stops.
class _Bypass extends StatelessWidget {
  const _Bypass(this.project);
  final Project project;
  static const _path = '/v1/security/firewall/bypass';
  String get _key => 'bypass:${project.id}';

  Future<void> _add(BuildContext context) async {
    final ip = TextEditingController(), note = TextEditingController();
    final r = await sheet<Object>(
      context,
      'Always let through',
      (_) => ListenableBuilder(
        listenable: ip,
        builder: (_, _) => ActionForm(
          button: 'Let through',
          enabled: RegExp(r'^[0-9a-fA-F:.]+(/\d{1,3})?$').hasMatch(ip.text.trim()),
          run: () => session.api!.post(
            _path,
            query: {'projectId': project.id},
            body: {
              'projectScope': true,
              'sourceIp': ip.text.trim(),
              if (note.text.trim().isNotEmpty) 'note': note.text.trim(),
            },
          ),
          children: [
            GInput(controller: ip, label: 'IP address or range', hint: '203.0.113.7', monospace: true),
            GInput(controller: note, label: 'Note', hint: 'Office', capitals: true),
          ],
        ),
      ),
      description:
          'For servers you trust, such as a proxy or a monitoring service. Your own rules still apply to them.',
    );
    if (r != null) session.cache.invalidate(_key);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Section(
        'Always let through',
        trailing: IconBtn(LucideIcons.plus, label: 'Let an address through', onTap: () => _add(context)),
      ),
      Panel<List<dynamic>>(
        cacheKey: _key,
        height: 60,
        needs: 'Letting addresses through needs a Pro or Enterprise plan.',
        load: (api) async =>
            (await api.get(_path, query: {'projectId': project.id, 'limit': 100}))['result'] as List? ?? const [],
        builder: (context, d, _) => d.isEmpty
            ? Text('No addresses.', style: sans(14, color: context.g.muted))
            : GList(
                children: [
                  for (final b in listOf(d))
                    Row2(
                      '${b['Ip']}',
                      subtitle: [
                        if ('${b['Note'] ?? ''}'.isNotEmpty) b['Note'],
                        b['Domain'] == '*' ? 'Every domain' : b['Domain'],
                      ].join('  ·  '),
                      trailing: IconBtn(
                        LucideIcons.trash2,
                        label: 'Remove ${b['Ip']}',
                        size: 17,
                        color: context.g.muted,
                        onTap: () async {
                          final whole = b['IsProjectRule'] == true || b['Domain'] == '*';
                          final ok = await confirm(
                            context,
                            title: 'Remove ${b['Ip']}?',
                            text: 'Vercel may stop its requests again.',
                            button: 'Remove',
                            danger: true,
                            done: 'Address removed',
                            run: () => session.api!.delete(
                              _path,
                              query: {'projectId': project.id},
                              body: {if (whole) 'projectScope': true else 'domain': b['Domain'], 'sourceIp': b['Ip']},
                            ),
                          );
                          if (ok) session.cache.invalidate(_key);
                        },
                      ),
                    ),
                ],
              ),
      ),
    ],
  );
}
