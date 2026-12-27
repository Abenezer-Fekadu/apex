import 'format.dart';

/// 1240 -> 1.2K. Whole numbers below a thousand stay exact.
String compact(num v) {
  final a = v.abs();
  for (final (n, s) in const [(1e9, 'B'), (1e6, 'M'), (1e3, 'K')]) {
    if (a >= n) {
      final x = v / n;
      return '${x.abs() >= 100 ? x.round() : _trim(x.toStringAsFixed(1))}$s';
    }
  }
  return v == v.roundToDouble() ? '${v.round()}' : _trim(v.toStringAsFixed(2));
}

String _trim(String s) => s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;

String bytes(num v) {
  var x = v.toDouble();
  for (final u in const ['B', 'KB', 'MB', 'GB']) {
    if (x.abs() < 1000) return '${_trim(x.toStringAsFixed(x >= 100 || u == 'B' ? 0 : 1))} $u';
    x /= 1000;
  }
  return '${_trim(x.toStringAsFixed(1))} TB';
}

String money(num v) {
  if (v != 0 && v.abs() < .01) return '<\$0.01';
  final s = v.abs().toStringAsFixed(2).split('.');
  final whole = s[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
  return '${v < 0 ? '-' : ''}\$$whole.${s[1]}';
}

String millis(num v) => v >= 1000 ? '${_trim((v / 1000).toStringAsFixed(2))} s' : '${v.round()} ms';

/// Change against the previous period, or null when there is nothing to compare with.
double? change(num now, num before) => before == 0 ? null : (now - before) / before;

/// One moment on a chart; [values] line up with the chart's series.
class Point {
  const Point(this.at, this.values);
  final DateTime at;
  final List<double> values;
  double get total => values.fold(0, (a, b) => a + b);
}

/// Time series from an API that leaves out empty buckets: gaps become zero, aligned to UTC like the API's own buckets.
List<Point> fill(
  DateTime from,
  DateTime to,
  Duration step,
  Iterable<(DateTime, List<double>)> rows, {
  required int width,
}) {
  final size = step.inMilliseconds;
  final sums = <int, List<double>>{};
  for (final (at, v) in rows) {
    final k = at.millisecondsSinceEpoch ~/ size;
    final s = sums[k] ??= List.filled(width, 0);
    for (var i = 0; i < width && i < v.length; i++) {
      s[i] += v[i];
    }
  }
  return [
    for (var k = from.millisecondsSinceEpoch ~/ size; k * size < to.millisecondsSinceEpoch; k++)
      Point(DateTime.fromMillisecondsSinceEpoch(k * size, isUtc: true), sums[k] ?? List.filled(width, 0)),
  ];
}

/// How a bucket is named: days by date, shorter buckets by local time.
String pointLabel(DateTime at, Duration step) {
  if (step.inHours >= 24) {
    // Day buckets are UTC days; converting them to local time could name the wrong date.
    return date(DateTime(at.year, at.month, at.day).millisecondsSinceEpoch);
  }
  final l = at.toLocal();
  return '${date(l.millisecondsSinceEpoch)}, ${clock(l.millisecondsSinceEpoch).substring(0, 5)}';
}

const _countries = {
  'US': 'United States',
  'GB': 'United Kingdom',
  'DE': 'Germany',
  'FR': 'France',
  'IN': 'India',
  'CA': 'Canada',
  'AU': 'Australia',
  'BR': 'Brazil',
  'JP': 'Japan',
  'CN': 'China',
  'NL': 'Netherlands',
  'ES': 'Spain',
  'IT': 'Italy',
  'SE': 'Sweden',
  'NO': 'Norway',
  'DK': 'Denmark',
  'FI': 'Finland',
  'PL': 'Poland',
  'PT': 'Portugal',
  'IE': 'Ireland',
  'CH': 'Switzerland',
  'AT': 'Austria',
  'BE': 'Belgium',
  'CZ': 'Czechia',
  'RO': 'Romania',
  'UA': 'Ukraine',
  'RU': 'Russia',
  'TR': 'Türkiye',
  'GR': 'Greece',
  'IL': 'Israel',
  'AE': 'United Arab Emirates',
  'SA': 'Saudi Arabia',
  'EG': 'Egypt',
  'NG': 'Nigeria',
  'KE': 'Kenya',
  'ET': 'Ethiopia',
  'GH': 'Ghana',
  'ZA': 'South Africa',
  'TZ': 'Tanzania',
  'UG': 'Uganda',
  'RW': 'Rwanda',
  'MA': 'Morocco',
  'PK': 'Pakistan',
  'BD': 'Bangladesh',
  'LK': 'Sri Lanka',
  'NP': 'Nepal',
  'SG': 'Singapore',
  'MY': 'Malaysia',
  'ID': 'Indonesia',
  'TH': 'Thailand',
  'VN': 'Vietnam',
  'PH': 'Philippines',
  'KR': 'South Korea',
  'TW': 'Taiwan',
  'HK': 'Hong Kong',
  'NZ': 'New Zealand',
  'MX': 'Mexico',
  'AR': 'Argentina',
  'CL': 'Chile',
  'CO': 'Colombia',
  'PE': 'Peru',
};

String country(String code) {
  if (!RegExp(r'^[A-Z]{2}$').hasMatch(code)) return code.isEmpty ? 'Unknown' : code;
  final flag = String.fromCharCodes([for (final c in code.codeUnits) 0x1F1E6 + c - 65]);
  return '$flag  ${_countries[code] ?? code}';
}

/// Plain words for the common cron shapes; anything else is shown as written.
String cronText(String s) {
  final p = s.trim().split(RegExp(r'\s+'));
  if (p.length != 5) return s;
  final [m, h, dom, mon, dow] = p;
  final n = int.tryParse(m), hr = int.tryParse(h);
  const days = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
  if (mon != '*') return s;
  final everyDay = dom == '*' && dow == '*';
  if (everyDay && h == '*') {
    if (m == '*') return 'Every minute';
    final step = RegExp(r'^\*/(\d+)$').firstMatch(m);
    if (step != null) return 'Every ${step[1]} minutes';
    if (n != null) return n == 0 ? 'Every hour' : 'Every hour at :${m.padLeft(2, '0')}';
  }
  final step = RegExp(r'^\*/(\d+)$').firstMatch(h);
  if (everyDay && step != null && n == 0) return 'Every ${step[1]} hours';
  if (n == null || hr == null) return s;
  final at = '${h.padLeft(2, '0')}:${m.padLeft(2, '0')} UTC';
  if (everyDay) return 'Every day at $at';
  final d = int.tryParse(dow);
  if (dom == '*' && d != null && d >= 0 && d <= 7) return 'Every ${days[d % 7]} at $at';
  if (dow == '*' && int.tryParse(dom) != null) return 'Day $dom of every month at $at';
  return s;
}
