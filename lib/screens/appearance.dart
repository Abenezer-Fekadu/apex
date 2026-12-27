import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../widgets/glow.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';
import 'home.dart';

/// Theme, card style and Home layout, with a live sample.
class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final g = context.g, k = session.look, set = session.setLook;
      final hidden = [
        for (final h in Look.homeCards)
          if (!k.home.contains(h)) h,
      ];
      Widget label(String s) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(s, style: sans(13, color: g.muted)),
      );
      return Screen(
        title: 'Appearance',
        body: Body(
          children: [
            const _Sample(),
            label('Style'),
            Segments<String>(
              options: const {'glow': 'Fluid', 'line': 'Classic'},
              value: k.card == 'glow' ? 'glow' : (k.card == 'line' && k.corners == 'soft' ? 'line' : ''),
              onTap: (v) => set(
                v == 'glow'
                    ? k.copy(card: 'glow', corners: 'round')
                    : k.copy(card: Look.classic.card, corners: Look.classic.corners),
              ),
            ),
            label('Theme'),
            Segments<String>(
              options: const {'system': 'System', 'light': 'Light', 'dark': 'Dark'},
              value: session.themeMode,
              onTap: session.setTheme,
            ),
            label('Accent'),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final a in accents.entries)
                  Semantics(
                    selected: k.accent == a.key,
                    child: Press(
                      label: a.value.$1,
                      onTap: () => set(k.copy(accent: a.key)),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: 42,
                        height: 42,
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(width: 2, color: k.accent == a.key ? g.fg : Colors.transparent),
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(shape: BoxShape.circle, color: g.dark ? a.value.$3 : a.value.$2),
                          child: k.accent == a.key ? Icon(LucideIcons.check, size: 16, color: g.onAccent) : null,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            label('Cards'),
            Segments<String>(
              options: const {'glow': 'Glow', 'line': 'Outlined', 'fill': 'Filled', 'raised': 'Raised'},
              value: k.card,
              onTap: (v) => set(k.copy(card: v)),
            ),
            label('Corners'),
            Segments<String>(
              options: const {'sharp': 'Sharp', 'soft': 'Soft', 'round': 'Round'},
              value: k.corners,
              onTap: (v) => set(k.copy(corners: v)),
            ),
            label('Density'),
            Segments<bool>(
              options: const {false: 'Comfortable', true: 'Compact'},
              value: k.compact,
              onTap: (v) => set(k.copy(compact: v)),
            ),
            label('Projects shown as'),
            Segments<String>(
              options: const {'cards': 'Cards', 'grid': 'Grid', 'list': 'List'},
              value: k.projects,
              onTap: (v) => set(k.copy(projects: v)),
            ),
            label('Open the app on'),
            Segments<int>(
              options: const {0: 'Home', 1: 'Projects', 2: 'Deploys', 3: 'Activity'},
              value: k.start,
              onTap: (v) => set(k.copy(start: v)),
            ),
            Section(
              'Home cards',
              trailing: k.home.join() == Look.homeCards.join()
                  ? null
                  : GButton('Reset', small: true, onTap: () => set(k.copy(home: Look.homeCards))),
            ),
            GCard(
              padding: EdgeInsets.zero,
              child: ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                proxyDecorator: (child, _, _) => Material(color: g.g200, child: child),
                onReorderItem: (from, to) {
                  final l = [...k.home];
                  l.insert(to, l.removeAt(from));
                  set(k.copy(home: l));
                },
                children: [
                  for (final (i, h) in k.home.indexed)
                    Row2(
                      key: ValueKey(h),
                      homeNames[h]!.$1,
                      subtitle: homeNames[h]!.$2,
                      leading: ReorderableDragStartListener(
                        index: i,
                        child: SizedBox(
                          width: 32,
                          height: 40,
                          child: Icon(LucideIcons.gripVertical, size: 18, color: g.g700),
                        ),
                      ),
                      trailing: GSwitch(
                        true,
                        (_) => set(k.copy(home: [...k.home]..remove(h))),
                        label: homeNames[h]!.$1,
                      ),
                    ),
                ],
              ),
            ),
            if (hidden.isNotEmpty) ...[
              const SizedBox(height: 10),
              GList(
                children: [
                  for (final h in hidden)
                    Row2(
                      homeNames[h]!.$1,
                      subtitle: 'Hidden',
                      trailing: GSwitch(false, (_) => set(k.copy(home: [...k.home, h])), label: homeNames[h]!.$1),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Text('Drag the handles to change the order.', style: sans(12, color: g.g700)),
          ],
        ),
      );
    },
  );
}

/// Shows the chosen style on the parts used most.
class _Sample extends StatelessWidget {
  const _Sample();
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return Glow(
      color: pairOf('Sample').$1,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Tile('Sample', size: 32),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'my-website',
                      style: sans(14, w: FontWeight.w600, color: g.fg),
                    ),
                    Text('A sample card', style: sans(13, color: g.muted)),
                  ],
                ),
              ),
              const StatusDot('READY'),
            ],
          ),
          SizedBox(height: g.compact ? 10 : 16),
          Row(
            children: [
              Expanded(
                child: GButton('Visit', kind: Kind.primary, small: true, onTap: () {}),
              ),
              const SizedBox(width: 8),
              Expanded(child: GButton('Redeploy', small: true, onTap: () {})),
            ],
          ),
        ],
      ),
    );
  }
}

