import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/query.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/updater.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';
import '../widgets/updates.dart';
import 'appearance.dart';
import 'billing.dart';
import 'domains.dart';
import 'login.dart';
import 'shared_env.dart';
import 'shell.dart';

class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key});

  String _expiry(int? at) {
    if (at == null) return 'No expiry date reported';
    final left = DateTime.fromMillisecondsSinceEpoch(at).difference(DateTime.now()).inDays;
    return left < 0 ? 'Expired ${date(at)}' : 'Expires ${date(at)}${left <= 14 ? ', in $left days' : ''}';
  }

  Future<void> _signOut(BuildContext context, Account a) => confirm(
    context,
    title: 'Remove this token?',
    text: 'It is erased from this phone. The token itself keeps working until you revoke it on vercel.com.',
    button: 'Remove token',
    danger: true,
    run: () async {
      await session.remove(a);
      return true;
    },
  );

  @override
  Widget build(BuildContext context) {
    final g = context.g, a = session.account!, s = session.scope!;
    final soon = a.expiresAt != null && a.expiresAt! - DateTime.now().millisecondsSinceEpoch < 14 * 86400000;
    return Body(
      storageKey: 'settings',
      onRefresh: () async {
        try {
          await session.refreshAccount();
        } catch (e) {
          if (context.mounted) toast(context, messageOf(e), error: true);
        }
      },
      children: [
        Row(
          children: [
            Avatar(hash: a.avatar, seed: a.username, size: 48),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    a.name,
                    style: sans(18, w: FontWeight.w600, color: g.fg),
                  ),
                  Text(a.email ?? a.username, style: sans(14, color: g.muted)),
                ],
              ),
            ),
          ],
        ),
        const Section('Manage'),
        GList(
          children: [
            NavRow(
              LucideIcons.globe,
              'Domains',
              tint: const Color(0xFF3B9EFF),
              subtitle: 'DNS records and new domains',
              onTap: () => push<void>(context, Screen(title: 'Domains', subtitle: s.name, body: const DomainsTab())),
            ),
            NavRow(
              LucideIcons.receipt,
              'Usage and billing',
              tint: const Color(0xFF22B07D),
              onTap: () => push<void>(context, const BillingScreen()),
            ),
            if (s.id != null)
              NavRow(
                LucideIcons.keyRound,
                'Shared variables',
                tint: const Color(0xFFFF9F1C),
                subtitle: 'Used by several projects',
                onTap: () => push<void>(context, const SharedEnvScreen()),
              ),
            NavRow(
              LucideIcons.blocks,
              'Integrations',
              tint: const Color(0xFF9B6BFF),
              onTap: () => push<void>(context, const IntegrationsScreen()),
            ),
            if (s.id != null)
              NavRow(
                LucideIcons.webhook,
                'Webhooks',
                tint: const Color(0xFFFF6FA8),
                onTap: () => push<void>(context, const WebhooksScreen()),
              ),
            if (s.id != null)
              NavRow(
                LucideIcons.users,
                'Members',
                tint: const Color(0xFF14B8E6),
                onTap: () => push<void>(context, MembersScreen(s)),
              ),
          ],
        ),
        const Section('App'),
        GList(
          children: [
            NavRow(
              LucideIcons.palette,
              'Appearance',
              tint: const Color(0xFFFF6FA8),
              subtitle: 'Theme, accent, cards and Home layout',
              onTap: () => push<void>(context, const AppearanceScreen()),
            ),
            NavRow(
              LucideIcons.bell,
              'Notifications and widgets',
              tint: const Color(0xFFFF9F1C),
              onTap: () => push<void>(context, const NotificationsScreen()),
            ),
          ],
        ),
        const Section('Scope'),
        GList(
          children: [
            Row2(
              s.name,
              subtitle: s.slug,
              leading: Avatar(hash: s.avatar, seed: s.slug, size: 28),
              trailing: Icon(LucideIcons.chevronsUpDown, size: 16, color: g.g700),
              onTap: () => showScopes(context),
            ),
            if (s.id != null)
              Row2(
                'Team ID',
                subtitle: s.id,
                trailing: Icon(LucideIcons.copy, size: 15, color: g.g700),
                onTap: () => copy(context, s.id!, 'Team ID copied'),
              ),
          ],
        ),
        const Section('Tokens'),
        GList(
          children: [
            for (final x in session.accounts)
              Row2(
                x.tokenName ?? x.username,
                subtitle: '${x.scopes.length} scope${x.scopes.length == 1 ? '' : 's'}  ·  ${_expiry(x.expiresAt)}',
                leading: Icon(LucideIcons.keyRound, size: 18, color: x == a && soon ? g.amber : g.muted),
                trailing: IconBtn(
                  LucideIcons.trash2,
                  label: 'Remove token',
                  size: 17,
                  color: g.muted,
                  onTap: () => _signOut(context, x),
                ),
              ),
            Row2(
              'Add another token',
              leading: Icon(LucideIcons.plus, size: 18, color: g.muted),
              onTap: () => push<void>(context, const LoginScreen(adding: true)),
            ),
            Row2(
              'Manage tokens on vercel.com',
              leading: Icon(LucideIcons.externalLink, size: 18, color: g.muted),
              onTap: () => openUrl(context, tokenPage),
            ),
          ],
        ),
        const UpdateSettings(),
        const SizedBox(height: 32),
        Press(
          onTap: () => showLicensePage(context: context, applicationName: 'Apex', applicationVersion: appVersion),
          child: Text(
            'Apex $appVersion. Unofficial, not affiliated with Vercel. Licenses',
            style: sans(12, color: g.g700),
          ),
        ),
      ],
    );
  }
}

class MembersScreen extends StatelessWidget {
  const MembersScreen(this.scope, {super.key});
  final Scope scope;
  @override
  Widget build(BuildContext context) => Screen(
    title: 'Members',
    subtitle: scope.name,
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
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}
