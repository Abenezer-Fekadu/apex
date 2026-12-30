import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';

const _roles = {
  'OWNER': 'Everything, including billing and deleting the team',
  'MEMBER': 'Creates and deploys projects, changes most settings',
  'DEVELOPER': 'Deploys; cannot change production settings',
  'SECURITY': 'Firewall and security settings',
  'BILLING': 'Invoices and payment, and reads projects',
  'VIEWER': 'Only looks',
};

/// The people of a team: invite them, change what they may do, remove them.
class MembersScreen extends StatelessWidget {
  const MembersScreen(this.scope, {super.key});
  final Scope scope;

  void _changed() {
    session.cache.invalidate('members');
    session.cache.invalidate('invites');
  }

  Widget _pick(String? value, ValueChanged<String> onTap) => GList(
    children: [
      for (final e in _roles.entries)
        Row2(
          stateLabel(e.key),
          subtitle: e.value,
          trailing: e.key == value ? const Icon(LucideIcons.check, size: 18) : null,
          onTap: () => onTap(e.key),
        ),
    ],
  );

  Future<void> _invite(BuildContext context) async {
    final email = TextEditingController();
    var role = 'MEMBER';
    final r = await sheet<Object>(
      context,
      'Invite someone',
      (_) => StatefulBuilder(
        builder: (c, set) => ActionForm(
          button: 'Send invite',
          enabled: RegExp(r'^\S+@\S+\.\S+$').hasMatch(email.text.trim()),
          run: () => session.api!.post(
            '/v2/teams/${scope.id}/members',
            body: [
              {'email': email.text.trim(), 'role': role},
            ],
          ),
          children: [
            GInput(
              controller: email,
              label: 'Email',
              hint: 'name@example.com',
              keyboard: TextInputType.emailAddress,
              onChanged: (_) => set(() {}),
            ),
            _pick(role, (v) => set(() => role = v)),
          ],
        ),
      ),
      description: 'A new member can add a paid seat to the bill of ${scope.name}.',
    );
    if (r == null || !context.mounted) return;
    _changed();
    toast(context, 'Invite sent');
  }

  void _open(BuildContext context, Json m) {
    final name = '${m['name'] ?? m['username'] ?? m['email']}', path = '/v1/teams/${scope.id}/members/${m['uid']}';
    final own = m['username'] == session.account!.username;
    menu(context, name, [
      MenuAction(LucideIcons.userCog, 'Change role', () async {
        final role = await sheet<String>(
          context,
          'Role of $name',
          (c) => _pick('${m['role']}', (v) => Navigator.pop(c, v)),
        );
        if (role == null || role == m['role'] || !context.mounted) return;
        final ok = await confirm(
          context,
          title: 'Make $name ${stateLabel(role).toLowerCase()}?',
          text: own ? 'This is your own account. You may lose access to this screen.' : _roles[role]!,
          button: 'Change role',
          danger: own,
          done: 'Role changed',
          run: () => session.api!.patch(path, body: {'role': role}),
        );
        if (ok) _changed();
      }),
      if (m['email'] != null) MenuAction(LucideIcons.copy, 'Copy email', () => copy(context, '${m['email']}')),
      if (!own)
        MenuAction(LucideIcons.userMinus, 'Remove from team', () async {
          final ok = await confirm(
            context,
            title: 'Remove $name?',
            text: 'They lose access to every project of ${scope.name} right away.',
            button: 'Remove from team',
            danger: true,
            done: '$name removed',
            run: () => session.api!.delete(path),
          );
          if (ok) _changed();
        }, danger: true),
    ]);
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: 'Members',
    subtitle: scope.name,
    actions: [IconBtn(LucideIcons.userPlus, label: 'Invite someone', onTap: () => _invite(context))],
    body: Watch<PagedQuery>(
      create: () {
        final api = session.api!;
        return PagedQuery(session.cache, 'members', (until) async {
          final r = await api.get('/v3/teams/${scope.id}/members', query: {'limit': 50, 'until': until}, scoped: false);
          return {'items': r['members'], 'next': r['pagination']?['hasNext'] == true ? r['pagination']['next'] : null};
        }, idOf: (m) => '${m['uid']}');
      },
      builder: (context, q) => Body(
        onRefresh: q.refresh,
        onEnd: q.loadMore,
        children: [
          ...queryState(q, skeleton: const SkeletonList(count: 4, height: 56)),
          if (q.items.isNotEmpty)
            GList(
              children: [
                for (final m in q.items)
                  Row2(
                    '${m['name'] ?? m['username']}',
                    subtitle: '${m['email'] ?? m['username']}',
                    leading: Avatar(hash: m['avatar'] as String?, seed: '${m['username']}', size: 28),
                    trailing: Badge2(stateLabel('${m['role'] ?? 'member'}')),
                    onTap: () => _open(context, m),
                  ),
              ],
            ),
          if (q.items.isNotEmpty) _Invites(scope),
        ],
      ),
    ),
  );
}

