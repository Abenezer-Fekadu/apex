import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/numbers.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/charts.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';

double? _v(Object? m, String k) => m is Map && m[k] is num ? (m[k] as num).toDouble() : null;

/// `{metric, aggregation, filter}` in the shape the metrics API takes.
Json metric(String id, String how, [String? filter]) => {'metric': 'vercel.$id', 'aggregation': how, 'filter': ?filter};

/// Runs one metrics query for a project over [range]; [back] picks an earlier window of the same length.
Future<Json> measure(
  Api api,
  String projectId,
  Range range,
  Map<String, Json> metrics, {
  int back = 0,
  bool over = false,
  String? by,
  String? orderBy,
  int limit = 20,
  String? filter = 'environment:"production"',
}) async {
  if (api.teamId == null) {
    throw const ApiException(403, 'no_team', 'Metrics are only available for teams.');
  }
  final (from, to) = range.window(back);
  final r = await api.post(
    '/v1/observability/metrics',
    body: {
      'scope': {
        'ownerId': api.teamId,
        'projectIds': [projectId],
      },
      'timeRange': {'start': iso(from), 'end': iso(to)},
      'metrics': metrics,
      'filter': ?filter,
      if (over) 'bucketSeconds': range.step.inSeconds,
      if (by != null) ...{
        'groupBy': [by],
        'rowLimit': limit,
        'orderBy': [
          {'metric': orderBy ?? metrics.keys.first, 'direction': 'desc'},
        ],
      },
    },
  );
  return Json.from(r as Map);
}

/// Totals of an ungrouped query.
Json totals(Json r) {
  final s = listOf(r['summary']);
  return s.isEmpty || s.first['values'] is! Map ? {} : Json.from(s.first['values'] as Map);
}

List<Point> pointsOf(Json r, Range range, List<String> keys) {
  final (from, to) = range.window();
  return fill(from, to, range.step, [
    for (final s in listOf(r['series']))
      if (DateTime.tryParse('${s['timestamp']}') case final DateTime t)
        (t, [for (final k in keys) _v(s['values'], k) ?? 0]),
  ], width: keys.length);
}

List<(String, Json)> rowsOf(Json r, String by) => [
  for (final s in listOf(r['summary']))
    ('${(s['dimensions'] as Map?)?[by] ?? ''}', s['values'] is Map ? Json.from(s['values'] as Map) : const {}),
];

const _plus = 'These metrics need Observability Plus, which Pro and Enterprise teams can add on vercel.com.';

class ObservabilityScreen extends StatefulWidget {
  const ObservabilityScreen(this.project, {super.key});
  final Project project;
  @override
  State<ObservabilityScreen> createState() => _ObservabilityScreenState();
}

