import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';

class LogLine {
  LogLine(this.id, this.at, this.text, this.level);
  final String id, text, level;
  final num at;
  bool get isError => level == 'error';
  bool get isWarning => level == 'warning';

  /// Build events arrive either flat or wrapped in `payload`, depending on type.
  static LogLine? fromBuild(Json e) {
    final p = e['payload'] is Map ? Json.from(e['payload'] as Map) : e;
    final type = '${e['type'] ?? p['type'] ?? ''}';
    if (!const {'stdout', 'stderr', 'command', 'fatal', 'exit'}.contains(type)) return null;
    final text = stripAnsi('${p['text'] ?? e['text'] ?? ''}').trimRight();
    if (text.isEmpty) return null;
    final at = (p['date'] ?? p['created'] ?? e['date'] ?? e['created'] ?? 0) as num;
    final level = '${e['level'] ?? p['level'] ?? (type == 'fatal' ? 'error' : '')}';
    return LogLine('${p['id'] ?? p['serial'] ?? '$at$text'}', at, text, level);
  }
}

/// Loads the whole build log, then follows it while the build runs.
class BuildLogs extends StatefulWidget {
  const BuildLogs({super.key, required this.id, required this.active});
  final String id;
  final bool active;
  @override
  State<BuildLogs> createState() => _BuildLogsState();
}

class _BuildLogsState extends State<BuildLogs> {
  final _api = session.api!;
  final _lines = <LogLine>[];
  final _seen = <String>{};
  Object? _error;
  bool _loaded = false, _errorsOnly = false, _busy = false, _all = false;
  Timer? _timer;
  static const _tail = 120;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(BuildLogs old) {
    super.didUpdateWidget(old);
    // One last read when the build ends, to catch the closing lines.
    if (old.active && !widget.active) _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _timer?.cancel();
    if (_busy) {
      _timer = Timer(const Duration(seconds: 1), _load);
      return;
    }
    _busy = true;
    try {
      final r = await _api.get(
        '/v3/deployments/${widget.id}/events',
        query: {
          'builds': 1,
          'direction': 'forward',
          'limit': -1,
          // Overlap a little; duplicates are dropped by id.
          if (_lines.isNotEmpty) 'since': (_lines.last.at - 2000).toInt(),
        },
      );
      if (!mounted) return;
      for (final e in listOf(r)) {
        final l = LogLine.fromBuild(e);
        if (l != null && _seen.add(l.id)) _lines.add(l);
      }
      _error = null;
    } catch (e) {
      if (!mounted) return;
      _error = e;
    }
    _busy = false;
    setState(() => _loaded = true);
    if (widget.active && mounted) _timer = Timer(const Duration(seconds: 3), _load);
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    if (!_loaded) return const Skeleton(height: 180, radius: 8);
    final errors = _lines.where((l) => l.isError).length;
    final match = _errorsOnly ? _lines.where((l) => l.isError || l.isWarning).toList() : _lines;
    final hidden = _all || match.length <= _tail ? 0 : match.length - _tail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ErrorNote(_error!, onRetry: _load),
          ),
        if (_lines.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${_lines.length} lines${errors > 0 ? '  ·  $errors error${errors == 1 ? '' : 's'}' : ''}',
                    style: sans(13, color: errors > 0 ? g.red : g.muted),
                  ),
                ),
                GButton(
                  _errorsOnly ? 'Show all' : 'Only problems',
                  small: true,
                  onTap: () => setState(() => _errorsOnly = !_errorsOnly),
                ),
                const SizedBox(width: 8),
                GButton(
                  'Copy',
                  small: true,
                  onTap: () => copy(context, match.map((l) => l.text).join('\n'), 'Logs copied'),
                ),
              ],
            ),
          ),
        GCard(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: match.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    _error != null
                        ? 'Logs could not be loaded.'
                        : _errorsOnly
                        ? 'No warnings or errors.'
                        : widget.active
                        ? 'Waiting for the build to start…'
                        : 'This deployment has no build logs.',
                    style: sans(14, color: g.muted),
                  ),
                )
              : SelectionArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (hidden > 0)
                        Press(
                          onTap: () => setState(() => _all = true),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                            child: Text(
                              'Show $hidden earlier lines',
                              style: sans(13, w: FontWeight.w500, color: g.blue),
                            ),
                          ),
                        ),
                      for (final l in match.skip(hidden)) LogText(l),
                      if (widget.active)
                        const Padding(padding: EdgeInsets.fromLTRB(12, 8, 12, 4), child: Spinner(size: 14)),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class LogText extends StatelessWidget {
  const LogText(this.l, {super.key});
  final LogLine l;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final c = l.isError ? g.red : (l.isWarning ? g.amber : null);
    return Container(
      width: double.infinity,
      color: c?.withValues(alpha: .1),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 1.5),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '${clock(l.at)}  ',
              style: mono(11.5, color: g.g700),
            ),
            TextSpan(
              text: l.text,
              style: mono(11.5, color: c ?? g.fg),
            ),
          ],
        ),
      ),
    );
  }
}

class RuntimeLogsScreen extends StatelessWidget {
  const RuntimeLogsScreen({super.key, required this.projectId, required this.deployment});
  final String projectId;
  final Deployment deployment;
  @override
  Widget build(BuildContext context) => Screen(
    title: 'Runtime logs',
    subtitle: deployment.url,
    body: RuntimeLogs(projectId: projectId, deploymentId: deployment.id),
  );
}

