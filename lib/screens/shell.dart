import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../widgets/glow.dart';
import '../widgets/motion.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';
import '../widgets/updates.dart';
import 'activity.dart';
import 'deployments.dart';
import 'home.dart';
import 'login.dart';
import 'new_project.dart';
import 'projects.dart';
import 'search.dart';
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
    final home = session.look.start;
    return PopScope(
      canPop: _i == home,
      onPopInvokedWithResult: (did, _) {
        if (!did) _go(home);
      },
      child: Scaffold(
        extendBody: true,
        body: ListenableBuilder(
          listenable: mood,
          builder: (context, child) => Ambient(colors: mood.value, child: child!),
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                _Header(onNew: () => push<void>(context, const NewProjectScreen())),
                Expanded(
                  child: TopFade(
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
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const UpdateBanner(),
            _Bar(tabs: _tabs, at: _i, onTap: _go),
          ],
        ),
      ),
    );
  }
}

/// Floats over the content. The highlight pours from one tab to the next: its front edge leaves first.
class _Bar extends StatefulWidget {
  const _Bar({required this.tabs, required this.at, required this.onTap});
  final List<(IconData, String)> tabs;
  final int at;
  final ValueChanged<int> onTap;
  @override
  State<_Bar> createState() => _BarState();
}

class _BarState extends State<_Bar> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520), value: 1);
  late double _l = widget.at.toDouble(), _r = _l, _fromL = _l, _fromR = _l;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      final to = widget.at.toDouble(), right = to > _fromL;
      const lead = Interval(0, .7, curve: Curves.easeOutCubic), trail = Interval(.12, 1, curve: Curves.easeOutBack);
      _l = _fromL + (to - _fromL) * (right ? trail : lead).transform(_c.value);
      _r = _fromR + (to - _fromR) * (right ? lead : trail).transform(_c.value);
    });
  }

  @override
  void didUpdateWidget(_Bar old) {
    super.didUpdateWidget(old);
    if (old.at == widget.at) return;
    _fromL = _l;
    _fromR = _r;
    still(context) ? _c.value = 1 : _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g, round = g.radius >= 24 ? 32.0 : g.radius + 6;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(round),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: g.dark ? .5 : .12),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(round),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                  child: Container(
                    height: 64,
                    decoration: BoxDecoration(
                      color: (g.dark ? const Color(0xFF1A1A1A) : g.bg1).withValues(alpha: .84),
                      borderRadius: BorderRadius.circular(round),
                      border: Border.all(color: g.dark ? const Color(0x1FFFFFFF) : g.border),
                    ),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final slot = box.maxWidth / widget.tabs.length;
                        return Stack(
                          children: [
                            AnimatedBuilder(
                              animation: _c,
                              builder: (_, _) => Positioned(
                                left: slot * _l + 5,
                                width: (slot * (_r - _l + 1) - 10).clamp(20, box.maxWidth),
                                top: 5,
                                bottom: 5,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: g.accent.withValues(alpha: g.dark ? .15 : .08),
                                    borderRadius: BorderRadius.circular(round - 5),
                                  ),
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                for (final (i, t) in widget.tabs.indexed)
                                  Expanded(
                                    child: Semantics(
                                      selected: i == widget.at,
                                      child: Press(
                                        onTap: () => widget.onTap(i),
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            AnimatedScale(
                                              scale: i == widget.at ? 1.12 : 1,
                                              duration: const Duration(milliseconds: 380),
                                              curve: Curves.easeOutBack,
                                              child: Icon(t.$1, size: 20, color: i == widget.at ? g.accent : g.g700),
                                            ),
                                            const SizedBox(height: 5),
                                            Text(
                                              t.$2,
                                              maxLines: 1,
                                              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                                              style: sans(
                                                11,
                                                w: FontWeight.w500,
                                                color: i == widget.at ? g.fg : g.g700,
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
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onNew});
  final VoidCallback onNew;
  @override
  Widget build(BuildContext context) {
    final g = context.g, s = session.scope!;
    return SizedBox(
      height: 72,
      child: Row(
        children: [
          const SizedBox(width: gutter),
          Expanded(
            child: Press(
              label: 'Switch scope',
              onTap: () => showScopes(context),
              child: Row(
                children: [
                  Avatar(hash: s.avatar, seed: s.slug, size: 38),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(18, w: FontWeight.w500, color: g.fg, height: 1.2),
                        ),
                        Text(
                          s.plan == null
                              ? 'Personal account'
                              : '${s.plan![0].toUpperCase()}${s.plan!.substring(1)} plan',
                          style: sans(12, color: g.muted, height: 1.3),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(LucideIcons.chevronsUpDown, size: 16, color: g.g700),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconBtn(
            LucideIcons.search,
            label: 'Search',
            boxed: true,
            onTap: () => push<void>(context, const SearchScreen()),
          ),
          const SizedBox(width: 8),
          IconBtn(LucideIcons.plus, label: 'New project', boxed: true, onTap: onNew),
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
