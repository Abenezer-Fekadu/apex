import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// Kept equal to the version in pubspec.yaml (a test checks it).
const appVersion = '2.3.1';

const updateRepo = String.fromEnvironment('UPDATE_REPO', defaultValue: 'Abenezer-Fekadu/apex');
const _updateApi = String.fromEnvironment('UPDATE_API', defaultValue: 'https://api.github.com');
const _updateSite = String.fromEnvironment('UPDATE_SITE', defaultValue: 'https://github.com');
const releasesPage = 'https://github.com/$updateRepo/releases';

late Updater updater;

/// Negative when [a] is older than [b]. Accepts `v1.2.3`; anything unparsable counts as 0.
int compareVersions(String a, String b) {
  List<int> parts(String v) => [
    for (final p in v.replaceFirst(RegExp('^v'), '').split(RegExp(r'[+-]')).first.split('.')) int.tryParse(p) ?? 0,
  ];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

class Release {
  final String version, sha256, url, notes;
  final int size;
  const Release(this.version, this.url, this.size, this.sha256, [this.notes = '']);

  static final _number = RegExp(r'^\d+\.\d+\.\d+$');

  /// Published versions that have an APK for [abi] and are newer than [than], newest first.
  static List<Release> newer(List<dynamic> releases, String abi, String than) {
    final found = <Release>[];
    for (final r in releases) {
      if (r['draft'] == true || r['prerelease'] == true) continue;
      final version = '${r['tag_name']}'.replaceFirst(RegExp('^v'), '');
      if (!_number.hasMatch(version) || compareVersions(version, than) <= 0) continue;
      for (final a in r['assets'] as List) {
        final digest = '${a['digest']}';
        if ('${a['name']}'.endsWith('-$abi.apk') && digest.startsWith('sha256:')) {
          found.add(
            Release(
              version,
              '${a['browser_download_url']}',
              a['size'] as int,
              digest.substring(7),
              '${r['body'] ?? ''}'.trim(),
            ),
          );
        }
      }
    }
    return found..sort((a, b) => compareVersions(b.version, a.version));
  }
}

/// A line of release notes.
enum NoteKind { heading, item, text }

typedef NoteLine = (NoteKind, String);

/// Reads the small part of Markdown that release notes use. A plain line right above a list counts as its heading.
List<NoteLine> readNotes(String notes) {
  final lines = [for (final l in const LineSplitter().convert(notes)) l.trim()];
  final item = RegExp(r'^[-*] +');
  return [
    for (final (i, l) in lines.indexed)
      if (l.startsWith('#'))
        (NoteKind.heading, l.replaceFirst(RegExp('^#+ *'), ''))
      else if (item.hasMatch(l))
        (NoteKind.item, l.replaceFirst(item, ''))
      else if (l.isNotEmpty)
        (i + 1 < lines.length && item.hasMatch(lines[i + 1]) ? NoteKind.heading : NoteKind.text, l),
  ];
}

typedef Change = ({String version, DateTime? date, String notes});

/// Splits CHANGELOG.md, whose versions start with `## 1.2.3 - 2026-01-31`.
List<Change> readChangelog(String text) => [
  for (final part in text.split(RegExp(r'^## ', multiLine: true)).skip(1))
    if (part.split('\n') case [final head, ...final rest])
      (
        version: head.split(' ').first.trim(),
        date: DateTime.tryParse(head.split(' - ').last.trim()),
        notes: rest.join('\n').trim(),
      ),
];

abstract class Installer {
  /// `{abi, dir}` where this platform can update itself, otherwise null.
  Future<Map<String, String>?> device();
  Future<bool> metered();
  Future<void> install(String path);
}

class AndroidInstaller implements Installer {
  static const _channel = MethodChannel('apex/updates');
  @override
  Future<Map<String, String>?> device() async => defaultTargetPlatform == TargetPlatform.android && !kIsWeb
      ? await _channel.invokeMapMethod<String, String>('device')
      : null;
  @override
  Future<bool> metered() async => await _channel.invokeMethod<bool>('metered') ?? true;
  @override
  Future<void> install(String path) => _channel.invokeMethod('install', path);
}

/// Published versions. GitHub's API answers 60 requests an hour per address, which a mobile network shares between
/// many phones, so the newest version is also described by a file in its own release, which has no such limit.
Future<List<dynamic>> _releases(http.Client client, String api, String site) async {
  Future<http.Response> get(String url) => client
      .get(Uri.parse(url), headers: const {'Accept': 'application/json', 'User-Agent': 'apex-app'})
      .timeout(const Duration(seconds: 20));
  Object? read(http.Response r) => jsonDecode(utf8.decode(r.bodyBytes));
  int? status;
  try {
    final r = await get('$api/repos/$updateRepo/releases?per_page=20');
    if (r.statusCode == 200) return read(r) as List;
    status = r.statusCode;
  } on Exception catch (e) {
    debugPrint('release list failed: ${e.runtimeType}');
  }
  try {
    final r = await get('$site/$updateRepo/releases/latest/download/update.json');
    if (r.statusCode == 200) return [read(r)];
    status ??= r.statusCode;
  } on Exception catch (e) {
    debugPrint('update file failed: ${e.runtimeType}');
  }
  throw status == null
      ? const ApiException(0, 'offline', 'Could not reach GitHub. Check your connection and try again.')
      : ApiException(status, 'github', 'GitHub is not answering right now. Try again in a few minutes.');
}

/// The latest published version when it is newer than this one. Used from the background, where nothing is downloaded.
Future<String?> newerVersion() async {
  final client = http.Client();
  try {
    final found = await _releases(client, _updateApi, _updateSite);
    return Release.newer(found, 'arm64-v8a', appVersion).firstOrNull?.version;
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

enum UpdateState { idle, checking, available, downloading, ready, installing }

/// Finds new versions in the public GitHub releases of [updateRepo], downloads them and hands them to Android.
class Updater extends ChangeNotifier with WidgetsBindingObserver {
  /// [known] tells an update from a first install: somebody was already signed in.
  Updater(this._prefs, this._installer, {http.Client? client, this.api = _updateApi, bool known = false})
    : _http = client ?? http.Client() {
    final last = _prefs.getString('version');
    updated = last == null ? known : compareVersions(last, appVersion) < 0;
    if (!updated) _prefs.setString('version', appVersion);
  }

  static const _every = Duration(hours: 6);
  final SharedPreferences _prefs;
  final Installer _installer;
  final http.Client _http;
  final String api;

  UpdateState state = UpdateState.idle;

  /// Everything newer than this version, newest first.
  List<Release> newer = const [];
  Release? get release => newer.firstOrNull;
  double progress = 0;
  DateTime? checkedAt;
  bool supported = false;

  /// This version was not opened before, and its news not seen.
  late bool updated;

  /// Whether the user asked for the running download; silent ones stay out of the way.
  bool asked = false;

  /// Why the last thing the user asked for did not work.
  String? problem;
  String? _abi, _dir;
  DateTime? _triedAt;

  bool get auto => _prefs.getBool('autoUpdate') ?? true;
  bool get hidden => release != null && _prefs.getString('hiddenUpdate') == release!.version;
  bool get _busy => const {UpdateState.checking, UpdateState.downloading, UpdateState.installing}.contains(state);
  File get _file => File('$_dir/apex-${release!.version}.apk');

  Future<void> start() async {
    try {
      final d = await _installer.device();
      if (d == null) return;
      _abi = d['abi'];
      _dir = d['dir'];
      supported = true;
      notifyListeners();
      WidgetsBinding.instance.addObserver(this);
      await background();
    } catch (e) {
      debugPrint('updates unavailable: ${e.runtimeType}');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Back from Android's install prompt without having been replaced.
    if (this.state == UpdateState.installing) _set(UpdateState.ready);
    background();
  }

  void _set(UpdateState s) {
    state = s;
    notifyListeners();
  }

  void setAuto(bool on) {
    _prefs.setBool('autoUpdate', on);
    notifyListeners();
    if (on) background();
  }

  /// Hides the offer until there is a newer version.
  void dismiss() {
    _prefs.setString('hiddenUpdate', release!.version);
    notifyListeners();
  }

  void fail(String why) {
    problem = why;
    notifyListeners();
  }

  void seen() {
    if (!updated) return;
    updated = false;
    _prefs.setString('version', appVersion);
    notifyListeners();
  }

  /// The unattended path: quiet about failures, and never downloads over a metered connection.
  Future<void> background() async {
    if (!supported || !auto || _busy || state == UpdateState.ready) return;
    if (_triedAt != null && DateTime.now().difference(_triedAt!) < _every) return;
    try {
      await check();
      await _autoDownload();
    } catch (e) {
      debugPrint('background update failed: ${e.runtimeType}');
    }
  }

  Future<void> _autoDownload() async {
    if (auto && state == UpdateState.available && !await _installer.metered()) await download();
  }

  Future<void> check() async {
    if (!supported || _busy) return;
    final before = state;
    _triedAt = DateTime.now();
    problem = null;
    _set(UpdateState.checking);
    try {
      newer = Release.newer(await _releases(_http, api, _updateSite), _abi!, appVersion);
      checkedAt = DateTime.now();
      await _tidy();
      _set(
        release == null
            ? UpdateState.idle
            : await _verified(_file)
            ? UpdateState.ready
            : UpdateState.available,
      );
    } catch (_) {
      _triedAt = null; // Look again the next time the app is opened.
      _set(before);
      rethrow;
    }
  }

  /// One tap for the user: whatever is left to do, up to Android's own question.
  Future<void> update() async {
    asked = true;
    problem = null;
    notifyListeners();
    try {
      if (state == UpdateState.available) await download();
      if (state == UpdateState.ready) await install();
    } catch (e) {
      problem = e is ApiException ? e.message : 'The update did not work. Try again.';
    } finally {
      if (state != UpdateState.downloading) asked = false;
      notifyListeners();
    }
  }

  /// Drops downloads other than the one on offer.
  Future<void> _tidy() async {
    final dir = Directory(_dir!);
    if (!await dir.exists()) return;
    await for (final f in dir.list()) {
      if (release == null || f.path != _file.path) await f.delete();
    }
  }

  Future<bool> _verified(File f) async =>
      await f.exists() && '${await sha256.bind(f.openRead()).first}' == release!.sha256;

  Future<void> download() async {
    if (release == null || _busy) return;
    final r = release!, part = File('${_file.path}.part');
    progress = 0;
    _set(UpdateState.downloading);
    try {
      final res = await _http.send(http.Request('GET', Uri.parse(r.url))).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        throw ApiException(res.statusCode, 'github', 'GitHub could not deliver the update. Try again later.');
      }
      await part.parent.create(recursive: true);
      final out = part.openWrite();
      var got = 0;
      try {
        await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
          out.add(chunk);
          got += chunk.length;
          final p = r.size == 0 ? 0.0 : (got / r.size).clamp(0.0, 1.0);
          if (p - progress >= .01) {
            progress = p;
            notifyListeners();
          }
        }
      } finally {
        await out.close();
      }
      if (!await _verified(part)) {
        throw const ApiException(0, 'corrupt', 'The download was damaged. Try again.');
      }
      await part.rename(_file.path);
      _set(UpdateState.ready);
    } catch (e) {
      if (await part.exists()) await part.delete();
      _set(UpdateState.available);
      if (e is ApiException) rethrow;
      throw const ApiException(0, 'offline', 'The download was interrupted. Try again.');
    }
  }

  Future<void> install() async {
    if (state != UpdateState.ready) return;
    _set(UpdateState.installing);
    try {
      await _installer.install(_file.path);
    } on PlatformException catch (e) {
      throw ApiException(0, 'install', e.message ?? 'Android could not install the update.');
    } finally {
      // On success Android replaces the app before this runs.
      if (state == UpdateState.installing) _set(UpdateState.ready);
    }
  }
}
