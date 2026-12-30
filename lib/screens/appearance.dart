import 'package:material_ui/material_ui.dart';

import '../core/query.dart';
import '../core/format.dart';
import '../core/watcher.dart';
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

class _NotificationsScreenState extends State<NotificationsScreen> with WidgetsBindingObserver {
  /// What this phone allows: running, battery, maker, strict.
  Map<String, dynamic> _phone = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ask();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from Android's settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _ask();
  }

  Future<void> _ask() async {
    final s = await watcher.phone();
    if (mounted) setState(() => _phone = s);
  }

  Future<void> _turn(bool v) async {
    final on = await watcher.setEnabled(v);
    if (!mounted) return;
    if (v && !on) toast(context, 'Allow notifications for Apex in Android settings', error: true);
    await _ask();
    // Without this Android holds back the checks once the screen is off.
    if (on && _phone['battery'] == false) await watcher.allowBattery();
  }

  Future<void> _mute() => sheet<void>(
    context,
    'Projects',
    (_) => StatefulBuilder(
      builder: (context, set) => Panel<List<dynamic>>(
        cacheKey: 'projects:alerts',
        load: (api) async => (await api.get('/v10/projects', query: {'limit': 100}))['projects'] as List,
        builder: (context, d, _) => GList(
          children: [
            for (final p in listOf(d))
              Row2(
                '${p['name']}',
                leading: Tile('${p['name']}', size: 28),
                trailing: GSwitch(!watcher.muted.contains(p['id']), (v) {
                  watcher.mute('${p['id']}', !v);
                  set(() {});
                }, label: 'Alerts for ${p['name']}'),
              ),
          ],
        ),
      ),
    ),
    description: 'Turn a project off to stop hearing about it.',
  ).then((_) => mounted ? setState(() {}) : null);

  List<Widget> _onTime(Geist g) {
    final battery = _phone['battery'] == true, maker = '${_phone['maker'] ?? 'your phone'}';
    Widget state(bool ok, String todo) => ok
        ? Icon(LucideIcons.circleCheck, size: 19, color: g.green)
        : Text(
            todo,
            style: sans(13, w: FontWeight.w500, color: g.blue),
          );
    return [
      const Section('Arrive on time'),
      GList(
        children: [
          Row2(
            'Run without battery limits',
            subtitle: battery ? 'Allowed' : 'Needed for alerts while the screen is off',
            leading: Icon(LucideIcons.batteryCharging, size: 19, color: battery ? g.muted : g.amber),
            trailing: state(battery, 'Allow'),
            onTap: battery ? null : () => watcher.allowBattery(),
          ),
          if (_phone['strict'] == true)
            Row2(
              'Allow autostart',
              subtitle: '$maker phones can stop closed apps. Find Apex in the list and turn it on.',
              leading: Icon(LucideIcons.power, size: 19, color: g.muted),
              trailing: state(false, 'Open'),
              onTap: () async {
                final direct = await watcher.openAutostart();
                if (!direct && mounted) toast(context, 'Look for Autostart or Battery on this page');
              },
            ),
          Row2(
            'Send a test alert',
            subtitle: 'Shows what an alert looks like',
            leading: Icon(LucideIcons.bellRing, size: 19, color: g.muted),
            onTap: watcher.test,
          ),
        ],
      ),
      const SizedBox(height: 16),
      Text('Check every', style: sans(13, color: g.muted)),
      const SizedBox(height: 8),
      Segments<String>(
        options: {for (final e in paces.entries) e.key: e.value.$1},
        value: watcher.pace,
        onTap: (v) async {
          await watcher.setPace(v);
          await _ask();
        },
      ),
      const SizedBox(height: 10),
      Text(
        watcher.pace == 'saver'
            ? 'Android decides when to check, at best every 15 minutes and sometimes only when you open Apex.'
            : 'Apex keeps running and shows a quiet notification while it does. During a build it checks every 20 seconds. '
                  'Swipe it away and it stays away until the phone restarts or Apex updates.',
        style: sans(12, color: g.g700),
      ),
      if (watcher.pace != 'saver') ...[
        const SizedBox(height: 12),
        GList(
          children: [
            NavRow(
              LucideIcons.eyeOff,
              'Never show that notification',
              subtitle: 'Turn off "Watching" on the next page. Alerts still arrive.',
              onTap: () async {
                final ok = await watcher.openWatching();
                if (!ok && mounted) toast(context, 'This phone has no switch for it', error: true);
              },
            ),
          ],
        ),
      ],
    ];
  }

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
                  trailing: GSwitch(w.enabled, label: 'Notifications', _turn),
                ),
              ],
            ),
            if (w.enabled) ..._onTime(g),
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
            if (w.enabled) ...[
              const SizedBox(height: 12),
              GList(
                children: [
                  NavRow(
                    LucideIcons.layoutGrid,
                    'Projects',
                    subtitle: w.muted.isEmpty ? 'All of them' : '${count(w.muted.length, 'project')} muted',
                    onTap: _mute,
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Text('Covers every team and account you added to Apex.', style: sans(12, color: g.g700)),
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
