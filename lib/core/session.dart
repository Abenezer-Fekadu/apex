import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'query.dart';
import 'theme.dart';

/// Somewhere a token can act: a team, or the personal account (id == null).
class Scope {
  final String? id;
  final String name, slug;
  final String? avatar, plan;
  const Scope({this.id, required this.name, required this.slug, this.avatar, this.plan});

  factory Scope.team(Json t) => Scope(
    id: t['id'] as String,
    name: '${t['name'] ?? t['slug']}',
    slug: '${t['slug']}',
    avatar: t['avatar'] as String?,
    plan: (t['billing'] is Map) ? t['billing']['plan'] as String? : null,
  );
  factory Scope.fromJson(Json j) =>
      Scope(id: j['id'], name: j['name'], slug: j['slug'], avatar: j['avatar'], plan: j['plan']);
  Json toJson() => {'id': id, 'name': name, 'slug': slug, 'avatar': avatar, 'plan': plan};
}

class Account {
  final String key, token;
  String name, username;
  String? email, avatar, tokenName;
  int? expiresAt;
  List<Scope> scopes;
  Account({
    required this.key,
    required this.token,
    required this.name,
    required this.username,
    this.email,
    this.avatar,
    this.tokenName,
    this.expiresAt,
    required this.scopes,
  });

  factory Account.fromJson(Json j) => Account(
    key: j['key'],
    token: j['token'],
    name: j['name'],
    username: j['username'],
    email: j['email'],
    avatar: j['avatar'],
    tokenName: j['tokenName'],
    expiresAt: j['expiresAt'],
    scopes: [for (final s in j['scopes'] as List) Scope.fromJson(s as Json)],
  );
  Json toJson() => {
    'key': key,
    'token': token,
    'name': name,
    'username': username,
    'email': email,
    'avatar': avatar,
    'tokenName': tokenName,
    'expiresAt': expiresAt,
    'scopes': [for (final s in scopes) s.toJson()],
  };
}

abstract class SecretStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}

class KeychainStore implements SecretStore {
  KeychainStore([this._k = 'apex.session']);
  final String _k;
  final _s = const FlutterSecureStorage();
  @override
  Future<String?> read() => _s.read(key: _k);
  @override
  Future<void> write(String value) => _s.write(key: _k, value: value);
  @override
  Future<void> clear() => _s.delete(key: _k);
}

class Session extends ChangeNotifier {
  Session(this._store, this.prefs, {this._client}) {
    themeMode = prefs.getString('theme') ?? 'system';
    final raw = prefs.getString('look');
    if (raw != null) look = Look.fromJson(jsonDecode(raw) as Json);
  }

  final SecretStore _store;
  final SharedPreferences prefs;
  final http.Client? _client;

  List<Account> accounts = [];
  Account? account;
  Scope? scope;
  Api? api;
  late QueryCache cache = QueryCache(prefs, '');
  String themeMode = 'system';
  Look look = const Look();

  bool get signedIn => api != null;

  Future<void> restore() async {
    try {
      final raw = await _store.read();
      if (raw == null) return;
      final j = jsonDecode(raw) as Json;
      accounts = [for (final a in j['accounts'] as List) Account.fromJson(a as Json)];
      final a = accounts.where((a) => a.key == j['active']).firstOrNull ?? accounts.firstOrNull;
      if (a == null) return;
      _activate(a, a.scopes.where((s) => s.id == j['scope']).firstOrNull ?? a.scopes.first);
    } catch (e) {
      // Unreadable storage (for example the Keystore key was reset): ask for the token again.
      debugPrint('session restore failed: ${e.runtimeType}');
      accounts = [];
    }
  }

  void _activate(Account a, Scope s) {
    account = a;
    scope = s;
    api = Api(a.token, teamId: s.id, client: _client);
    cache = QueryCache(prefs, '${a.key}:${s.id ?? 'me'}');
    notifyListeners();
  }

  Future<void> _save() => _store.write(
    jsonEncode({
      'accounts': [for (final a in accounts) a.toJson()],
      'active': account?.key,
      'scope': scope?.id,
    }),
  );

  /// For looking into a scope without switching to it.
  Api apiFor(Account a, Scope s) => Api(a.token, teamId: s.id, client: _client);

  Future<void> select(Account a, Scope s) async {
    _activate(a, s);
    await _save();
  }