class _Invites extends StatelessWidget {
  const _Invites(this.scope);
  final Scope scope;
  @override
  Widget build(BuildContext context) => Panel<List<dynamic>>(
    cacheKey: 'invites',
    height: 0,
    load: (api) async =>
        (await api.get('/v3/teams/${scope.id}/members', query: {'limit': 1}, scoped: false))['emailInviteCodes']
            as List? ??
        const [],
    builder: (context, d, _) => d.isEmpty
        ? const SizedBox.shrink()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Section('Waiting for an answer'),
              GList(
                children: [
                  for (final i in listOf(d))
                    Row2(
                      '${i['email'] ?? 'Invite'}',
                      subtitle: [
                        stateLabel('${i['role'] ?? 'member'}'),
                        i['expired'] == true ? 'expired' : 'sent ${ago(i['createdAt'] as num?)}',
                      ].join('  ·  '),
                      trailing: IconBtn(
                        LucideIcons.x,
                        label: 'Cancel invite',
                        size: 17,
                        color: context.g.muted,
                        onTap: () async {
                          final ok = await confirm(
                            context,
                            title: 'Cancel this invite?',
                            text: 'The link sent to ${i['email']} stops working.',
                            button: 'Cancel invite',
                            danger: true,
                            done: 'Invite cancelled',
                            run: () => session.api!.delete('/v1/teams/${scope.id}/invites/${i['id']}'),
                          );
                          if (ok) session.cache.invalidate('invites');
                        },
                      ),
                    ),
                ],
              ),
            ],
          ),
  );
}

/// Every token of this Vercel account, so a lost or leaked one can be ended from the phone.
class TokensScreen extends StatelessWidget {
  const TokensScreen({super.key});

