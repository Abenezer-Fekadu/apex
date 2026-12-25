import 'dart:convert';

import 'package:apex/core/api.dart';
import 'package:apex/core/format.dart';
import 'package:apex/core/query.dart';
import 'package:apex/core/session.dart';
import 'package:apex/screens/logs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MemoryStore implements SecretStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> clear() async => value = null;
}

http.Response reply(Object? body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

final denied = reply({
  'error': {'code': 'forbidden', 'message': 'Not authorized'},
}, 403);

Future<Session> sessionWith(Map<String, http.Response> routes, {MemoryStore? store}) async {
  SharedPreferences.setMockInitialValues({});
  return Session(
    store ?? MemoryStore(),
    await SharedPreferences.getInstance(),
    client: MockClient((r) async => routes[r.url.path] ?? denied),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('dotenv: quotes, exports, comments and multi-line values', () {
    expect(
      parseDotenv('''
# comment
export A=1
B = "two words"   # note
C='raw \$x \\n'
D=url#fragment # trailing
E="line1\\nline2"
F=
KEY="-----BEGIN-----
abc
-----END-----"
not a line
'''),
      {
        'A': '1',
        'B': 'two words',
        'C': r'raw $x \n',
        'D': 'url#fragment',
        'E': 'line1\nline2',
        'F': '',
        'KEY': '-----BEGIN-----\nabc\n-----END-----',
      },
    );
  });

  test('build events are read in both shapes and stripped of colour codes', () {
    final flat = LogLine.fromBuild({
      'type': 'stderr',
      'id': '1',
      'date': 5,
      'text': '\x1B[31mboom\x1B[0m',
      'level': 'error',
    })!;
    expect((flat.text, flat.isError), ('boom', true));
    final wrapped = LogLine.fromBuild({
      'type': 'stdout',
      'created': 5,
      'payload': {'id': '2', 'date': 6, 'text': 'ok\n'},
    })!;
    expect((wrapped.text, wrapped.at), ('ok', 6));
    expect(LogLine.fromBuild({'type': 'delimiter', 'text': 'x'}), isNull);
  });

  test('newline-delimited bodies decode to a list', () {
    expect(decodeBody('{"a":1}\n{"a":2}\n'), [
      {'a': 1},
      {'a': 2},
    ]);
    expect(decodeBody(''), isNull);
  });

  test('a full token lists every team and starts on the default one', () async {
    final s = await sessionWith({
      '/v2/user': reply({
        'user': {'id': 'u', 'username': 'maya', 'name': 'Maya', 'version': 'northstar', 'defaultTeamId': 'team_b'},
      }),
      '/v5/user/tokens/current': reply({
        'token': {
          'id': 't',
          'name': 'Phone',
          'scopes': [
            {'type': 'user'},
          ],
        },
      }),
      '/v2/teams': reply({
        'teams': [
          {'id': 'team_a', 'slug': 'a', 'name': 'A'},
          {'id': 'team_b', 'slug': 'b', 'name': 'B'},
        ],
      }),
    });
    await s.addToken('  Bearer tok \n');
    expect(s.account!.scopes.map((x) => x.id), ['team_a', 'team_b']);
    expect((s.scope!.id, s.api!.token, s.api!.teamId), ('team_b', 'tok', 'team_b'));
  });

  test('a token limited to one team works even when user and team lists are refused', () async {
    final s = await sessionWith({
      '/v5/user/tokens/current': reply({
        'token': {
          'id': 't',
          'name': 'CI',
          'scopes': [
            {'type': 'team', 'teamId': 'team_x'},
          ],
        },
      }),
      '/v2/teams/team_x': reply({'id': 'team_x', 'slug': 'x', 'name': 'X'}),
    });
    await s.addToken('tok');
    expect(s.account!.scopes.map((x) => x.id), ['team_x']);
    expect(s.api!.teamId, 'team_x');
  });

  test('bad tokens are refused and nothing is stored', () async {
    final store = MemoryStore();
    final s = await sessionWith({}, store: store);
    await expectLater(s.addToken('nope'), throwsA(isA<ApiException>()));
    expect((s.signedIn, store.value), (false, null));
  });

  test('the session survives a restart, and removing the token clears it', () async {
    final store = MemoryStore();
    final routes = {
      '/v2/user': reply({
        'user': {'id': 'u', 'username': 'maya', 'name': 'Maya'},
      }),
    };
    final first = await sessionWith(routes, store: store);
    await first.addToken('tok');
    final second = await sessionWith(routes, store: store);
    await second.restore();
    expect((second.api!.token, second.scope!.id), ('tok', null));
    await second.remove(second.account!);
    expect((second.signedIn, store.value), (false, null));
  });

  test('refreshing page one keeps later pages and drops deleted rows', () async {
    SharedPreferences.setMockInitialValues({});
    final cache = QueryCache(await SharedPreferences.getInstance(), 'k');
    var first = ['5', '4', '3'];
    final q = PagedQuery(
      cache,
      'x',
      (cursor) async => {
        'items': [
          for (final i in cursor == null ? first : ['2', '1']) {'id': i},
        ],
        'next': cursor == null ? 3 : null,
      },
      idOf: (j) => '${j['id']}',
    );
    await pumpEventQueue();
    await q.loadMore();
    expect(q.items.map((i) => i['id']), ['5', '4', '3', '2', '1']);
    first = ['6', '5', '3']; // 6 is new, 4 was deleted
    await q.refresh();
    expect(q.items.map((i) => i['id']), ['6', '5', '3', '2', '1']);
    expect(q.hasMore, isFalse);
    q.dispose();
  });

  test('rejected tokens and rate limits read clearly', () {
    expect(
      parseError(403, '{"error":{"code":"forbidden","message":"Not authorized","invalidToken":true}}').invalidToken,
      isTrue,
    );
    expect(parseError(429, '').message, contains('rate limiting'));
    expect(parseError(502, '<html>').message, contains('502'));
  });
}
