import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'api.dart';
import 'format.dart';
import 'query.dart' show listOf;
import 'session.dart';
import 'updater.dart';

/// What the user can be told about, with the default for each.
const alertKinds = <String, (String, String, bool)>{
  'failed': ('Failed deployments', 'A build stopped with an error', true),
  'production': ('Production releases', 'A new production deployment is ready', true),
  'preview': ('Preview deployments', 'A preview is ready to open', false),
  'attack': ('Attacks', 'Vercel detects unusual traffic on a recently deployed project', true),
  'account': ('Token and app updates', 'Your token is about to expire, or a new Apex version is out', true),
};

class Alert {
  const Alert(this.kind, this.title, this.body, this.payload);
  final String kind, title, body, payload;
}

/// Deployments that finished since [before] (id -> state) was recorded. An empty [before] is the first look, and
/// old news is not worth announcing.
List<Alert> finished(Map<String, String> before, List<Deployment> now) => [
  if (before.isNotEmpty)
    for (final d in now)
      if (before[d.id] != d.state && !(before[d.id] == null && _older(d, before, now)))
        if (d.state == 'ERROR' || d.state == 'BLOCKED')
          Alert('failed', '${d.name} failed to deploy', d.commit ?? d.error ?? d.environment, 'deployment/${d.id}')
        else if (d.ready)
          Alert(
            d.production ? 'production' : 'preview',
            d.production ? '${d.name} is live' : '${d.name} preview is ready',
            d.commit ?? d.url,
            'deployment/${d.id}',
          ),
];

/// A deployment older than everything already seen only appeared because the page of results moved.
bool _older(Deployment d, Map<String, String> before, List<Deployment> now) {
  final known = now.where((x) => before.containsKey(x.id)).map((x) => x.created);
  return known.isNotEmpty && known.every((c) => d.created < c);
}

/// The newest deployment of each project, as the home-screen widgets read it.
List<Json> widgetRows(List<Deployment> all) {
  final seen = <String>{};
  return [
    for (final d in all)
      if (seen.add(d.projectId ?? d.name))
        {
          'id': d.id,
          'project': d.projectId,
          'name': d.name,
          'state': d.state,
          'at': d.created.toInt(),
          'message': d.commit ?? d.environment,
        },
  ].take(8).toList();
}

bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

@pragma('vm:entry-point')
void backgroundMain() => Workmanager().executeTask((task, data) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final s = Session(KeychainStore(), prefs);
    await s.restore();
    if (!s.signedIn) return true;
    final w = Watcher(s);
    await w._prepare();
    final busy = await w.look();
    await w._slowChecks();
    final left = (data?['left'] as int?) ?? 0;
    if (busy && (task != 'follow' || left > 0)) await w._follow(task == 'follow' ? left - 1 : 20);
  } catch (e) {
    // Offline, or Vercel is busy: the next run tries again.
    debugPrint('background check failed: ${e.runtimeType}');
  }
  return true;
});

/// Turns deployment changes into notifications and keeps the home-screen widgets fresh.
class Watcher with WidgetsBindingObserver {
  Watcher(this.session);
  final Session session;
  final _notes = FlutterLocalNotificationsPlugin();
  Timer? _timer;
  bool _busy = false;

  /// Handles a tapped notification or widget; set by the app.
  void Function(String target)? onOpen;

  SharedPreferences get _prefs => session.prefs;
  bool get enabled => _prefs.getBool('alerts') ?? false;
  bool wants(String kind) => _prefs.getBool('alerts:$kind') ?? alertKinds[kind]!.$3;
  void setWants(String kind, bool on) => _prefs.setBool('alerts:$kind', on);

  Future<void> _prepare({void Function(String)? tapped}) => _notes.initialize(
    settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_apex')),
    onDidReceiveNotificationResponse: tapped == null ? null : (r) => tapped(r.payload ?? ''),
  );

  Future<void> start() async {
    if (!_android) return;
    try {
      await _prepare(tapped: (p) => onOpen?.call(p));
      final launch = await _notes.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) onOpen?.call(launch!.notificationResponse?.payload ?? '');
      void fromWidget(Uri? u) {
        if (u != null && u.scheme == 'apex') onOpen?.call('${u.host}${u.path}');
      }

      fromWidget(await HomeWidget.initiallyLaunchedFromHomeWidget());
      HomeWidget.widgetClicked.listen(fromWidget);
      await Workmanager().initialize(backgroundMain);
      await Workmanager().registerPeriodicTask(
        'watch',
        'watch',
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
    } catch (e) {
      debugPrint('notifications unavailable: ${e.runtimeType}');
    }
    WidgetsBinding.instance.addObserver(this);
    session.addListener(_changed);
    _resume(first: true);
  }

  Object? _scope;
  void _changed() {
    if (session.api == _scope) return;
    _resume(first: true);
  }