  bool _mine(Json t) {
    final end = '${t['suffix'] ?? ''}';
    return end.isNotEmpty && session.account!.token.endsWith(end);
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: 'API tokens',
    subtitle: session.account!.name,
    body: Body(
      children: [
        Panel<List<dynamic>>(
          cacheKey: 'tokens',
          needs: 'This token may only see its own team, not the tokens of your account.',
          load: (api) async =>
              (await api.get('/v6/user/tokens', query: {'kind': 'access-token'}, scoped: false))['tokens'] as List? ??
              const [],
          builder: (context, d, _) => GList(
            children: [
              for (final t in listOf(d))
                Row2(
                  '${t['name']}',
                  subtitle: [
                    if (t['suffix'] != null) '…${t['suffix']}',
                    'used ${ago(t['activeAt'] as num?)}',
                    if (t['expiresAt'] case final num e)
                      e < DateTime.now().millisecondsSinceEpoch ? 'expired' : 'ends ${date(e)}'
                    else
                      'never ends',
                  ].join('  ·  '),
                  leading: Icon(
                    t['leakedAt'] != null ? LucideIcons.triangleAlert : LucideIcons.keySquare,
                    size: 18,
                    color: t['leakedAt'] != null ? context.g.red : context.g.muted,
                  ),
                  trailing: _mine(t)
                      ? const Badge2('This app')
                      : IconBtn(
                          LucideIcons.trash2,
                          label: 'Revoke ${t['name']}',
                          size: 17,
                          color: context.g.muted,
                          onTap: () async {
                            final ok = await confirm(
                              context,
                              title: 'Revoke ${t['name']}?',
                              text: 'Everything that uses this token stops working right away. This cannot be undone.',
                              button: 'Revoke token',
                              danger: true,
                              done: 'Token revoked',
                              run: () => session.api!.send('DELETE', '/v3/user/tokens/${t['id']}', scoped: false),
                            );
                            if (ok) session.cache.invalidate('tokens');
                          },
                        ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'New tokens are made on vercel.com, so that they are only ever shown there.',
          style: sans(12, color: context.g.g700),
        ),
      ],
    ),
  );
}

/// Where Vercel sends copies of logs, traces and analytics.
class DrainsScreen extends StatelessWidget {
  const DrainsScreen({super.key});

  Future<void> _add(BuildContext context) async {
    final name = TextEditingController(), url = TextEditingController();
    final r = await sheet<Object>(
      context,
      'New log drain',
      (_) => StatefulBuilder(
        builder: (c, set) => ActionForm(
          button: 'Create drain',
          enabled: name.text.trim().isNotEmpty && url.text.trim().startsWith('https://'),
          run: () => session.api!.post(
            '/v1/drains',
            body: {
              'name': name.text.trim(),
              'projects': 'all',
              'schemas': {
                'log': {'version': 'v1'},
              },
              'delivery': {
                'type': 'http',
                'endpoint': url.text.trim(),
                'encoding': 'json',
                'headers': <String, String>{},
              },
            },
          ),
          children: [
            GInput(controller: name, label: 'Name', hint: 'My log server', onChanged: (_) => set(() {})),
            GInput(
              controller: url,
              label: 'Send logs to',
              hint: 'https://logs.example.com/vercel',
              keyboard: TextInputType.url,
              onChanged: (_) => set(() {}),
            ),
          ],
        ),
      ),
      description: 'Sends the logs of every project in ${session.scope!.name} as JSON. Vercel bills drains by volume.',
    );
    if (r != null) session.cache.invalidate('drains');
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: 'Drains',
    subtitle: session.scope!.name,
    actions: [IconBtn(LucideIcons.plus, label: 'New log drain', onTap: () => _add(context))],
    body: Body(
      children: [
        Panel<List<dynamic>>(
          cacheKey: 'drains',
          needs: 'Drains need a Pro or Enterprise plan.',
          load: (api) async => (await api.get('/v1/drains'))['drains'] as List? ?? const [],
          builder: (context, d, _) => d.isEmpty
              ? const Empty(
                  icon: LucideIcons.cable,
                  title: 'No drains',
                  text: 'A drain keeps your logs elsewhere for longer than Vercel does.',
                )
              : GList(
                  children: [
                    for (final x in listOf(d))
                      Row2(
                        '${x['name'] ?? 'Drain'}',
                        subtitle: switch (x['delivery']) {
                          {'endpoint': final String e} => e,
                          {'endpoint': {'traces': final String e}} => e,
                          _ => 'added ${ago(x['createdAt'] as num?)}',
                        },
                        leading: Icon(LucideIcons.cable, size: 18, color: context.g.muted),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (x['disabledAt'] != null) Badge2('Off', color: context.g.amber),
                            IconBtn(
                              LucideIcons.trash2,
                              label: 'Delete drain',
                              size: 17,
                              color: context.g.muted,
                              onTap: () async {
                                final ok = await confirm(
                                  context,
                                  title: 'Delete ${x['name'] ?? 'this drain'}?',
                                  text: 'Nothing more is sent there.',
                                  button: 'Delete drain',
                                  danger: true,
                                  done: 'Drain deleted',
                                  run: () => session.api!.delete('/v1/drains/${x['id']}'),
                                );
                                if (ok) session.cache.invalidate('drains');
                              },
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    ),
  );
}
