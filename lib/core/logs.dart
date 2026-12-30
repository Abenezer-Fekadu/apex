import 'api.dart';

/// What Vercel records about a site.
enum LogKind {
  /// Every request, also those answered with a file or from the cache.
  requests('vercel.proxy_response', [
    'requestId',
    'deploymentId',
    'environment',
    'requestHostname',
    'requestPath',
    'requestMethod',
    'httpStatus',
    'cacheResult',
    'pathType',
    'edgeNetworkRegion',
    'clientIpCountry',
    'wafAction',
  ]),

  /// What functions and middleware print.
  output('vercel.log', [
    'requestId',
    'deploymentId',
    'environment',
    'domain',
    'requestPath',
    'requestMethod',
    'source',
    'level',
    'message',
    'region',
    'truncated',
  ]);

  const LogKind(this.event, this.fields);
  final String event;
  final List<String> fields;
}

/// How far back to ask, longest first. A plan that keeps less refuses, and then the next one is tried.
List<Duration> logWindows(String? plan, LogKind kind) => [
  if (plan != 'hobby') const Duration(hours: 24),
  if (plan == 'hobby' && kind == LogKind.requests) const Duration(hours: 12),
  const Duration(hours: 1),
  const Duration(minutes: 30),
];

/// Fields a 400 answer names as not available, as Vercel's own command-line tool reads them.
Set<String> refusedFields(String message) => {for (final m in RegExp(r'field "(\w{1,64})"').allMatches(message)) m[1]!};

/// One event in the shape of a live log line, so both are drawn alike.
Json logRow(LogKind kind, Json e) {
  final t = e['timestamp'];
  final at = t is num
      ? (t < 1e12 ? t * 1000 : t).toInt()
      : (DateTime.tryParse('$t') ?? DateTime.fromMillisecondsSinceEpoch(0)).millisecondsSinceEpoch;
  final requests = kind == LogKind.requests;
  final r = <String, dynamic>{
    ...e,
    'timestampInMs': at,
    'domain': e['requestHostname'] ?? e['domain'] ?? '',
    'requestMethod': e['requestMethod'] ?? '',
    'requestPath': e['requestPath'] ?? '',
    'responseStatusCode': e['httpStatus'] ?? 0,
    'messageTruncated': e['truncated'] == true,
    'source': requests ? e['pathType'] : e['source'],
  };
  // Lines of one request share its ID and often the moment, so the text belongs to the key.
  r['rowId'] = '${e['requestId']}|$at|${r['requestPath']}|${e['message'] ?? ''}';
  return r;
}

/// Whether a live line was already loaded with the earlier ones, which know it under another ID.
String logPrint(Json r) => '${r['timestampInMs']}|${r['requestPath']}|${'${r['message'] ?? ''}'.trim()}';

/// Vercel refuses more than milliseconds, while Android's clock gives microseconds.
String _stamp(DateTime t) =>
    DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch, isUtc: true).toIso8601String();

typedef LogPage = ({List<Json> rows, String? next, DateTime since, DateTime until, Set<String> without});

/// Reads recorded events, newest first. [after] asks only for what is newer than an earlier answer.
Future<LogPage> readLogs(
  Api api,
  LogKind kind, {
  required String projectId,
  String? deploymentId,
  String? plan,
  DateTime? after,
  LogPage? more,
  Set<String> without = const {},
  DateTime? now,
}) async {
  final end = more?.until ?? now ?? DateTime.now();
  final starts = more != null
      ? [more.since]
      : after != null
      ? [after]
      : [for (final w in logWindows(plan, kind)) end.subtract(w)];
  final gone = {...without, ...?more?.without};
  var i = 0;
  while (true) {
    try {
      final r = await api.post(
        '/v1/observability/events',
        body: {
          'event': kind.event,
          'scope': {
            'ownerId': api.teamId,
            'projectIds': [projectId],
          },
          'timeRange': {'start': _stamp(starts[i]), 'end': _stamp(end)},
          if (deploymentId != null) 'filter': 'deploymentId:"$deploymentId"',
          'select': [
            for (final f in kind.fields)
              if (!gone.contains(f)) f,
          ],
          'order': 'desc',
          'limit': 100,
          'cursor': ?more?.next,
        },
      );
      final page = r['pagination'] as Map?;
      return (
        rows: [for (final e in r['events'] as List? ?? const []) logRow(kind, Json.from(e as Map))],
        next: page?['hasMore'] == true ? page!['nextCursor'] as String? : null,
        since: starts[i],
        until: end,
        without: gone,
      );
    } on ApiException catch (e) {
      final refused = refusedFields('${e.message} ${e.details ?? ''}')
          .intersection(kind.fields.toSet())
          .difference(gone);
      if (e.status == 400 && refused.isNotEmpty) {
        gone.addAll(refused);
      } else if (const {400, 402, 403}.contains(e.status) && !e.invalidToken && i + 1 < starts.length) {
        i++;
      } else {
        rethrow;
      }
    }
  }
}