  void _resume({bool first = false}) {
    _scope = session.api;
    _timer?.cancel();
    if (!session.signedIn) {
      _publish(const []);
      return;
    }
    // What finished while the user was away is in front of them now, so it is recorded without a notification.
    unawaited(_safeLook(quiet: first));
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => _safeLook());
  }

  Future<void> _safeLook({bool quiet = false}) async {
    if (_busy) return;
    _busy = true;
    try {
      _building = await look(quiet: quiet);
    } catch (e) {
      debugPrint('check failed: ${e.runtimeType}');
    } finally {
      _busy = false;
    }
  }

  bool _building = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _resume(first: true);
    if (state == AppLifecycleState.paused) {
      _timer?.cancel();
      if (_building && enabled) _follow(20);
    }
  }

  /// While something is building, look again after a minute instead of waiting for the 15-minute round.
  Future<void> _follow(int left) => Workmanager().registerOneOffTask(
    'follow',
    'follow',
    inputData: {'left': left},
    initialDelay: const Duration(seconds: 60),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingWorkPolicy.replace,
  );

  /// One round. Returns whether anything is still building.
  Future<bool> look({bool quiet = false}) async {
    final api = session.api!, key = 'seen:${session.account!.key}:${session.scope!.id ?? 'me'}';
    final r = await api.get('/v7/deployments', query: {'limit': 40});
    if (api != session.api) return false; // The scope changed while this was loading.
    final all = listOf(r['deployments']).map(Deployment.new).toList();
    final before = Map<String, String>.from(jsonDecode(_prefs.getString(key) ?? '{}') as Map);
    await _prefs.setString(key, jsonEncode({for (final d in all) d.id: d.state}));
    if (!quiet) {
      for (final a in finished(before, all)) {
        await notify(a);
      }
    }
    await _publish(widgetRows(all));
    return all.any((d) => d.active);
  }

  Future<void> _publish(List<Json> rows) async {
    if (!_android) return;
    try {
      await HomeWidget.saveWidgetData<String>('scope', session.scope?.name ?? 'Apex');
      await HomeWidget.saveWidgetData<String>('rows', jsonEncode(rows));
      for (final w in const ['StatusWidget', 'LatestWidget']) {
        await HomeWidget.updateWidget(qualifiedAndroidName: 'app.apexdash.apex.$w');
      }
    } catch (e) {
      debugPrint('widgets unavailable: ${e.runtimeType}');
    }
  }

  /// Rarer things, only looked at from the background.
  Future<void> _slowChecks() async {
    if (!enabled) return;
    if (wants('account')) {
      final a = session.account!, at = a.expiresAt;
      if (at != null) {
        final left = DateTime.fromMillisecondsSinceEpoch(at).difference(DateTime.now()).inDays;
        if (left <= 7) {
          await _once(
            'expiry:${a.key}:${left <= 1 ? 1 : 7}',
            Alert(
              'account',
              left < 0 ? 'Your Vercel token has expired' : 'Your Vercel token expires soon',
              'Create a new one on vercel.com and add it in Settings.',
              'settings',
            ),
          );
        }
      }
      final v = await newerVersion(KeychainStore('apex.updates'));
      if (v != null) {
        await _once('version:$v', Alert('account', 'Apex $v is available', 'Open the app to update.', 'settings'));
      }
    }
    if (wants('attack')) {
      final rows = jsonDecode(await HomeWidget.getWidgetData<String>('rows') ?? '[]') as List;
      for (final row in rows.where((r) => r['project'] != null).take(5)) {
        final id = '${row['project']}', name = '${row['name']}';
        try {
          final r = await session.api!.get('/v1/security/firewall/attack-status', query: {'projectId': id});
          for (final a in listOf(r is Map ? r['anomalies'] : null)) {
            await _once(
              'attack:$id:${a['startTime']}',
              Alert('attack', 'Unusual traffic on $name', 'Vercel detected a possible attack.', 'project/$id'),
            );
          }
        } on ApiException {
          continue; // Not every plan or token can read this.
        }
      }
    }
  }

  Future<void> _once(String key, Alert a) async {
    if (_prefs.getBool('told:$key') ?? false) return;
    await _prefs.setBool('told:$key', true);
    await notify(a);
  }

  Future<void> notify(Alert a) async {
    if (!_android || !enabled || !wants(a.kind)) return;
    await _notes.show(
      id: a.payload.hashCode & 0x7FFFFFFF,
      title: a.title,
      body: a.body,
      payload: a.payload,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          a.kind,
          alertKinds[a.kind]!.$1,
          channelDescription: alertKinds[a.kind]!.$2,
          importance: a.kind == 'preview' ? Importance.defaultImportance : Importance.high,
          priority: a.kind == 'preview' ? Priority.defaultPriority : Priority.high,
          color: a.kind == 'failed' || a.kind == 'attack' ? const Color(0xFFE5484D) : const Color(0xFF000000),
          styleInformation: BigTextStyleInformation(a.body),
        ),
      ),
    );
  }

  /// Turns notifications on (asking Android first) or off. Returns the resulting state.
  Future<bool> setEnabled(bool on) async {
    if (on) {
      final ok = await _notes
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      if (ok == false) return false;
    }
    await _prefs.setBool('alerts', on);
    return on;
  }

  bool get supported => _android;
  Map<String, (String, String, bool)> get kinds => alertKinds;

  /// Asks the launcher to place a widget; false when it cannot.
  Future<bool> pin(String widget) async {
    if (!_android || !(await HomeWidget.isRequestPinWidgetSupported() ?? false)) return false;
    await HomeWidget.requestPinWidget(qualifiedAndroidName: 'app.apexdash.apex.$widget');
    return true;
  }
}
