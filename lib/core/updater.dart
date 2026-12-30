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
import 'session.dart';

/// Kept equal to the version in pubspec.yaml (a test checks it).
const appVersion = '2.2.0';

const updateRepo = String.fromEnvironment('UPDATE_REPO', defaultValue: 'Abenezer-Fekadu/apex');
const _updateApi = String.fromEnvironment('UPDATE_API', defaultValue: 'https://api.github.com');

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
  final String version, sha256;
  final int assetId, size;
  const Release(this.version, this.assetId, this.size, this.sha256);

  /// The newest published release that has an APK for [abi], from GitHub's release list.
  static Release? newest(List<dynamic> releases, String abi) {
    Release? best;
    for (final r in releases) {
      if (r['draft'] == true || r['prerelease'] == true) continue;
      final version = '${r['tag_name']}'.replaceFirst(RegExp('^v'), '');
      if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version)) continue;
      if (best != null && compareVersions(version, best.version) <= 0) continue;
      for (final a in r['assets'] as List) {
        final digest = '${a['digest']}';
        if ('${a['name']}'.endsWith('-$abi.apk') && digest.startsWith('sha256:')) {
          best = Release(version, a['id'] as int, a['size'] as int, digest.substring(7));
        }
      }
    }
    return best;
  }
}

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

/// The latest published version when it is newer than this one. Used from the background, where nothing is downloaded.
Future<String?> newerVersion(SecretStore store) async {
  final http.Response r;
  try {
    final token = await store.read();
    r = await http
        .get(
          Uri.parse('$_updateApi/repos/$updateRepo/releases?per_page=20'),
          headers: {
            'Accept': 'application/vnd.github+json',
            'User-Agent': 'apex-app',
            if (token != null) 'Authorization': 'Bearer $token',
          },
        )
        .timeout(const Duration(seconds: 20));
  } on Exception {
    return null;
  }
  if (r.statusCode != 200) return null;
  final found = Release.newest(jsonDecode(utf8.decode(r.bodyBytes)) as List, 'arm64-v8a');
  return found != null && compareVersions(found.version, appVersion) > 0 ? found.version : null;
}

enum UpdateState { idle, needsToken, checking, available, downloading, ready, installing }

/// Finds new versions in the GitHub releases of [updateRepo], downloads them and hands them to Android.
/// A private repository needs a GitHub token, kept encrypted and sent to GitHub's API only.
class Updater extends ChangeNotifier with WidgetsBindingObserver {
  Updater(this._store, this._prefs, this._installer, {http.Client? client, this.api = _updateApi})
    : _http = client ?? http.Client();

  static const _every = Duration(hours: 6);
  final SecretStore _store;
  final SharedPreferences _prefs;
  final Installer _installer;
  final http.Client _http;
  final String api;

  UpdateState state = UpdateState.idle;
  Release? release;
  double progress = 0;
  DateTime? checkedAt;
  bool dismissed = false;
  bool supported = false;
  String? _token, _abi, _dir;
  DateTime? _triedAt;

  bool get auto => _prefs.getBool('autoUpdate') ?? true;
  bool get hasToken => _token != null;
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
      _token = await _store.read();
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

  void dismiss() {
    dismissed = true;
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

  Map<String, String> _headers(String accept, String? token) => {
    'Accept': accept,
    'User-Agent': 'apex-app',
    'X-GitHub-Api-Version': '2022-11-28',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<List<dynamic>> _releases(String? token) async {
    final http.Response r;
    try {
      r = await _http
          .get(
            Uri.parse('$api/repos/$updateRepo/releases?per_page=20'),
            headers: _headers('application/vnd.github+json', token),
          )
          .timeout(const Duration(seconds: 20));
    } on Exception {
      throw const ApiException(0, 'offline', 'Could not reach GitHub. Check your connection and try again.');
    }
    if (r.statusCode == 200) return jsonDecode(utf8.decode(r.bodyBytes)) as List;
    throw switch (r.statusCode) {
      401 => const ApiException(401, 'github_token', 'GitHub rejected this token. It may be mistyped or expired.'),
      404 => const ApiException(404, 'github_access', 'GitHub does not show $updateRepo to this token.'),
      403 || 429 => ApiException(r.statusCode, 'github_limit', 'GitHub refused the request. Try again later.'),
      _ => ApiException(r.statusCode, 'github', 'GitHub answered with error ${r.statusCode}. Try again later.'),
    };
  }

  Future<void> check() async {
    if (!supported || _busy) return;
    final before = state;
    _triedAt = DateTime.now();
    _set(UpdateState.checking);
    try {
      await _found(await _releases(_token));
    } on ApiException catch (e) {
      final access = e.status == 401 || e.status == 404;
      _set(access ? UpdateState.needsToken : before);
      if (!access || hasToken) rethrow;
    } catch (_) {
      _set(before);
      rethrow;
    }
  }

  Future<void> _found(List<dynamic> releases) async {
    checkedAt = DateTime.now();
    final r = Release.newest(releases, _abi!);
    final newer = r != null && compareVersions(r.version, appVersion) > 0;
    if (r?.version != release?.version) dismissed = false;
    release = newer ? r : null;
    await _tidy();
    _set(
      !newer
          ? UpdateState.idle
          : await _verified(_file)
          ? UpdateState.ready
          : UpdateState.available,
    );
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

  /// Saves the token only once GitHub has shown it the releases.
  Future<void> connect(String raw) async {
    final token = raw.trim();
    if (token.isEmpty || token.contains(RegExp(r'\s'))) {
      throw const ApiException(400, 'github_token', 'That does not look like a GitHub token.');
    }
    final found = await _releases(token);
    await _store.write(token);
    _token = token;
    await _found(found);
    // A failed download is offered again as a button, so connecting still counts as done.
    unawaited(_autoDownload().catchError((Object e) => debugPrint('update download failed: ${e.runtimeType}')));
  }

  Future<void> disconnect() async {
    await _store.clear();
    _token = null;
    _triedAt = null;
    _set(UpdateState.idle);
  }

  Future<void> download() async {
    if (release == null || _busy) return;
    final r = release!, part = File('${_file.path}.part');
    progress = 0;
    _set(UpdateState.downloading);
    try {
      final res = await _open(r);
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

  /// GitHub redirects to a signed storage URL, which must not be sent the token.
  Future<http.StreamedResponse> _open(Release r) async {
    Future<http.StreamedResponse> get(Uri u, Map<String, String> headers) => _http
        .send(
          http.Request('GET', u)
            ..followRedirects = false
            ..headers.addAll(headers),
        )
        .timeout(const Duration(seconds: 30));
    var url = Uri.parse('$api/repos/$updateRepo/releases/assets/${r.assetId}');
    var res = await get(url, _headers('application/octet-stream', _token));
    for (var hops = 0; res.isRedirect && hops < 5; hops++) {
      url = url.resolve(res.headers['location']!);
      res = await get(url, const {});
    }
    if (res.statusCode != 200) {
      throw ApiException(res.statusCode, 'github', 'GitHub could not deliver the update. Try again later.');
    }
    return res;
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
