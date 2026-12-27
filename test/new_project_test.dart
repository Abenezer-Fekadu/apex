import 'dart:convert';

import 'package:apex/core/session.dart';
import 'package:apex/core/theme.dart';
import 'package:apex/screens/new_project.dart';
import 'package:apex/widgets/page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core_test.dart' show MemoryStore, denied, reply;

/// Opens the import screen in a team, against an API that treats `teamId` the way Vercel does.
Future<List<http.Request>> open(WidgetTester tester, {bool teamToken = false}) async {
  tester.view
    ..physicalSize = const Size(1080, 2400)
    ..devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);
  final seen = <http.Request>[];
  SharedPreferences.setMockInitialValues({});
  session = Session(
    MemoryStore(),
    await SharedPreferences.getInstance(),
    client: MockClient((r) async {
      seen.add(r);
      final team = r.url.queryParameters['teamId'];
      switch (r.url.path) {
        case '/v2/user':
          return reply({
            'user': {'id': 'u', 'username': 'maya', 'name': 'Maya', 'version': 'northstar'},
          });
        case '/v2/teams':
          return reply({
            'teams': [
              {'id': 'team_1', 'slug': 'north', 'name': 'North'},
            ],
          });
        case '/v1/integrations/git-namespaces':
          if (team != null) {
            return reply({
              'error': {'code': 'bad_request', 'message': 'specifying `teamId` is not supported by this endpoint.'},
            }, 400);
          }
          if (teamToken) {
            return reply({
              'error': {'code': 'forbidden', 'message': 'Not authorized'},
            }, 403);
          }
          return http.Response(
            jsonEncode([
              {'provider': 'github', 'slug': 'maya', 'id': 99, 'ownerType': 'user', 'installationId': 12},
            ]),
            200,
          );
        case '/v1/integrations/search-repo':
          expect(team, 'team_1');
          return reply({
            'repos': [
              {'id': 1, 'name': 'web', 'slug': 'web', 'namespace': 'maya', 'defaultBranch': 'main', 'private': true},
            ],
          });
      }
      return denied;
    }),
  );
  await session.addToken('tok');
  expect(session.scope!.id, 'team_1');
  await tester.pumpWidget(MaterialApp(theme: buildTheme(Geist.darkTokens), home: const NewProjectScreen()));
  await tester.pumpAndSettle();
  return seen;
}

void main() {
  testWidgets('lists repositories inside a team', (tester) async {
    final seen = await open(tester);
    expect(find.text('web'), findsOneWidget);
    final q = seen.last.url.queryParameters;
    expect((q['namespaceId'], q['installationId']), ('99', '12'));
  });

  testWidgets('a token limited to a team can still pick a repository', (tester) async {
    final seen = await open(tester, teamToken: true);
    expect(find.text('web'), findsOneWidget);
    expect(seen.last.url.queryParameters.containsKey('namespaceId'), isFalse);
  });
}