/// Live request and function logs for one deployment.
class RuntimeLogs extends StatefulWidget {
  const RuntimeLogs({super.key, required this.projectId, required this.deploymentId});
  final String projectId, deploymentId;
  @override
  State<RuntimeLogs> createState() => _RuntimeLogsState();
}

class _RuntimeLogsState extends State<RuntimeLogs> with WidgetsBindingObserver {
  final _api = session.api!;
  final _rows = <Json>[];
  final _seen = <String>{};
  final _search = TextEditingController();
  StreamSubscription<Json>? _sub;
  Object? _error;
  bool _live = false, _problems = false;

  /// Lines are buffered and painted a few times a second, however fast they arrive.
  Timer? _paint;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _paint?.cancel();
    _sub?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused && _live) _stop();
  }

  void _start() {
    _sub?.cancel();
    setState(() {
      _live = true;
      _error = null;
    });
    _sub = _api
        .stream('/v1/projects/${widget.projectId}/deployments/${widget.deploymentId}/runtime-logs')
        .listen(
          (r) {
            if (r['source'] == 'delimiter' || !_seen.add('${r['rowId']}')) return;
            _rows.insert(0, r);
            if (_rows.length > 1000) _seen.remove('${_rows.removeLast()['rowId']}');
            _paint ??= Timer(const Duration(milliseconds: 150), () {
              _paint = null;
              if (mounted) setState(() {});
            });
          },
          onError: (Object e) {
            if (mounted) {
              setState(() {
                _error = e;
                _live = false;
              });
            }
          },
          onDone: () {
            if (mounted) setState(() => _live = false);
          },
        );
  }

  void _stop() {
    _sub?.cancel();
    if (mounted) setState(() => _live = false);
  }

  static bool _bad(Json r) =>
      const {'error', 'warning', 'fatal'}.contains(r['level']) || ((r['responseStatusCode'] as num?) ?? 0) >= 500;

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final term = _search.text.toLowerCase();
    final rows = _rows
        .where((r) => !_problems || _bad(r))
        .where((r) => term.isEmpty || '${r['requestPath']} ${r['message']}'.toLowerCase().contains(term))
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(gutter, 16, gutter, 12),
          child: Column(
            children: [
              GInput(
                controller: _search,
                icon: LucideIcons.search,
                hint: 'Filter by path or message',
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        StatusDot(_live ? 'READY' : 'CANCELED'),
                        const SizedBox(width: 8),
                        Text(_live ? 'Live' : 'Paused', style: sans(13, color: g.muted)),
                      ],
                    ),
                  ),
                  GButton(
                    _problems ? 'Show all' : 'Only problems',
                    small: true,
                    onTap: () => setState(() => _problems = !_problems),
                  ),
                  const SizedBox(width: 8),
                  GButton(
                    _live ? 'Pause' : 'Resume',
                    small: true,
                    icon: _live ? LucideIcons.pause : LucideIcons.play,
                    onTap: _live ? _stop : _start,
                  ),
                ],
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: ErrorNote(_error!, onRetry: _start),
                ),
            ],
          ),
        ),
        const Hairline(),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      _rows.isEmpty
                          ? (_live ? 'Listening. New requests to this deployment show up here.' : 'No logs received.')
                          : 'Nothing matches this filter.',
                      textAlign: TextAlign.center,
                      style: sans(14, color: g.muted),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const Hairline(),
                  itemBuilder: (c, i) => _RuntimeRow(rows[i], bad: _bad(rows[i])),
                ),
        ),
      ],
    );
  }
}

class _RuntimeRow extends StatelessWidget {
  const _RuntimeRow(this.r, {required this.bad});
  final Json r;
  final bool bad;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final code = (r['responseStatusCode'] as num?)?.toInt() ?? 0;
    final msg = stripAnsi('${r['message'] ?? ''}').trim();
    return Press(
      onTap: () => sheet<void>(
        context,
        '${r['requestMethod']} ${r['requestPath']}',
        (c) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KV('Time', Text(clock(r['timestampInMs'] as num? ?? 0, millis: true))),
            if (code > 0) KV('Status', Text('$code')),
            KV('Host', Text('${r['domain']}')),
            KV('Source', Text('${r['source']}')),
            KV('Level', Text('${r['level']}')),
            if (msg.isNotEmpty) ...[
              const SizedBox(height: 12),
              SelectableText(msg, style: mono(12, color: bad ? g.red : g.fg)),
              const SizedBox(height: 16),
              GButton('Copy message', icon: LucideIcons.copy, expand: true, onTap: () => copy(c, msg)),
            ],
          ],
        ),
      ),
      child: Container(
        color: bad ? g.red.withValues(alpha: .07) : null,
        padding: const EdgeInsets.symmetric(horizontal: gutter, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(clock(r['timestampInMs'] as num? ?? 0), style: mono(12, color: g.g700)),
                const SizedBox(width: 10),
                Text(
                  code > 0 ? '$code' : '···',
                  style: mono(12, w: FontWeight.w600, color: code >= 500 ? g.red : (code >= 400 ? g.amber : g.green)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${r['requestMethod']} ${r['requestPath']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: mono(12, color: g.fg),
                  ),
                ),
              ],
            ),
            if (msg.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  msg,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: mono(12, color: bad ? g.red : g.muted),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
