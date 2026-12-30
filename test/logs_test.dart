import 'dart:convert';

import 'package:apex/core/api.dart';
import 'package:apex/core/logs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('asks for less when the plan refuses a field or a time span', () async {
    final sent = <Json>[];
    final api = Api(
      't',
      teamId: 'team_a',
      client: MockClient((req) async {
        final b = jsonDecode(req.body) as Json;
        sent.add(b);
        http.Response no(int s, String m) => http.Response(
          jsonEncode({
            'error': {'code': 'x', 'message': m},
          }),
          s,
        );
        if ((b['select'] as List).contains('cacheResult')) return no(400, 'field "cacheResult" is not available');
        final t = b['timeRange'] as Map;
        if (t.values.any((v) => !RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$').hasMatch('$v'))) {
          return no(400, 'timeRange.start: Expected an RFC 3339 timestamp with at most millisecond precision');
        }
        if (DateTime.parse(t['end'] as String).difference(DateTime.parse(t['start'] as String)).inHours > 1) {
          return no(402, 'too long');
        }
        return http.Response(
          jsonEncode({
            'events': [
              {'timestamp': '2026-01-01T00:00:00Z', 'requestId': 'r', 'requestPath': '/', 'httpStatus': 200},
            ],
            'pagination': {'hasMore': true, 'nextCursor': 'c'},
          }),
          200,
        );
      }),
    );
    final p = await readLogs(
      api,
      LogKind.requests,
      projectId: 'prj',
      deploymentId: 'dpl_1',
      plan: 'hobby',
      now: DateTime(2026, 1, 1, 0, 0, 0, 1, 234),
    );
    expect(p.until.difference(p.since), const Duration(hours: 1));
    expect(p.without, {'cacheResult'});
    expect(p.next, 'c');
    expect(p.rows.single['responseStatusCode'], 200);
    expect(p.rows.single['timestampInMs'], DateTime.utc(2026).millisecondsSinceEpoch);
    expect(sent.last['filter'], 'deploymentId:"dpl_1"');

    await readLogs(api, LogKind.requests, projectId: 'prj', more: p);
    expect(sent.last['cursor'], 'c');
    expect(sent.last['timeRange'], sent[sent.length - 2]['timeRange'], reason: 'a cursor belongs to its time span');
  });

  test('gives up with the reason Vercel gave', () async {
    final api = Api(
      't',
      teamId: 'a',
      client: MockClient((_) async => http.Response('{"error":{"code":"forbidden","message":"No access"}}', 403)),
    );
    await expectLater(
      readLogs(api, LogKind.output, projectId: 'p'),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('No access'))),
    );
  });
}
