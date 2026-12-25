import 'dart:io';

import 'package:apex/core/api.dart';
import 'package:apex/core/updater.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core_test.dart' show MemoryStore, reply;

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
  'assets': [
    {'id': 6, 'name': 'Apex-armeabi-v7a.apk', 'size': 1, 'digest': 'sha256:00'},
    {'id': 7, 'name': 'Apex-arm64-v8a.apk', 'size': apk.length, 'digest': digest ?? 'sha256:${sha256.convert(apk)}'},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeInstaller installer;
  late MemoryStore store;
  late List<http.BaseRequest> seen;
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('apex');
    installer = FakeInstaller('${dir.path}/updates');
    store = MemoryStore();
    seen = [];
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// A private repository: only the token `pat` can see it.
  Future<Updater> make(List<Object> releases) async {
    SharedPreferences.setMockInitialValues({});
    final u = Updater(
      store,
      await SharedPreferences.getInstance(),
      installer,
      api: 'https://gh.test',
      client: MockClient((r) async {
        seen.add(r);
        if (r.url.host == 'storage.test') return http.Response.bytes(apk, 200);
        final auth = r.headers['Authorization'];
        if (auth != null && auth != 'Bearer pat') return http.Response('{}', 401);
        if (auth == null) return http.Response('{}', 404);
        if (r.url.path.endsWith('/assets/7')) {
          return http.Response('', 302, headers: {'location': 'https://storage.test/x'}, isRedirect: true);
        }
        return reply(releases);
      }),
    );
    addTearDown(u.dispose);
    return u;
  }

  test('versions compare by number, and pubspec matches the app', () {
    expect(compareVersions('v1.10.0', '1.9.9'), greaterThan(0));
    expect(compareVersions('1.0.0', '1.0.0+4'), 0);
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: $appVersion+'));
  });

  test('the newest published release for this phone wins', () {
    final r = Release.newest([rel('v2.0.0'), rel('v9.0.0', draft: true), rel('v2.1.0'), rel('nightly')], 'arm64-v8a');
    expect((r!.version, r.assetId), ('2.1.0', 7));
    expect(Release.newest([rel('v2.0.0')], 'x86'), isNull);
  });

  test('without a token a private repository asks for one', () async {
    final u = await make([rel('v9.0.0')]);
    await u.start();
    expect(u.state, UpdateState.needsToken);
    await expectLater(u.connect('wrong'), throwsA(isA<ApiException>()));
    expect(store.value, isNull);
    await u.connect(' pat ');
    expect(store.value, 'pat');
    for (var i = 0; i < 100 && u.state != UpdateState.ready; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(u.state, UpdateState.ready);
  });

  test('downloads on its own, keeps the token off storage, and installs', () async {
    store.value = 'pat';
    final u = await make([rel('v9.0.0')]);
    await u.start();
    expect(u.state, UpdateState.ready);
    final storage = seen.singleWhere((r) => r.url.host == 'storage.test');
    expect(storage.headers.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')));
    await u.install();
    expect(File(installer.installed.single).readAsBytesSync(), apk);
  });

  test('waits for a tap on mobile data', () async {
    store.value = 'pat';
    installer.onMobileData = true;
    final u = await make([rel('v9.0.0')]);
    await u.start();
    expect(u.state, UpdateState.available);
  });

  test('a file that does not match its checksum is never offered', () async {
    store.value = 'pat';
    final u = await make([rel('v9.0.0', digest: 'sha256:${'0' * 64}')]);
    await u.start();
    expect(u.state, UpdateState.available);
    await expectLater(u.download(), throwsA(isA<ApiException>()));
    expect(Directory(installer.dir).listSync(), isEmpty);
  });

  test('an older or equal release is not an update', () async {
    store.value = 'pat';
    final u = await make([rel('v$appVersion')]);
    await u.start();
    expect((u.state, u.release), (UpdateState.idle, null));
  });
}
