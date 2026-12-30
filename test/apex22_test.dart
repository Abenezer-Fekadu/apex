import 'package:apex/core/format.dart';
import 'package:apex/core/watcher.dart';
import 'package:apex/screens/config_store.dart';
import 'package:apex/screens/deployment.dart';
import 'package:apex/screens/rollout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a config value survives being shown and saved again', () {
    for (final v in [
      true,
      42,
      null,
      'hello',
      'true',
      '42',
      '"quoted"',
      '',
      [1, 'a'],
      {'cart': 20},
    ]) {
      expect(configValue(configText(v)), v);
    }
    expect(configValue('Welcome back'), 'Welcome back');
  });

  test('rollout steps must rise and stay below everyone', () {
    expect(rolloutSteps('10, 50'), [10, 50]);
    expect(rolloutSteps('5% 25%'), [5, 25]);
    for (final bad in ['', '50, 10', '10, 10', '0', '100', 'x']) {
      expect(rolloutSteps(bad), isNull, reason: bad);
    }
  });

  test('picks the newest shareable link', () {
    final r = {
      'protectionBypass': {
        'old': {'scope': 'shareable-link', 'createdAt': 1},
        'new': {'scope': 'shareable-link', 'createdAt': 2},
        'usr': {'scope': 'user', 'createdAt': 3},
      },
    };
    expect(shareSecret(r), 'new');
    expect(shareSecret(const <String, Object>{}), isNull);
  });

  test('a build that started and ended between two checks is still reported', () {
    Deployment d(String id, int created) => Deployment({
      'uid': id,
      'name': 'shop',
      'url': 'x',
      'projectId': 'p',
      'readyState': 'READY',
      'target': 'production',
      'created': created,
      'ready': created,
    });
    final a = finished({'old': 'READY'}, [d('new', 20), d('old', 10)], at: DateTime.fromMillisecondsSinceEpoch(30));
    expect([for (final x in a) (x.payload, x.project, x.url)], [('deployment/new', 'p', 'x')]);
  });
}
