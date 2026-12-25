import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// Last known answers for one account + scope. Everything stays in memory; only
/// queries that opt in are written to disk, and secrets never opt in.
class QueryCache {
  QueryCache(this._prefs, this._ns);
  final SharedPreferences _prefs;
  final String _ns;
  final _mem = <String, dynamic>{};
  final _live = <Query>{};

  dynamic read(String key) {
    if (_mem.containsKey(key)) return _mem[key];
    final raw = _prefs.getString('q:$_ns:$key');
    if (raw == null) return null;
    return _mem[key] = jsonDecode(raw);
  }

  void write(String key, dynamic value, {bool disk = false}) {
    _mem[key] = value;
    if (disk) _prefs.setString('q:$_ns:$key', jsonEncode(value));
  }

  /// Refetches every on-screen query whose key starts with [prefix], and drops stale hidden ones.
  void invalidate(String prefix) {
    _mem.removeWhere((k, _) => k.startsWith(prefix) && !_live.any((q) => q.key == k));
    for (final q in _live.toList()) {
      if (q.key.startsWith(prefix)) q.refresh();
    }
  }

  static Future<void> wipe(SharedPreferences prefs, String accountKey) async {
    for (final k in prefs.getKeys().where((k) => k.startsWith('q:$accountKey:')).toList()) {
      await prefs.remove(k);
    }
  }
}

/// A fetch with stale-while-revalidate and optional polling. Values are raw JSON.
class Query<T> extends ChangeNotifier with WidgetsBindingObserver {
  Query(this.cache, this.key, this._fetch, {this.disk = false, this.poll}) {
    data = cache.read(key) as T?;
    cache._live.add(this);
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }
  final QueryCache cache;
  final String key;
  final Future<T> Function() _fetch;
  final bool disk;

  /// How soon to refetch given the current data; null stops polling.
  final Duration? Function(T data)? poll;

  T? data;
  Object? error;
  bool loading = false;
  bool _disposed = false;
  Timer? _timer;
  int _run = 0;

  Future<void> refresh() async {
    if (_disposed) return;
    final run = ++_run;
    _timer?.cancel();
    loading = true;
    try {
      final v = await _fetch();
      if (_disposed || run != _run) return;
      data = v;
      error = null;
      cache.write(key, v, disk: disk);
    } catch (e) {
      if (_disposed || run != _run) return;
      error = e;
    }
    loading = false;
    notifyListeners();
    _schedule();
  }

  void _schedule() {
    final d = data;
    if (d == null || poll == null) return;
    final every = poll!(d);
    if (every == null) return;
    _timer = Timer(error == null ? every : every * 3, refresh);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
    if (state == AppLifecycleState.paused) _timer?.cancel();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    cache._live.remove(this);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

/// A timestamp-paged list. Stored as {items, next} so it can be cached like any query.
class PagedQuery extends Query<Json> {
  PagedQuery._(super.cache, super.key, super.fetch, this._page, this._idOf, {super.disk, super.poll});

  factory PagedQuery(
    QueryCache cache,
    String key,
    Future<Json> Function(Object? cursor) page, {
    required String Function(Json) idOf,
    bool disk = false,
    Duration? Function(List<Json>)? poll,
  }) {
    late final PagedQuery q;
    return q = PagedQuery._(
      cache,
      key,
      () async {
        await Future<void>.value(); // The constructor starts this fetch; let `q` be assigned first.
        return q._merge(await page(null));
      },
      page,
      idOf,
      disk: disk,
      poll: poll == null ? null : (d) => poll(listOf(d['items'])),
    );
  }

  final Future<Json> Function(Object? cursor) _page;
  final String Function(Json) _idOf;
  bool loadingMore = false;

  List<Json> get items => listOf(data?['items']);
  bool get hasMore => data?['next'] != null;

  /// Keeps already-loaded later pages when the first page is refreshed.
  Json _merge(Json first) {
    final fresh = listOf(first['items']);
    final old = items;
    if (fresh.isEmpty || old.length <= fresh.length) return first;
    final cut = old.indexWhere((o) => _idOf(o) == _idOf(fresh.last));
    if (cut < 0) return first;
    final seen = {for (final f in fresh) _idOf(f)};
    final tail = old.skip(cut + 1).where((o) => !seen.contains(_idOf(o)));
    return {
      'items': [...fresh, ...tail],
      'next': data?['next'],
    };
  }

  Future<void> loadMore() async {
    if (loadingMore || loading || !hasMore) return;
    loadingMore = true;
    notifyListeners();
    final cursor = data!['next'];
    try {
      final p = await _page(cursor);
      if (_disposed) return;
      if (data?['next'] == cursor) {
        final seen = {for (final i in items) _idOf(i)};
        data = {
          'items': [...items, ...listOf(p['items']).where((i) => !seen.contains(_idOf(i)))],
          'next': p['next'],
        };
      }
      error = null;
    } catch (e) {
      if (_disposed) return;
      error = e;
    }
    loadingMore = false;
    notifyListeners();
  }
}

/// Always a fresh, modifiable list, so callers may sort it.
List<Json> listOf(dynamic v) => [
  if (v is List)
    for (final e in v)
      if (e is Map) Json.from(e),
];