/// Which events notify, and home-screen widgets.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  @override
  Widget build(BuildContext context) {
    final g = context.g, w = watcher;
    return Screen(
      title: 'Notifications and widgets',
      body: Body(
        children: [
          if (!w.supported)
            const Empty(
              icon: LucideIcons.bell,
              title: 'Only on Android for now',
              text: 'Notifications and widgets need the Android app.',
            )
          else ...[
            GList(
              children: [
                Row2(
                  'Notifications',
                  subtitle: w.enabled ? 'On for this phone' : 'Off',
                  leading: Icon(w.enabled ? LucideIcons.bellRing : LucideIcons.bellOff, size: 19, color: g.muted),
                  trailing: GSwitch(w.enabled, label: 'Notifications', (v) async {
                    final on = await w.setEnabled(v);
                    if (!context.mounted) return;
                    if (v && !on) toast(context, 'Allow notifications for Apex in Android settings', error: true);
                    setState(() {});
                  }),
                ),
              ],
            ),
            const Section('Tell me about'),
            GList(
              children: [
                for (final e in w.kinds.entries)
                  Row2(
                    e.value.$1,
                    subtitle: e.value.$2,
                    trailing: GSwitch(
                      w.enabled && w.wants(e.key),
                      w.enabled
                          ? (v) {
                              w.setWants(e.key, v);
                              setState(() {});
                            }
                          : null,
                      label: e.value.$1,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Vercel cannot push to other apps, so Apex checks for you: every 15 minutes, and every minute while something is building. Android may delay checks to save battery. Covers ${session.scope!.name}, the scope you are in.',
              style: sans(12, color: g.g700),
            ),
            const Section('Home-screen widgets'),
            GList(
              children: [
                for (final (id, icon, name, about) in const [
                  (
                    'StatusWidget',
                    LucideIcons.layoutList,
                    'Projects',
                    'Status and age of each project’s last deployment',
                  ),
                  (
                    'LatestWidget',
                    LucideIcons.rocket,
                    'Latest deployment',
                    'The newest deployment, one tap from its page',
                  ),
                ])
                  NavRow(
                    icon,
                    name,
                    subtitle: about,
                    trailing: Text(
                      'Add',
                      style: sans(13, w: FontWeight.w500, color: g.blue),
                    ),
                    onTap: () async {
                      if (!await w.pin(id) && context.mounted) {
                        toast(context, 'Hold your home screen, tap Widgets, then pick Apex');
                      }
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