  /// Validates the token, finds which scopes it can act in, then stores it encrypted.
  Future<void> addToken(String raw, {String? teamHint}) async {
    final token = raw.trim().replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '');
    if (token.isEmpty || token.contains(RegExp(r'\s'))) {
      throw const ApiException(400, 'bad_token', 'That does not look like a Vercel token.');
    }
    final a = await _inspect(token, teamHint?.trim() ?? '');
    accounts.removeWhere((x) => x.token == token);
    accounts.add(a.$1);
    _activate(a.$1, a.$2);
    await _save();
  }

  Future<(Account, Scope)> _inspect(String token, String hint) async {
    final probe = Api(token, client: _client);
    Object? firstError;
    Future<dynamic> attempt(String path, [Map<String, Object?>? q]) async {
      try {
        return await probe.get(path, query: q);
      } on ApiException catch (e) {
        if (e.invalidToken || e.offline) rethrow;
        firstError ??= e;
        return null; // Team-limited tokens may be refused on some of these.
      }
    }

    final r = await Future.wait([
      attempt('/v2/user'),
      attempt('/v5/user/tokens/current'),
      attempt('/v2/teams', {'limit': 100}),
    ]);
    final user = r[0]?['user'] as Json?;
    final meta = r[1]?['token'] as Json?;
    final teams = <Json>[for (final t in (r[2]?['teams'] as List?) ?? const []) t as Json];

    final granted = [for (final s in (meta?['scopes'] as List?) ?? const []) s as Json];
    final teamIds = {
      for (final s in granted)
        if (s['type'] == 'team') s['teamId'] as String,
    };
    final wholeUser = granted.isEmpty || granted.any((s) => s['type'] == 'user');
    if (!wholeUser) teams.removeWhere((t) => !teamIds.contains(t['id']));

    final wanted = {...teamIds, if (hint.isNotEmpty) hint};
    for (final id in wanted) {
      if (teams.any((t) => t['id'] == id || t['slug'] == id)) continue;
      final t = await attempt('/v2/teams/${Uri.encodeComponent(id)}');
      if (t is Json) {
        teams.add(t);
      } else if (id == hint) {
        throw ApiException(404, 'team', 'This token cannot access the team "$hint".');
      } else {
        teams.add({'id': id, 'slug': id, 'name': 'Team ${id.length > 12 ? id.substring(0, 12) : id}'});
      }
    }

    if (user == null && meta == null && teams.isEmpty) {
      throw firstError ??
          const ApiException(401, 'bad_token', 'Vercel rejected this token. It may be mistyped, expired or revoked.');
    }
    final username = '${user?['username'] ?? teams.firstOrNull?['slug'] ?? 'vercel'}';
    final scopes = [for (final t in teams) Scope.team(t)];
    // Current accounts live entirely in teams (Hobby included); only older ones have a personal scope.
    if (scopes.isEmpty || (wholeUser && user != null && user['version'] != 'northstar')) {
      scopes.insert(0, Scope(name: '${user?['name'] ?? username}', slug: username, avatar: user?['avatar'] as String?));
    }
    final a = Account(
      key: '${user?['id'] ?? username}-${meta?['id'] ?? DateTime.now().millisecondsSinceEpoch}',
      token: token,
      name: '${user?['name'] ?? username}',
      username: username,
      email: user?['email'] as String?,
      avatar: user?['avatar'] as String?,
      tokenName: meta?['name'] as String?,
      expiresAt: (meta?['expiresAt'] as num?)?.toInt(),
      scopes: scopes,
    );
    final preferred = hint.isNotEmpty ? hint : user?['defaultTeamId'];
    return (a, scopes.where((s) => s.id == preferred || s.slug == preferred).firstOrNull ?? scopes.first);
  }

  /// Re-reads teams and token details for the active account.
  Future<void> refreshAccount() async {
    final cur = account!;
    final (fresh, _) = await _inspect(cur.token, '');
    for (final s in cur.scopes) {
      if (s.id != null && !fresh.scopes.any((f) => f.id == s.id)) fresh.scopes.add(s);
    }
    cur
      ..name = fresh.name
      ..username = fresh.username
      ..email = fresh.email
      ..avatar = fresh.avatar
      ..tokenName = fresh.tokenName
      ..expiresAt = fresh.expiresAt
      ..scopes = fresh.scopes;
    notifyListeners();
    await _save();
  }

  Future<void> remove(Account a) async {
    accounts.remove(a);
    await QueryCache.wipe(prefs, a.key);
    if (accounts.isEmpty) {
      account = null;
      scope = null;
      api = null;
      await _store.clear();
      notifyListeners();
      return;
    }
    if (account == a) _activate(accounts.first, accounts.first.scopes.first);
    notifyListeners();
    await _save();
  }

  void setLook(Look v) {
    look = v;
    prefs.setString('look', jsonEncode(v.toJson()));
    notifyListeners();
  }

  /// Projects kept at the top, by id, for the current scope.
  List<String> get pins => prefs.getStringList('pins:${scope?.id ?? 'me'}') ?? const [];
  void pin(String id, bool on) {
    prefs.setStringList('pins:${scope?.id ?? 'me'}', [...pins.where((p) => p != id), if (on) id]);
    notifyListeners();
  }

  void setTheme(String mode) {
    themeMode = mode;
    prefs.setString('theme', mode);
    notifyListeners();
  }
}
