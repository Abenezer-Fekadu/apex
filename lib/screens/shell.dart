import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../widgets/motion.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';
import '../widgets/updates.dart';
import 'activity.dart';
import 'deployments.dart';
import 'home.dart';
import 'login.dart';
import 'projects.dart';
import 'settings.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late int _i = session.look.start;
  static const _tabs = [
    (LucideIcons.house, 'Home'),
    (LucideIcons.layoutGrid, 'Projects'),
    (LucideIcons.rocket, 'Deploys'),
    (LucideIcons.activity, 'Activity'),
    (LucideIcons.menu, 'More'),
  ];

  void _go(int i) {
    if (i == _i) return;
    HapticFeedback.selectionClick();
    setState(() => _i = i);
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g, home = session.look.start;
    return PopScope(
      canPop: _i == home,
      onPopInvokedWithResult: (did, _) {
        if (!did) _go(home);
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              const _Header(),
              Expanded(
                child: Swap(
                  child: KeyedSubtree(
                    key: ValueKey(_i),
                    child: switch (_i) {
                      0 => HomeTab(openTab: _go),
                      1 => const ProjectsTab(),
                      2 => const DeploymentsTab(),
                      3 => const ActivityTab(),
                      _ => const SettingsTab(),
                    },
                  ),
                ),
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
              height: 64,
              child: LayoutBuilder(
                builder: (context, box) {
                  final slot = box.maxWidth / _tabs.length;
                  return Stack(
                    children: [
                      // The pill slides to the chosen tab.
                      AnimatedPositioned(
                        duration: Duration(milliseconds: still(context) ? 0 : 320),
                        curve: Curves.easeOutBack,
                        left: slot * _i + (slot - 52) / 2,
                        top: 7,
                        width: 52,
                        height: 30,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: g.accent.withValues(alpha: g.dark ? .16 : .09),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (final (i, t) in _tabs.indexed)
                            Expanded(
                              child: Semantics(
                                selected: i == _i,
                                child: Press(
                                  onTap: () => _go(i),
                                  child: Column(
                                    children: [
                                      const SizedBox(height: 12),
                                      Icon(t.$1, size: 20, color: i == _i ? g.accent : g.g700),
                                      const SizedBox(height: 8),
                                      Text(
                                        t.$2,
                                        maxLines: 1,
                                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                                        style: sans(
                                          11,
                                          w: FontWeight.w500,
                                          color: i == _i ? g.fg : g.g700,
                                          height: 1.2,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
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
