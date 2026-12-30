import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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

/// How often Apex looks while nothing is building. 'saver' leaves the timing to Android, which may wait hours.
const paces = <String, (String, int)>{'fast': ('1 min', 1), 'normal': ('3 min', 3), 'saver': ('Saver', 15)};

class Alert {
  const Alert(this.kind, this.title, this.body, this.payload, {this.project, this.url});
  final String kind, title, body, payload;

  /// The project it is about, so that it can be muted, and the address its Visit button opens.
  final String? project, url;
}

/// News this old is history, not an alert.
const _stale = Duration(hours: 6);

/// Deployments that finished since [before] (id -> state) was recorded. An empty [before] is the first look, and
/// old news is not worth announcing.
List<Alert> finished(Map<String, String> before, List<Deployment> now, {DateTime? at}) => [
  if (before.isNotEmpty)
    for (final d in now)
      if (before[d.id] != d.state &&
          !(before[d.id] == null && _older(d, before, now)) &&
          (at ?? DateTime.now()).millisecondsSinceEpoch - (d.readyAt ?? d.created) < _stale.inMilliseconds)
        if (d.state == 'ERROR' || d.state == 'BLOCKED')
          Alert(
            'failed',
            '${d.name} failed to deploy',
            d.commit ?? d.error ?? d.environment,
            'deployment/${d.id}',
            project: d.projectId,
          )
        else if (d.ready)
          Alert(
            d.production ? 'production' : 'preview',
            d.production ? '${d.name} is live' : '${d.name} preview is ready',
            d.commit ?? d.url,
            'deployment/${d.id}',
            project: d.projectId,
            url: d.url,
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

const _native = MethodChannel('apex/watch');

/// A signed-in watcher for code that runs without the app's screens; null when there is nothing to watch.
Future<Watcher?> _headless() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final s = Session(KeychainStore(), prefs);
  await s.restore();
  return s.signedIn ? Watcher(s) : null;
}

/// Runs inside WatchService, which calls 'round' whenever it is time to look.
@pragma('vm:entry-point')
void watchMain() {
  WidgetsFlutterBinding.ensureInitialized();
  var slow = DateTime(0), prepared = false;
  _native.setMethodCallHandler((call) async {
    if (call.method != 'round') return null;
    final w = await _headless();
    if (w == null || !w.enabled || w.pace == 'saver') return {'stop': true};
    if (!prepared) {
      await w._prepare();
      prepared = true;
    }
    final every = Duration(minutes: paces[w.pace]!.$2).inMilliseconds;
    try {
      final busy = await w.look();
      await w._prefs.setInt('beat', DateTime.now().millisecondsSinceEpoch);
      if (DateTime.now().difference(slow) > const Duration(minutes: 15)) {
        slow = DateTime.now();
        await w._slowChecks();
      }
      final d = busy.firstOrNull;
      return {
        'title': d == null
            ? 'Watching your deployments'
            : (busy.length == 1 ? '${d.name} is building' : '${busy.length} builds running'),
        'text': d == null ? 'Checked at ${clock(DateTime.now().millisecondsSinceEpoch).substring(0, 5)}' : d.title,
        'since': d == null ? null : (d.buildingAt ?? d.created).toInt(),
        'next': d == null ? every : 20000,
      };
    } catch (e) {
      debugPrint('check failed: ${e.runtimeType}');
      final off = e is ApiException && e.offline;
      return {
        'title': 'Watching your deployments',
        'text': off ? 'Waiting for a connection' : 'Vercel did not answer, trying again soon',
        'offline': off,
        'next': every > 300000 ? every : 300000,
      };
    }
  });
  _native.invokeMethod<void>('ready');
}

/// Android's own background job: the only check in saver mode, and a safety net if the service was stopped.
@pragma('vm:entry-point')
void backgroundMain() => Workmanager().executeTask((task, data) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    final w = await _headless();
    if (w == null) return true;
    final beat = w._prefs.getInt('beat') ?? 0;
    if (w.steady && DateTime.now().millisecondsSinceEpoch - beat < 10 * 60000) return true;
    await w._prepare();
    final busy = await w.look();
    await w._slowChecks();
    final left = (data?['left'] as int?) ?? 0;
    if (busy.isNotEmpty && (task != 'follow' || left > 0)) await w._follow(task == 'follow' ? left - 1 : 20);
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

  /// Opens a web address from a notification's Visit button; set by the app.
  void Function(String url)? onVisit;

  SharedPreferences get _prefs => session.prefs;
  bool get enabled => _prefs.getBool('alerts') ?? false;
  bool wants(String kind) => _prefs.getBool('alerts:$kind') ?? alertKinds[kind]!.$3;
  void setWants(String kind, bool on) => _prefs.setBool('alerts:$kind', on);

  String get pace => paces.containsKey(_prefs.getString('pace')) ? _prefs.getString('pace')! : 'normal';

  /// True when the service does the checking, not Android's own job or the open app.
  bool get steady => enabled && pace != 'saver';

  Set<String> get muted => (_prefs.getStringList('muted') ?? const []).toSet();
  void mute(String project, bool on) =>
      _prefs.setStringList('muted', [...muted.where((p) => p != project), if (on) project]);

  /// Starts or stops the service to match the settings.
  Future<void> _apply() async {
    if (!_android) return;
    try {
      await _native.invokeMethod<void>(steady && session.signedIn ? 'start' : 'stop');
      await phone();
    } catch (e) {
      debugPrint('watch service unavailable: ${e.runtimeType}');
    }
  }

  Future<void> setPace(String p) async {
    await _prefs.setString('pace', p);
    await _apply();
  }

  /// True when Android's battery saving can hold back the alerts the user asked for.
  final held = ValueNotifier(false);

  /// Whether this phone lets Apex keep running: running, battery, maker, strict.
  Future<Map<String, dynamic>> phone() async {
    if (!_android) return const {};
    final s = await _native.invokeMapMethod<String, dynamic>('state') ?? const {};
    held.value = steady && s['battery'] == false;
    return s;
  }

  Future<bool> allowBattery() async => await _native.invokeMethod<bool>('battery') ?? false;

  /// Android's own switch for the quiet notification of the service.
  Future<bool> openWatching() async => await _native.invokeMethod<bool>('watching') ?? false;
  Future<bool> openAutostart() async => await _native.invokeMethod<bool>('autostart') ?? false;

  Future<void> _prepare({void Function(NotificationResponse)? tapped}) => _notes.initialize(
    settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_apex')),
    onDidReceiveNotificationResponse: tapped,
  );

  Future<void> start() async {
    if (!_android) return;
    try {
      void tapped(NotificationResponse r) {
        final url = Uri.tryParse(r.payload ?? '')?.queryParameters['u'];
        r.actionId == 'visit' && url != null ? onVisit?.call(url) : onOpen?.call(r.payload ?? '');
      }

      await _prepare(tapped: tapped);
      final launch = await _notes.getNotificationAppLaunchDetails();
      final r = launch?.notificationResponse;
      if ((launch?.didNotificationLaunchApp ?? false) && r != null) tapped(r);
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
    unawaited(_apply());
    if (!session.signedIn) {
      _publish(const []);
      return;
    }
    // The service is already looking; a second check here would announce everything twice.
    if (steady) return;
    // What finished while the user was away is in front of them now, so it is recorded without a notification.
    unawaited(_safeLook(quiet: first));
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => _safeLook());
  }

  Future<void> _safeLook({bool quiet = false}) async {
    if (_busy) return;
    _busy = true;
    try {
      await _prefs.reload();
      _building = (await look(quiet: quiet)).isNotEmpty;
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
      if (_building && enabled && !steady) _follow(20);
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

  /// One round over every scope of every token. Returns what is still building.
  Future<List<Deployment>> look({bool quiet = false}) async {
    final active = session.api!, busy = <Deployment>[];
    Object? failed;
    for (final a in session.accounts) {
      for (final s in a.scopes.take(8)) {
        final here = a == session.account && s.id == session.scope?.id;
        // Without notifications only the widgets need data, and they show the open scope.
        if (!here && !enabled) continue;
        try {
          busy.addAll(await _lookAt(a, s, here ? active : session.apiFor(a, s), quiet: quiet, here: here));
        } catch (e) {
          // One scope that refuses must not silence the others, but the open one decides what is reported.
          if (here || (e is ApiException && e.offline)) failed = e;
        }
        if (active != session.api) return const []; // The scope changed while this was loading.
      }
    }
    if (failed != null) throw failed;
    return busy;
  }

  Future<List<Deployment>> _lookAt(Account a, Scope s, Api api, {required bool quiet, required bool here}) async {
    final key = 'seen:${a.key}:${s.id ?? 'me'}';
    final r = await api.get('/v7/deployments', query: {'limit': 40});
    final all = listOf(r['deployments']).map(Deployment.new).toList();
    final before = Map<String, String>.from(jsonDecode(_prefs.getString(key) ?? '{}') as Map);
    await _prefs.setString(key, jsonEncode({for (final d in all) d.id: d.state}));
    if (!quiet) {
      for (final n in finished(before, all)) {
        await notify(n, a, s);
      }
    }
    if (here) await _publish(widgetRows(all));
    return all.where((d) => d.active).toList();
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
      final v = await newerVersion();
      if (v != null) {
        await _once(
          'version:$v',
          Alert('account', 'Apex $v is available', 'See what is new and install it.', 'update'),
        );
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
              Alert(
                'attack',
                'Unusual traffic on $name',
                'Vercel detected a possible attack.',
                'project/$id',
                project: id,
              ),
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

  Future<void> notify(Alert n, [Account? a, Scope? s]) async {
    if (!_android || !enabled || !wants(n.kind) || muted.contains(n.project)) return;
    final many = session.accounts.fold<int>(0, (t, x) => t + x.scopes.length) > 1;
    final payload = Uri(
      path: n.payload,
      queryParameters: {'a': (a ?? session.account!).key, 's': (s ?? session.scope!).id ?? '', 'u': ?n.url},
    ).toString();
    await _notes.show(
      id: n.payload.hashCode & 0x7FFFFFFF,
      title: n.title,
      body: n.body,
      payload: payload,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          n.kind,
          alertKinds[n.kind]!.$1,
          channelDescription: alertKinds[n.kind]!.$2,
          importance: n.kind == 'preview' ? Importance.defaultImportance : Importance.high,
          priority: n.kind == 'preview' ? Priority.defaultPriority : Priority.high,
          color: n.kind == 'failed' || n.kind == 'attack' ? const Color(0xFFE5484D) : const Color(0xFF000000),
          styleInformation: BigTextStyleInformation(n.body),
          subText: many ? (s ?? session.scope!).name : null,
          actions: [
            if (n.url != null) const AndroidNotificationAction('visit', 'Visit', showsUserInterface: true),
            if (n.payload.startsWith('deployment/'))
              AndroidNotificationAction(
                'open',
                n.kind == 'failed' ? 'See the logs' : 'Details',
                showsUserInterface: true,
              ),
          ],
        ),
      ),
    );
  }

  /// Shows a sample, so the user can see that alerts get through.
  Future<void> test() => _notes.show(
    id: 1,
    title: 'Alerts are working',
    body: 'Apex will tell you when a deployment finishes.',
    payload: 'settings',
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        'production',
        alertKinds['production']!.$1,
        channelDescription: alertKinds['production']!.$2,
        importance: Importance.high,
        priority: Priority.high,
      ),
    ),
  );

  /// Turns notifications on (asking Android first) or off. Returns the resulting state.
  Future<bool> setEnabled(bool on) async {
    if (on) {
      final ok = await _notes
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      if (ok == false) return false;
    }
    await _prefs.setBool('alerts', on);
    _resume(first: true);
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