class _ObservabilityScreenState extends State<ObservabilityScreen> {
  Range _range = Range.day;
  int _round = 0;
  String _rank = 'calls';
  Project get p => widget.project;
  String _key(String what) => 'metrics:${p.id}:$what:${_range.name}:$_round';

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return Screen(
      title: 'Observability',
      subtitle: p.name,
      actions: [
        IconBtn(
          LucideIcons.slidersHorizontal,
          label: 'All metrics',
          size: 18,
          onTap: () => push<void>(context, MetricsScreen(p)),
        ),
      ],
      body: Body(
        onRefresh: () async => setState(() => _round++),
        children: [
          RangePicker(
            _range,
            (r) => setState(() => _range = r),
            options: const [Range.hour, Range.day, Range.week, Range.month],
          ),
          const Section('Requests'),
          Panel<List<dynamic>>(
            cacheKey: _key('requests'),
            height: 280,
            needs: _plus,
            load: (api) => Future.wait([
              for (final b in [0, 1])
                measure(
                  api,
                  p.id,
                  _range,
                  {
                    'all': metric('cdn_request.count', 'count'),
                    'bad': metric('cdn_request.count', 'count', 'httpStatus >= 500'),
                    'bytes': metric('cdn_request.fdt_total_bytes', 'sum'),
                  },
                  over: b == 0,
                  back: b,
                ),
            ]),
            builder: (_, d, _) {
              final now = totals(Json.from(d[0] as Map)), old = totals(Json.from(d[1] as Map));
              final all = _v(now, 'all') ?? 0, bad = _v(now, 'bad') ?? 0;
              return Column(
                children: [
                  ChartCard(
                    title: 'Requests, ${_range.words}',
                    value: all,
                    delta: change(all, _v(old, 'all') ?? 0),
                    upIsGood: null,
                    chart: TimeChart(
                      key: ValueKey(_range),
                      names: const ['All', 'Failed (5xx)'],
                      step: _range.step,
                      bars: _range != Range.hour,
                      points: pointsOf(Json.from(d[0] as Map), _range, const ['all', 'bad']),
                    ),
                  ),
                  const SizedBox(height: 10),
                  StatGrid([
                    Stat(
                      'Error rate',
                      all == 0 ? 0 : bad / all * 100,
                      format: (v) => '${v.toStringAsFixed(v == 0 || v >= 10 ? 0 : 2)}%',
                      note: '${compact(bad)} failed',
                    ),
                    Stat(
                      'Data transfer',
                      _v(now, 'bytes'),
                      format: bytes,
                      delta: change(_v(now, 'bytes') ?? 0, _v(old, 'bytes') ?? 0),
                      upIsGood: null,
                    ),
                  ]),
                ],
              );
            },
          ),
          const Section('Functions'),
          Panel<List<dynamic>>(
            cacheKey: _key('functions'),
            height: 280,
            needs: _plus,
            load: (api) => Future.wait([
              for (final b in [0, 1])
                measure(
                  api,
                  p.id,
                  _range,
                  {
                    'p95': metric('function_invocation.function_duration_ms', 'p95'),
                    'p50': metric('function_invocation.function_duration_ms', 'p50'),
                    'calls': metric('function_invocation.count', 'count'),
                    'bad': metric('function_invocation.count', 'count', 'httpStatus >= 500'),
                    'cpu': metric('function_invocation.function_cpu_time_ms', 'p95'),
                    'mem': metric('function_invocation.peak_memory_mb', 'p95'),
                  },
                  over: b == 0,
                  back: b,
                ),
            ]),
            builder: (_, d, _) {
              final now = totals(Json.from(d[0] as Map)), old = totals(Json.from(d[1] as Map));
              return Column(
                children: [
                  ChartCard(
                    title: 'Response time, slowest 5% start here (p95)',
                    value: _v(now, 'p95') ?? 0,
                    delta: change(_v(now, 'p95') ?? 0, _v(old, 'p95') ?? 0),
                    upIsGood: false,
                    chart: TimeChart(
                      key: ValueKey(_range),
                      names: const ['p95'],
                      step: _range.step,
                      format: millis,
                      points: pointsOf(Json.from(d[0] as Map), _range, const ['p95']),
                    ),
                  ),
                  const SizedBox(height: 10),
                  StatGrid([
                    Stat(
                      'Invocations',
                      _v(now, 'calls') ?? 0,
                      delta: change(_v(now, 'calls') ?? 0, _v(old, 'calls') ?? 0),
                      upIsGood: null,
                    ),
                    Stat(
                      'Failed',
                      _v(now, 'bad') ?? 0,
                      delta: change(_v(now, 'bad') ?? 0, _v(old, 'bad') ?? 0),
                      upIsGood: false,
                    ),
                    Stat('Typical (p50)', _v(now, 'p50'), format: millis),
                    Stat('CPU time (p95)', _v(now, 'cpu'), format: millis),
                    Stat('Peak memory (p95)', _v(now, 'mem'), format: (v) => '${compact(v)} MB'),
                  ]),
                ],
              );
            },
          ),
          const Section('Routes'),
          Segments<String>(
            options: const {'calls': 'Busiest', 'bad': 'Failing', 'p95': 'Slowest'},
            value: _rank,
            onTap: (v) => setState(() => _rank = v),
          ),
          const SizedBox(height: 12),
          Panel<Map<String, dynamic>>(
            cacheKey: _key('routes:$_rank'),
            height: 260,
            needs: _plus,
            load: (api) => measure(
              api,
              p.id,
              _range,
              {
                'calls': metric('function_invocation.count', 'count'),
                'bad': metric('function_invocation.count', 'count', 'httpStatus >= 500'),
                'p95': metric('function_invocation.function_duration_ms', 'p95'),
              },
              by: 'route',
              orderBy: _rank,
            ),
            builder: (_, d, _) {
              final rows = [
                for (final (r, v) in rowsOf(d, 'route'))
                  if ((_v(v, _rank) ?? 0) > 0) (r.isEmpty ? 'Unknown' : r, _v(v, _rank)!),
              ];
              return rows.isEmpty
                  ? GCard(
                      child: Text(
                        _rank == 'bad'
                            ? 'No failing routes in the ${_range.words}.'
                            : 'No function calls in the ${_range.words}.',
                        style: sans(14, color: g.muted),
                      ),
                    )
                  : RankList(
                      rows,
                      key: ValueKey(_rank),
                      format: _rank == 'p95' ? millis : compact,
                      bad: _rank == 'bad',
                    );
            },
          ),
          const SizedBox(height: 20),
          GList(
            children: [
              NavRow(
                LucideIcons.chartSpline,
                'All metrics',
                subtitle: 'Caching, images, external APIs, middleware and more',
                onTap: () => push<void>(context, MetricsScreen(p)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Core Web Vitals from real visitors.
class SpeedScreen extends StatefulWidget {
  const SpeedScreen(this.project, {super.key});
  final Project project;
  @override
  State<SpeedScreen> createState() => _SpeedScreenState();
}

const _vitals = [
  ('lcp_ms', 'Largest Contentful Paint', 'Main content is visible', 2500.0, 4000.0),
  ('inp_ms', 'Interaction to Next Paint', 'Page reacts to a tap or key', 200.0, 500.0),
  ('cls', 'Cumulative Layout Shift', 'How much the page jumps around', .1, .25),
  ('fcp_ms', 'First Contentful Paint', 'First text or image appears', 1800.0, 3000.0),
  ('ttfb_ms', 'Time to First Byte', 'Server starts answering', 800.0, 1800.0),
];

class _SpeedScreenState extends State<SpeedScreen> {
  Range _range = Range.week;
  String _pick = 'lcp_ms';
  int _round = 0;
  Project get p => widget.project;
  static String _fmt(String id, num v) => id == 'cls' ? v.toStringAsFixed(v < .1 ? 3 : 2) : millis(v);

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final on = p.j['speedInsights'] is Map && (p.j['speedInsights'] as Map)['disabledAt'] == null;
    final now = _vitals.firstWhere((v) => v.$1 == _pick);
    return Screen(
      title: 'Speed Insights',
      subtitle: p.name,
      body: Body(
        onRefresh: () async => setState(() => _round++),
        children: [
          if (!on)
            Empty(
              icon: LucideIcons.gauge,
              title: 'Speed Insights is off',
              text: 'It measures how fast your site feels to real visitors. After turning it on, add the @vercel/speed-insights package and deploy. Extra projects are billed on paid plans.',
              action: GButton(
                'Turn on Speed Insights',
                kind: Kind.primary,
                onTap: () async {
                  final ok = await confirm(
                    context,
                    title: 'Turn on Speed Insights?',
                    text: 'Vercel starts measuring ${p.name}. On paid plans this can add a monthly fee per project.',
                    button: 'Turn on',
                    done: 'Speed Insights is on',
                    run: () =>
                        session.api!.post('/speed-insights/toggle', query: {'projectId': p.id}, body: {'value': true}),
                  );
                  if (ok) {
                    session.cache.invalidate('project:${p.id}');
                    if (context.mounted) Navigator.pop(context);
                  }
                },
              ),
            )
          else ...[
            RangePicker(_range, (r) => setState(() => _range = r)),
            const SizedBox(height: 12),
            Panel<Map<String, dynamic>>(
              cacheKey: 'speed:${p.id}:${_range.name}:$_round',
              height: 420,
              needs: 'This token or plan cannot read Speed Insights data.',
              load: (api) => measure(api, p.id, _range, {
                for (final v in _vitals) v.$1: metric('speed_insights.${v.$1}', 'p75'),
              }, over: true),
              builder: (_, d, _) {
                final t = totals(d);
                return Column(
                  children: [
                    GList(
                      children: [
                        for (final (id, name, about, good, poor) in _vitals)
                          Vital(name, about, _v(t, id), good: good, poor: poor, format: (v) => _fmt(id, v)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Three out of four production visits were at least this fast (p75).',
                        style: sans(12, color: g.g700),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Chips<String>(
                      options: {for (final v in _vitals) v.$1: v.$1.split('_').first.toUpperCase()},
                      selected: {_pick},
                      onTap: (v) => setState(() => _pick = v),
                    ),
                    const SizedBox(height: 12),
                    ChartCard(
                      title: now.$2,
                      valueText: _v(t, _pick) == null ? 'No data' : _fmt(_pick, _v(t, _pick)!),
                      chart: TimeChart(
                        key: ValueKey('$_pick$_range'),
                        names: [now.$2],
                        step: _range.step,
                        format: (v) => _fmt(_pick, v),
                        // A day without visits has no speed; drawing it as zero would look like a perfect one.
                        points: [
                          for (final x in pointsOf(d, _range, [_pick]))
                            if (x.total > 0 || _pick == 'cls') x,
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
            const Section('Slowest routes'),
            Panel<Map<String, dynamic>>(
              cacheKey: 'speed:${p.id}:routes:$_pick:${_range.name}:$_round',
              height: 200,
              needs: 'This token or plan cannot read Speed Insights data.',
              load: (api) =>
                  measure(api, p.id, _range, {'v': metric('speed_insights.$_pick', 'p75')}, by: 'route', limit: 15),
              builder: (_, d, _) {
                final rows = [for (final (r, v) in rowsOf(d, 'route')) (r.isEmpty ? 'Unknown' : r, _v(v, 'v') ?? 0)];
                return rows.isEmpty
                    ? GCard(
                        child: Text('No visits measured yet.', style: sans(14, color: g.muted)),
                      )
                    : RankList(rows, key: ValueKey(_pick), format: (v) => _fmt(_pick, v));
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Every system metric the team has, straight from Vercel's catalogue.
class MetricsScreen extends StatefulWidget {
  const MetricsScreen(this.project, {super.key});
  final Project project;
  @override
  State<MetricsScreen> createState() => _MetricsScreenState();
}

class _MetricsScreenState extends State<MetricsScreen> {
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static String _group(String id) => id.split('.').length > 1 ? id.split('.')[1] : id;

  @override
  Widget build(BuildContext context) => Screen(
    title: 'All metrics',
    subtitle: widget.project.name,
    body: Body(
      children: [
        GInput(
          controller: _search,
          icon: LucideIcons.search,
          hint: 'Search metrics…',
          onChanged: (_) => setState(() {}),
        ),
        Panel<List<dynamic>>(
          cacheKey: 'metrics:catalogue',
          height: 420,
          needs: _plus,
          load: (api) async {
            final all = <dynamic>[];
            Object? cursor;
            do {
              final r = await api.get(
                '/v1/observability/metrics/schema',
                query: {'kind': 'system', 'limit': 100, 'cursor': cursor},
              );
              all.addAll(r['metrics'] as List);
              cursor = r['pagination']?['hasMore'] == true ? r['pagination']['nextCursor'] : null;
            } while (cursor != null && all.length < 1000);
            return all;
          },
          builder: (context, d, _) {
            final term = _search.text.toLowerCase();
            final groups = <String, List<Json>>{};
            for (final m in listOf(d)) {
              if ('${m['id']} ${m['description']}'.toLowerCase().contains(term)) {
                (groups[_group('${m['id']}')] ??= []).add(m);
              }
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (groups.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 20),
                    child: Text('No metrics match.', style: sans(14, color: context.g.muted)),
                  ),
                for (final e in groups.entries) ...[
                  Section(stateLabel(e.key.replaceAll('_', ' ').toUpperCase())),
                  GList(
                    children: [
                      for (final m in e.value)
                        NavRow(
                          LucideIcons.chartLine,
                          '${m['id']}'.split('.').skip(2).join('.').replaceAll('_', ' '),
                          subtitle: '${m['description']}',
                          onTap: () => push<void>(context, MetricScreen(widget.project, m)),
                        ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ],
    ),
  );
}

class MetricScreen extends StatefulWidget {
  const MetricScreen(this.project, this.info, {super.key});
  final Project project;
  final Json info;
  @override
  State<MetricScreen> createState() => _MetricScreenState();
}

class _MetricScreenState extends State<MetricScreen> {
  late final _hows = [for (final a in widget.info['aggregations'] as List) '$a']
    ..removeWhere((a) => const {'unique', 'singleton'}.contains(a));
  late final _dims = [for (final a in widget.info['dimensions'] as List) '$a'];
  late String _how = const ['count', 'sum', 'p75', 'avg'].firstWhere(_hows.contains, orElse: () => _hows.first);
  late String? _by =
      const ['route', 'requestPath', 'environment', 'country'].where(_dims.contains).firstOrNull ?? _dims.firstOrNull;
  Range _range = Range.day;
  int _round = 0;

  String _fmt(num v) => switch ('${widget.info['unit']}'.toLowerCase()) {
    'bytes' || 'byte' || 'by' => bytes(v),
    'ms' || 'milliseconds' || 'millisecond' => millis(v),
    'percent' || '%' => '${compact(v)}%',
    'megabytes' || 'mb' => '${compact(v)} MB',
    _ => compact(v),
  };

  @override
  Widget build(BuildContext context) {
    final id = '${widget.info['id']}', p = widget.project, m = {'metric': id, 'aggregation': _how};
    final key = 'metric:${p.id}:$id:$_how:${_range.name}:$_round';
    return Screen(
      title: id.split('.').skip(2).join('.').replaceAll('_', ' '),
      subtitle: '${p.name}  ·  $id',
      body: Body(
        onRefresh: () async => setState(() => _round++),
        children: [
          Text('${widget.info['description']}', style: sans(14, color: context.g.muted)),
          const SizedBox(height: 14),
          RangePicker(
            _range,
            (r) => setState(() => _range = r),
            options: const [Range.hour, Range.day, Range.week, Range.month],
          ),
          if (_hows.length > 1) ...[
            const SizedBox(height: 10),
            Chips<String>(
              options: {for (final h in _hows) h: h},
              selected: {_how},
              onTap: (h) => setState(() => _how = h),
            ),
          ],
          const SizedBox(height: 12),
          Panel<Map<String, dynamic>>(
            cacheKey: key,
            height: 280,
            needs: _plus,
            load: (api) => measure(api, p.id, _range, {'v': m}, over: true, filter: null),
            builder: (_, d, _) => ChartCard(
              title: '$_how, ${_range.words}, all environments',
              value: _v(totals(d), 'v') ?? 0,
              chart: TimeChart(
                key: ValueKey('$_how$_range'),
                names: [_how],
                step: _range.step,
                format: _fmt,
                bars: const {'count', 'sum'}.contains(_how),
                points: pointsOf(d, _range, const ['v']),
              ),
            ),
          ),
          if (_by != null) ...[
            const SizedBox(height: 20),
            SelectField(
              label: 'Grouped by',
              value: _by!,
              onTap: () async {
                final v = await pick(context, 'Group by', {for (final d in _dims) d: d}, selected: _by);
                if (v != null && mounted) setState(() => _by = v);
              },
            ),
            const SizedBox(height: 12),
            Panel<Map<String, dynamic>>(
              cacheKey: '$key:$_by',
              needs: _plus,
              load: (api) => measure(api, p.id, _range, {'v': m}, by: _by, filter: null),
              builder: (context, d, _) {
                final rows = [for (final (r, v) in rowsOf(d, _by!)) (r.isEmpty ? '(none)' : r, _v(v, 'v') ?? 0)];
                return rows.isEmpty
                    ? GCard(
                        child: Text('No data in the ${_range.words}.', style: sans(14, color: context.g.muted)),
                      )
                    : RankList(rows, key: ValueKey('$_by$_how'), format: _fmt);
              },
            ),
          ],
        ],
      ),
    );
  }
}
