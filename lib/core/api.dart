import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;

class ApiException implements Exception {
  final int status;
  final String code;
  final String message;
  final Json? details;
  const ApiException(this.status, this.code, this.message, [this.details]);

  bool get offline => status == 0;

  /// Vercel answers 403 with `invalidToken: true` for dead tokens, and 401 for missing ones.
  bool get invalidToken => status == 401 || (status == 403 && details?['invalidToken'] == true);
  bool get forbidden => status == 403;

  @override
  String toString() => message;
}

/// Talks to api.vercel.com. One instance is bound to one token + one scope, so a
/// response can never land in a different team after the user switches.
class Api {
  static const base = String.fromEnvironment('API_BASE', defaultValue: 'https://api.vercel.com');
  static const _timeout = Duration(seconds: 30);

  final String token;
  final String? teamId;
  final http.Client _http;

  Api(this.token, {this.teamId, http.Client? client}) : _http = client ?? http.Client();

  Uri _uri(String path, Map<String, Object?>? query, bool scoped) {
    // A list repeats the parameter: by=day&by=country.
    final params = <String, dynamic>{
      for (final e in (query ?? const <String, Object?>{}).entries)
        if (e.value is Iterable)
          e.key: [for (final v in e.value! as Iterable) '$v']
        else if (e.value != null && '${e.value}'.isNotEmpty)
          e.key: '${e.value}',
      if (scoped && teamId != null) 'teamId': teamId!,
    };
    final u = Uri.parse('$base$path');
    return params.isEmpty ? u : u.replace(queryParameters: params);
  }

  Future<dynamic> send(
    String method,
    String path, {
    Map<String, Object?>? query,
    Object? body,
    bool scoped = true,
  }) async => decodeBody(await sendText(method, path, query: query, body: body, scoped: scoped));

  /// Like [send], for bodies worth decoding away from the UI thread.
  Future<String> sendText(
    String method,
    String path, {
    Map<String, Object?>? query,
    Object? body,
    bool scoped = true,
  }) async {
    final req = http.Request(method, _uri(path, query, scoped))
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(_timeout)).timeout(_timeout);
    } on TimeoutException {
      throw const ApiException(0, 'timeout', 'Vercel took too long to respond. Check your connection and try again.');
    } on http.ClientException {
      throw const ApiException(0, 'offline', 'Could not reach Vercel. Check your connection and try again.');
    }
    final text = utf8.decode(res.bodyBytes, allowMalformed: true);
    if (res.statusCode >= 400) throw parseError(res.statusCode, text);
    return text;
  }

  Future<dynamic> get(String path, {Map<String, Object?>? query, bool scoped = true}) =>
      send('GET', path, query: query, scoped: scoped);
  Future<dynamic> post(String path, {Map<String, Object?>? query, Object? body}) =>
      send('POST', path, query: query, body: body);
  Future<dynamic> patch(String path, {Map<String, Object?>? query, Object? body}) =>
      send('PATCH', path, query: query, body: body);
  Future<dynamic> put(String path, {Map<String, Object?>? query, Object? body}) =>
      send('PUT', path, query: query, body: body);
  Future<dynamic> delete(String path, {Map<String, Object?>? query, Object? body}) =>
      send('DELETE', path, query: query, body: body);

  /// Streams newline-delimited JSON (runtime logs). Cancelling closes the socket.
  Stream<Json> stream(String path, {Map<String, Object?>? query}) {
    late final StreamController<Json> out;
    http.Client? client;
    StreamSubscription<String>? sub;
    var cancelled = false;
    Future<void> start() async {
      client = http.Client();
      try {
        final req = http.Request('GET', _uri(path, query, true))..headers['Authorization'] = 'Bearer $token';
        final res = await client!.send(req).timeout(_timeout);
        if (cancelled) return;
        if (res.statusCode >= 400) throw parseError(res.statusCode, await res.stream.bytesToString());
        sub = res.stream
            .transform(const Utf8Decoder(allowMalformed: true))
            .transform(const LineSplitter())
            .listen(
              (line) {
                if (line.trim().isEmpty) return;
                try {
                  final v = jsonDecode(line);
                  if (v is Json) out.add(v);
                } on FormatException {
                  // A partial or keep-alive line; nothing to show.
                }
              },
              onError: (Object _) =>
                  out.addError(const ApiException(0, 'disconnected', 'The log stream was disconnected.')),
              onDone: out.close,
              cancelOnError: true,
            );
      } catch (e) {
        if (cancelled) return;
        out.addError(
          e is ApiException
              ? e
              : const ApiException(0, 'offline', 'Could not reach Vercel. Check your connection and try again.'),
        );
        await out.close();
      }
    }

    out = StreamController<Json>(
      onListen: start,
      onCancel: () async {
        cancelled = true;
        await sub?.cancel();
        client?.close();
      },
    );
    return out.stream;
  }
}

/// Bodies are JSON, but event endpoints may answer as newline-delimited JSON.
dynamic decodeBody(String text) {
  if (text.trim().isEmpty) return null;
  try {
    return jsonDecode(text);
  } on FormatException {
    final rows = <dynamic>[];
    for (final line in const LineSplitter().convert(text)) {
      if (line.trim().isEmpty) continue;
      try {
        rows.add(jsonDecode(line));
      } on FormatException {
        continue;
      }
    }
    return rows;
  }
}

ApiException parseError(int status, String text) {
  Json? err;
  try {
    final j = jsonDecode(text);
    if (j is Json) err = j['error'] is Json ? j['error'] as Json : j;
  } on FormatException {
    err = null;
  }
  final code = '${err?['code'] ?? 'http_$status'}';
  var message = '${err?['message'] ?? ''}'.trim();
  if (status == 429) message = 'Vercel is rate limiting this token. Wait a moment and try again.';
  if (err?['invalidToken'] == true || status == 401) {
    message = 'Vercel rejected this token. It may be mistyped, expired or revoked.';
  }
  if (message.isEmpty) {
    message = switch (status) {
      403 => 'This token does not have permission to do that.',
      404 => 'Not found. It may have been deleted, or it is in another scope.',
      >= 500 => 'Vercel had a problem handling that (HTTP $status). Try again shortly.',
      _ => 'Request failed (HTTP $status).',
    };
  }
  return ApiException(status, code, message, err);
}
