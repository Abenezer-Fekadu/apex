import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';
import '../widgets/updates.dart';
import 'activity.dart';
import 'deployments.dart';
import 'domains.dart';
import 'login.dart';
import 'projects.dart';
import 'settings.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _i = 0;
  static const _tabs = [
    (LucideIcons.layoutGrid, 'Projects'),
    (LucideIcons.rocket, 'Deployments'),
    (LucideIcons.activity, 'Activity'),
    (LucideIcons.globe, 'Domains'),
    (LucideIcons.settings, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return PopScope(
      canPop: _i == 0,
      onPopInvokedWithResult: (did, _) {
        if (!did) setState(() => _i = 0);
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              const _Header(),
              const Hairline(),
              Expanded(
                child: switch (_i) {
                  0 => const ProjectsTab(),
                  1 => const DeploymentsTab(),
                  2 => const ActivityTab(),
                  3 => const DomainsTab(),
                  _ => const SettingsTab(),
                },
              ),
              const UpdateBanner(),
            ],
          ),
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: g.bg1,
            border: Border(top: BorderSide(color: g.border)),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 60,
              child: Row(
                children: [
                  for (final (i, t) in _tabs.indexed)
                    Expanded(
                      child: Semantics(
                        selected: i == _i,
                        child: Press(
                          onTap: () => setState(() => _i = i),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(t.$1, size: 20, color: i == _i ? g.fg : g.g700),
                              const SizedBox(height: 4),
                              Text(
                                t.$2,
                                maxLines: 1,
                                textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                                style: sans(11, w: FontWeight.w500, color: i == _i ? g.fg : g.g700, height: 1.2),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) {
    final g = context.g, s = session.scope!;
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          const SizedBox(width: gutter),
          const Mark(size: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text('/', style: sans(20, color: g.g500, spacing: 0)),
          ),
          Expanded(
            child: Press(
              label: 'Switch scope',
              onTap: () => showScopes(context),
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Avatar(hash: s.avatar, seed: s.slug, size: 22),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        s.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sans(14, w: FontWeight.w500, color: g.fg),
                      ),
                    ),
                    if (s.plan != null) ...[
                      const SizedBox(width: 8),
                      Badge2(s.plan![0].toUpperCase() + s.plan!.substring(1)),
                    ],
                    const SizedBox(width: 6),
                    Icon(LucideIcons.chevronsUpDown, size: 15, color: g.g700),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: gutter),
        ],
      ),
    );
  }
}

/// Every token and every scope each one can reach.
Future<void> showScopes(BuildContext context) => sheet<void>(context, 'Switch scope', (c) {
  final g = context.g;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final a in session.accounts) ...[
        if (session.accounts.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text([a.username, ?a.tokenName].join('  ·  '), style: sans(12, color: g.muted)),
          ),
        for (final s in a.scopes)
          Press(
            onTap: () {
              Navigator.pop(c);
              session.select(a, s);
            },
            child: SizedBox(
              height: 52,
              child: Row(
                children: [
                  Avatar(hash: s.avatar, seed: s.slug, size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sans(15, w: FontWeight.w500, color: g.fg),
                    ),
                  ),
                  if (a == session.account && s.id == session.scope?.id) Icon(LucideIcons.check, size: 18, color: g.fg),
                ],
              ),
            ),
          ),
      ],
      const SizedBox(height: 12),
      GButton(
        'Add another token',
        icon: LucideIcons.plus,
        expand: true,
        onTap: () {
          Navigator.pop(c);
          push<void>(context, const LoginScreen(adding: true));
        },
      ),
    ],
  );
});
