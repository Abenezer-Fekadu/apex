import 'dart:convert';

import 'package:apex/core/format.dart';
import 'package:apex/core/theme.dart';
import 'package:apex/screens/env.dart';
import 'package:apex/widgets/page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:apex/core/session.dart';

import 'core_test.dart' show MemoryStore, denied, reply;

void main() {
  testWidgets('pasting a .env sends one batch, and refused names are reported', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final posts = <http.Request>[];
    SharedPreferences.setMockInitialValues({});
    session = Session(
      MemoryStore(),
      await SharedPreferences.getInstance(),
      client: MockClient((r) async {
        if (r.url.path == '/v2/user') {
          return reply({
            'user': {'id': 'u', 'username': 'maya', 'name': 'Maya'},
          });
        }
        if (r.url.path != '/v10/projects/prj/env') return denied;
        if (r.method == 'GET') return reply({'envs': <Object>[]});
        posts.add(r);
        return reply({
          'created': <Object>[],
          'failed': [
            {
              'error': {'code': 'RESERVED', 'message': 'VERCEL_X is reserved'},
            },
          ],
        }, 201);
      }),
    );
    await session.addToken('tok');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Geist.darkTokens),
        home: Scaffold(body: EnvTab(project: Project({'id': 'prj', 'name': 'p'}))),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add variables'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paste .env'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), 'A=1\nVERCEL_X=2');
    await tester.pump();
    await tester.tap(find.text('Save 2 variables'));
    await tester.pumpAndSettle();

    expect(posts.single.url.queryParameters['upsert'], 'true');
    expect(jsonDecode(posts.single.body), [
      for (final (k, v) in [('A', '1'), ('VERCEL_X', '2')])
        {
          'key': k,
          'value': v,
          'type': 'encrypted',
          'target': ['production', 'preview'],
        },
    ]);
    expect(find.textContaining('VERCEL_X is reserved'), findsOneWidget);
  });
}
