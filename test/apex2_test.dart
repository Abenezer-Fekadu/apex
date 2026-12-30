import 'dart:convert';

import 'package:apex/core/billing.dart';
import 'package:apex/core/format.dart';
import 'package:apex/core/numbers.dart';
import 'package:apex/core/theme.dart';
import 'package:apex/core/watcher.dart';
import 'package:flutter_test/flutter_test.dart';

Deployment dep(String id, String state, num at, {String? target, String project = 'p'}) => Deployment({
  'uid': id,
  'state': state,
  'created': at,
  'target': target,
  'name': project,
  'projectId': project,
  'url': 'u',
});

void main() {
  test('notifies once per outcome, and never for what was already there', () {
    final before = {'a': 'BUILDING', 'b': 'READY', 'c': 'BUILDING'};
    final now = [
      dep('d', 'ERROR', 40),
      dep('a', 'READY', 30, target: 'production'),
      dep('b', 'READY', 20),
      dep('c', 'BUILDING', 10),
      dep('old', 'READY', 1),
    ];
    final at = DateTime.fromMillisecondsSinceEpoch(1000);
    final alerts = finished(before, now, at: at);
    expect([for (final a in alerts) '${a.kind} ${a.payload}'], ['failed deployment/d', 'production deployment/a']);
    expect(finished({for (final d in now) d.id: d.state}, now, at: at), isEmpty);
    expect(finished({}, now, at: at), isEmpty, reason: 'the first check only learns what exists');
    final later = at.add(const Duration(days: 1));
    expect(finished(before, now, at: later), isEmpty, reason: 'old news is not an alert');
  });

  test('widgets show the newest deployment of each project', () {
    final rows = widgetRows([dep('2', 'READY', 2), dep('1', 'ERROR', 1), dep('3', 'ERROR', 1, project: 'q')]);
    expect([for (final r in rows) r['id']], ['2', '3']);
  });

  test('charges add up by day, product and project, and bad lines are skipped', () {
    Object line(String day, String service, num cost, num billed, String? project) => jsonEncode({
      'ChargePeriodStart': '${day}T08:00:00.000Z',
      'ServiceName': service,
      'EffectiveCost': cost,
      'BilledCost': billed,
      'Tags': {'ProjectName': ?project},
    });
    final text = [
      line('2026-01-01', 'CPU', 2, 0, 'web'),
      line('2026-01-02', 'CPU', 3, 1, 'web'),
      line('2026-01-02', 'Edge', 4, 0, null),
      '{"cut',
    ].join('\n');
    final b = parseCharges((text, DateTime.utc(2026), DateTime.utc(2026, 1, 4)));
    expect((b.usage, b.billed), (9.0, 1.0));
    expect([for (final p in b.days) p.total], [2, 7, 0]);
    expect(b.services.first, ('CPU', 5.0));
  });

  test('schedules read as words', () {
    expect(cronText('*/15 * * * *'), 'Every 15 minutes');
    expect(cronText('0 8 * * *'), contains('08:00'));
    expect(cronText('nonsense'), 'nonsense');
  });

  test('a saved look survives, and unknown values fall back', () {
    final k = const Look().copy(accent: 'purple', compact: true, home: ['recent', 'attention']);
    final back = Look.fromJson(jsonDecode(jsonEncode(k.toJson())) as Map<String, dynamic>);
    expect([back.accent, back.compact, ...back.home], ['purple', true, 'recent', 'attention']);
    final odd = Look.fromJson({
      'accent': 'neon',
      'start': 9,
      'home': ['gone', 'recent'],
    });
    expect([odd.accent, odd.start, ...odd.home], ['mono', 3, 'status', 'recent']);
    // A look saved by 2.0 moves to the fluid style, but keeps what was picked on purpose.
    final kept = Look.fromJson({
      'card': 'fill',
      'corners': 'soft',
      'home': ['pinned', 'spend'],
    });
    expect([kept.card, kept.corners, ...kept.home], ['fill', 'round', 'status', 'projects', 'spend']);
    expect(Look.fromJson(Look.classic.toJson()).card, 'line');
  });
}
