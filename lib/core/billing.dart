import 'dart:convert';

import 'api.dart';
import 'numbers.dart';

/// Totals from Vercel's FOCUS charge export (one JSON object per line, one line per charge and day).
class Bill {
  Bill(this.billed, this.usage, this.days, this.services, this.projects);

  /// [billed] is what is invoiced; [usage] is what the use is worth, before included credit covers it.
  final double billed, usage;
  final List<Point> days;
  final List<(String, double)> services, projects;
}

/// Runs off the UI thread: busy teams have thousands of lines a month.
Bill parseCharges((String, DateTime, DateTime) input) {
  final (text, from, to) = input;
  var billed = 0.0, usage = 0.0;
  final services = <String, double>{}, projects = <String, double>{};
  final rows = <(DateTime, List<double>)>[];
  for (final line in const LineSplitter().convert(text)) {
    if (line.trim().isEmpty) continue;
    final Json c;
    try {
      c = jsonDecode(line) as Json;
    } on FormatException {
      continue;
    }
    final cost = ((c['EffectiveCost'] ?? 0) as num).toDouble();
    billed += ((c['BilledCost'] ?? 0) as num).toDouble();
    usage += cost;
    final at = DateTime.tryParse('${c['ChargePeriodStart']}');
    if (at != null) rows.add((at, [cost]));
    services.update('${c['ServiceName']}', (v) => v + cost, ifAbsent: () => cost);
    final tags = c['Tags'];
    final project = tags is Map ? tags['ProjectName'] : null;
    projects.update('${project ?? 'Not tied to a project'}', (v) => v + cost, ifAbsent: () => cost);
  }
  List<(String, double)> top(Map<String, double> m) => [
    for (final e in m.entries)
      if (e.value.abs() >= .005) (e.key, e.value),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  return Bill(billed, usage, fill(from, to, const Duration(days: 1), rows, width: 1), top(services), top(projects));
}
