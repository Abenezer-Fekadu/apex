import 'dart:io';

import 'package:apex/core/api.dart';
import 'package:apex/core/updater.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core_test.dart' show reply;

class FakeInstaller implements Installer {
  FakeInstaller(this.dir);
  final String dir;
  bool onMobileData = false;
  final installed = <String>[];
  @override
  Future<Map<String, String>?> device() async => {'abi': 'arm64-v8a', 'dir': dir};
  @override
  Future<bool> metered() async => onMobileData;
  @override
  Future<void> install(String path) async => installed.add(path);
}

final apk = List.generate(5000, (i) => i % 251);

Map<String, Object?> rel(String tag, {bool draft = false, String? digest}) => {
  'tag_name': tag,
  'draft': draft,
  'prerelease': false,
  'body': 'News of $tag',
  'assets': [
    {'name': 'Apex-armeabi-v7a.apk', 'size': 1, 'digest': 'sha256:00', 'browser_download_url': 'https://dl.test/wrong'},
    {
      'name': 'Apex-arm64-v8a.apk',
      'size': apk.length,
      'digest': digest ?? 'sha256:${sha256.convert(apk)}',
      'browser_download_url': 'https://dl.test/$tag',
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeInstaller installer;
  late List<http.BaseRequest> seen;
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('apex');
    installer = FakeInstaller('${dir.path}/updates');
    seen = [];
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<Updater> make(
    List<Object> releases, {
    int api = 200,
    int file = 404,
    bool known = false,
    Map<String, Object> prefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final u = Updater(
      await SharedPreferences.getInstance(),
      installer,
      known: known,
      api: 'https://gh.test',
      client: MockClient((r) async {
        seen.add(r);
        if (r.url.host == 'dl.test') return http.Response.bytes(apk, 200);
        if (r.url.path.endsWith('/latest/download/update.json')) return reply(releases.first, file);
        return reply(releases, api);
      }),
    );
    addTearDown(u.dispose);
    return u;
  }

  test('versions compare by number; pubspec and changelog match the app', () {
    expect(compareVersions('v1.10.0', '1.9.9'), greaterThan(0));
    expect(compareVersions('1.0.0', '1.0.0+4'), 0);
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: $appVersion+'));
    final log = readChangelog(File('CHANGELOG.md').readAsStringSync());
    expect(log.first.version, appVersion);
    expect(log.every((c) => c.date != null && c.notes.isNotEmpty), isTrue);
  });

  test('lists every newer published release for this phone, newest first', () {
    final all = [rel('v2.0.0'), rel('v9.0.0', draft: true), rel('v2.1.0'), rel('nightly'), rel('v1.0.0')];
    expect([for (final r in Release.newer(all, 'arm64-v8a', '1.0.0')) r.version], ['2.1.0', '2.0.0']);
    expect(Release.newer(all, 'x86', '1.0.0'), isEmpty);
  });

  test('reads headings, items and text', () {
    expect(readNotes('Hello\n\nFixed\n- **One**: a\n### Two\n* b\nend'), [
      (NoteKind.text, 'Hello'),
      (NoteKind.heading, 'Fixed'),
      (NoteKind.item, '**One**: a'),
      (NoteKind.heading, 'Two'),
      (NoteKind.item, 'b'),
      (NoteKind.text, 'end'),
    ]);
  });

  test('downloads on its own without any token, and installs', () async {
    final u = await make([rel('v9.0.0')]);
    await u.start();
    expect((u.state, u.asked, u.release!.notes), (UpdateState.ready, false, 'News of v9.0.0'));
    expect(seen.any((r) => r.headers.keys.any((k) => k.toLowerCase() == 'authorization')), isFalse);
    await u.update();
    expect(File(installer.installed.single).readAsBytesSync(), apk);
  });

  test('reads the update file when the API turns the network away', () async {
    final u = await make([rel('v9.0.0')], api: 403, file: 200);
    await u.start();
    expect(u.state, UpdateState.ready);
  });

  test('says so when GitHub does not answer', () async {
    final u = await make([rel('v9.0.0')], api: 403);
    await u.start();
    expect(u.state, UpdateState.idle);
    await expectLater(u.check(), throwsA(isA<ApiException>()));
  });

  test('on mobile data one tap downloads and installs', () async {
    installer.onMobileData = true;
    final u = await make([rel('v9.0.0')]);
    await u.start();
    expect(u.state, UpdateState.available);
    await u.update();
    expect(installer.installed, hasLength(1));
  });

  test('a file that does not match its checksum is never offered', () async {
    final u = await make([rel('v9.0.0', digest: 'sha256:${'0' * 64}')]);
    await u.start();
    await u.update();
    expect(u.state, UpdateState.available);
    expect(u.problem, contains('damaged'));
    expect(installer.installed, isEmpty);
    expect(Directory(installer.dir).listSync(), isEmpty);
  });

  test('an older or equal release is not an update', () async {
    final u = await make([rel('v$appVersion')]);
    await u.start();
    expect((u.state, u.release), (UpdateState.idle, null));
  });

  test('a hidden offer stays hidden until the next version', () async {
    final u = await make([rel('v9.0.0')]);
    await u.start();
    u.dismiss();
    expect(u.hidden, isTrue);
    final next = await make([rel('v9.1.0')], prefs: {'hiddenUpdate': '9.0.0'});
    await next.start();
    expect(next.hidden, isFalse);
  });

  test('news are announced once, and only after an update', () async {
    expect((await make([])).updated, isFalse);
    expect((await make([], prefs: {'version': appVersion}, known: true)).updated, isFalse);
    final u = await make([], prefs: {'version': '2.0.0'});
    expect(u.updated, isTrue);
    u.seen();
    expect(u.updated, isFalse);
    expect((await make([], known: true)).updated, isTrue, reason: 'versions before 2.3 did not save theirs');
  });
}
