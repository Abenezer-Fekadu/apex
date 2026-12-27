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

double _n(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

/// A feature that records data only once it is switched on for the project.
bool featureOn(Project p, String key) {
  final f = p.j[key];
  return f is Map &&
      (f['hasData'] == true || f['enabledAt'] != null) &&
      f['disabledAt'] == null &&
      f['canceledAt'] == null;
}

const _dims = {
  'requestPath': 'Pages',
  'referrerHostname': 'Referrers',
  'country': 'Countries',
  'deviceType': 'Devices',
  'browserName': 'Browsers',
  'osName': 'Systems',
  'utmSource': 'UTM source',
};

/// Web Analytics for one project.
class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen(this.project, {super.key});
  final Project project;
  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  Range _range = Range.week;
  bool _views = false;
  String _dim = 'requestPath';
  final _filters = <String, String>{};
  late bool _on = featureOn(widget.project, 'webAnalytics');
  int _round = 0;

  Project get p => widget.project;
  String? get _filter {
    if (_filters.isEmpty) return null;
    // Naming any filter replaces Vercel's default one, so production has to be said again.
    return [
      "environment eq 'production'",
      for (final f in _filters.entries) "${f.key} eq '${f.value.replaceAll("'", "''")}'",
    ].join(' and ');
  }

  Json _q(int back, [Object? by, int? limit]) {
    final (from, to) = _range.window(back);
    return {'projectId': p.id, 'since': iso(from), 'until': iso(to), 'filter': _filter, 'by': ?by, 'limit': ?limit};
  }

  String _key(String what) => 'analytics:${p.id}:$what:${_range.name}:${_filter ?? ''}:$_round';

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    if (!_on) {
      return Screen(
        title: 'Analytics',
        subtitle: p.name,
        body: Body(
          children: [
            Empty(
              icon: LucideIcons.chartNoAxesColumn,
              title: 'Web Analytics is off',
              text: 'It counts visitors, page views and where they come from, without cookies. After turning it on, add the @vercel/analytics package to the site and deploy. Paid plans may be billed for events.',
              action: GButton(
                'Turn on Web Analytics',
                kind: Kind.primary,
                onTap: () async {
                  final ok = await confirm(
                    context,
                    title: 'Turn on Web Analytics?',
                    text:
                        'Vercel starts recording visits to ${p.name}. Your plan decides how many events are included.',
                    button: 'Turn on',
                    done: 'Web Analytics is on',
                    run: () =>
                        session.api!.post('/web/insights/toggle', query: {'projectId': p.id}, body: {'value': true}),
                  );
                  if (ok) {
                    session.cache.invalidate('project:${p.id}');
                    if (mounted) setState(() => _on = true);
                  }
                },
              ),
            ),
          ],
        ),
      );
    }
    final metric = _views ? 'pageviews' : 'visitors';
    const needs = 'This token cannot read Web Analytics for this project.';
    return Screen(
      title: 'Analytics',
      subtitle: p.name,
      body: Body(
        onRefresh: () async => setState(() => _round++),
        children: [
          RangePicker(_range, (r) => setState(() => _range = r)),
          if (_filters.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final f in _filters.entries)
                    GButton(
                      f.key == 'country' ? country(f.value) : f.value,
                      icon: LucideIcons.x,
                      small: true,
                      onTap: () => setState(() => _filters.remove(f.key)),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Panel<List<dynamic>>(
            cacheKey: _key('count'),
            height: 92,
            needs: needs,
            load: (api) async {
              final r = await Future.wait([
                for (final b in [0, 1]) api.get('/v1/query/web-analytics/visits/count', query: _q(b)),
              ]);
              return [for (final x in r) x['data']];
            },
            builder: (_, d, _) {
              Widget stat(String label, String k, bool views) => Stat(
                label,
                _n(d[0]?[k]),
                delta: change(_n(d[0]?[k]), _n(d[1]?[k])),
                selected: _views == views,
                onTap: () => setState(() => _views = views),
              );
              return StatGrid([stat('Visitors', 'visitors', false), stat('Page views', 'pageviews', true)]);
            },
          ),
          const SizedBox(height: 10),
          Panel<List<dynamic>>(
            cacheKey: _key('time'),
            height: 270,
            needs: needs,
            load: (api) async =>
                (await api.get(
                      '/v1/query/web-analytics/visits/aggregate',
                      query: _q(0, _range.step.inHours >= 24 ? 'day' : 'hour', 1000),
                    ))['data']
                    as List,
            builder: (_, d, _) {
              final (from, to) = _range.window();
              return GCard(
                child: TimeChart(
                  key: ValueKey('$_range$_views'),
                  names: [_views ? 'Page views' : 'Visitors'],
                  step: _range.step,
                  bars: _range != Range.quarter,
                  points: fill(from, to, _range.step, [
                    for (final r in listOf(d))
                      if (DateTime.tryParse('${r['timestamp']}') case final DateTime t) (t, [_n(r[metric])]),
                  ], width: 1),
                ),
              );
            },
          ),
          const SizedBox(height: 24),
          Chips<String>(options: _dims, selected: {_dim}, onTap: (d) => setState(() => _dim = d)),
          const SizedBox(height: 12),
          Panel<List<dynamic>>(
            cacheKey: _key('by:$_dim'),
            height: 260,
            needs: needs,
            load: (api) async =>
                (await api.get('/v1/query/web-analytics/visits/aggregate', query: _q(0, _dim, 30)))['data'] as List,
            builder: (_, d, _) {
              final rows = [
                for (final r in listOf(d)) ('${r[_dim] ?? ''}', _n(r[metric])),
              ].where((r) => r.$2 > 0).toList()..sort((a, b) => b.$2.compareTo(a.$2));
              if (rows.isEmpty) {
                return GCard(
                  child: Text('Nothing recorded in the ${_range.words}.', style: sans(14, color: g.muted)),
                );
              }
              return RankList(
                rows,
                key: ValueKey('$_dim$_views'),
                first: 8,
                note: (n) => n.isEmpty
                    ? (_dim == 'referrerHostname' ? 'Direct or unknown' : 'Unknown')
                    : (_dim == 'country' ? country(n) : n),
                onTap: (n) {
                  if (n.isNotEmpty && n != 'Others') setState(() => _filters[_dim] = n);
                },
              );
            },
          ),
          const SizedBox(height: 12),
          Text('Production traffic. Tap a row to filter by it.', style: sans(12, color: g.g700)),
          const Section('Custom events'),
          Panel<List<dynamic>>(
            cacheKey: _key('events'),
            height: 120,
            needs: 'Custom events need a Pro or Enterprise plan.',
            load: (api) async =>
                (await api.get('/v1/query/web-analytics/events/aggregate', query: _q(0, 'eventName', 30)))['data']
                    as List,
            builder: (_, d, _) {
              final rows = [
                for (final r in listOf(d))
                  ('${r['eventName'] ?? 'Unnamed'}', _n(r['count'] ?? r.values.whereType<num>().firstOrNull)),
              ];
              return rows.isEmpty
                  ? GCard(
                      child: Text('No custom events in the ${_range.words}.', style: sans(14, color: g.muted)),
                    )
                  : RankList(rows);
            },
          ),
        ],
      ),
    );
  }
}
