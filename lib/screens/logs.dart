import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/motion.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';

class LogLine {
  LogLine(this.id, this.at, this.text, this.level);
  final String id, text, level;
  final num at;
  bool get isError => level == 'error';
  bool get isWarning => level == 'warning';
  static String kind(LogLine l) => l.isError ? 'error' : (l.isWarning ? 'warning' : '');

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
  const BuildLogs({super.key, required this.id, required this.active, this.full = false, this.title});
  final String id;
  final bool active, full;
  final String? title;
  @override
  State<BuildLogs> createState() => _BuildLogsState();
}

class _BuildLogsState extends State<BuildLogs> {
  final _api = session.api!;
  final _lines = <LogLine>[];
  final _seen = <String>{};
  Object? _error;
  bool _loaded = false, _busy = false, _wrap = false;
  String _level = '';
  Timer? _timer;
  final _search = TextEditingController(), _scroll = ScrollController();

  /// Numbers of lines opened to their full length.
  final _open = <int>{};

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
    _search.dispose();
    _scroll.dispose();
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

  int _count(String k) => _lines.where((l) => LogLine.kind(l) == k).length;

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Skeleton(height: 180, radius: 14);
    return widget.full ? _viewer(context) : _preview(context);
  }

  String get _nothing => _error != null
      ? 'Logs could not be loaded.'
      : widget.active
      ? 'Waiting for the build to start…'
      : 'This deployment has no build logs.';

  /// The last lines (or the first error), which open the full viewer.
  Widget _preview(BuildContext context) {
    final g = context.g, errors = _count('error');
    final first = errors == 0 ? -1 : _lines.indexWhere((l) => l.isError);
    final from = first < 0 ? _lines.length - 9 : first - 2;
    return Column(
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ErrorNote(_error!, onRetry: _load),
          ),
        GCard(
          padding: EdgeInsets.zero,
          onTap: _lines.isEmpty
              ? null
              : () => push<void>(context, BuildLogsScreen(id: widget.id, active: widget.active, title: widget.title)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
                child: Row(
                  children: [
                    if (widget.active) ...[const Spinner(size: 14), const SizedBox(width: 8)],
                    Expanded(
                      child: Text(
                        _lines.isEmpty
                            ? _nothing
                            : '${_lines.length} lines${errors > 0 ? '  ·  $errors error${errors == 1 ? '' : 's'}' : ''}',
                        style: sans(13, color: errors > 0 ? g.red : g.muted),
                      ),
                    ),
                    if (_lines.isNotEmpty) Icon(LucideIcons.maximize2, size: 15, color: g.muted),
                  ],
                ),
              ),
              if (_lines.isNotEmpty) ...[
                const Hairline(),
                Container(
                  color: g.bg2,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    children: [for (final l in _lines.skip(from < 0 ? 0 : from).take(9)) LogText(l, wrap: false)],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _viewer(BuildContext context) {
    final g = context.g;
    final term = _search.text.toLowerCase();
    final match = [
      for (final (i, l) in _lines.indexed)
        if ((_level.isEmpty || LogLine.kind(l) == _level) && (term.isEmpty || l.text.toLowerCase().contains(term)))
          (i + 1, l),
    ];
    final counts = {
      for (final k in const ['error', 'warning']) k: _count(k),
    };
    return Column(
      children: [
        LogToolbar(
          search: _search,
          hint: 'Search ${_lines.length} lines…',
          onChanged: () => setState(() {}),
          levels: {'': 'All', 'error': 'Errors ${counts['error']}', 'warning': 'Warnings ${counts['warning']}'},
          level: _level,
          onLevel: (v) => setState(() => _level = v),
          wrap: _wrap,
          onWrap: () => setState(() => _wrap = !_wrap),
          onShare: match.isEmpty
              ? null
              : () => shareLogs(context, match.map((m) => '${clock(m.$2.at)}  ${m.$2.text}').join('\n')),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(gutter),
            child: ErrorNote(_error!, onRetry: _load),
          ),
        Expanded(
          child: match.isEmpty
              ? Center(
                  child: Text(_lines.isEmpty ? _nothing : 'No lines match.', style: sans(14, color: g.muted)),
                )
              : Stack(
                  children: [
                    Scrollbar(
                      controller: _scroll,
                      interactive: true,
                      child: ListView.builder(
                        controller: _scroll,
                        padding: EdgeInsets.only(top: 8, bottom: 90 + MediaQuery.paddingOf(context).bottom),
                        itemCount: match.length,
                        itemBuilder: (_, i) => LogText(
                          match[i].$2,
                          number: match[i].$1,
                          term: term,
                          wrap: _wrap || _open.contains(match[i].$1),
                          onTap: () => setState(() {
                            if (!_open.remove(match[i].$1)) _open.add(match[i].$1);
                          }),
                          onLongPress: () => copy(context, match[i].$2.text, 'Line copied'),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 16,
                      bottom: 16 + MediaQuery.paddingOf(context).bottom,
                      child: Column(
                        children: [
                          _Jump(LucideIcons.arrowUp, 'Go to the start', () => _to(0)),
                          const SizedBox(height: 8),
                          _Jump(LucideIcons.arrowDown, 'Go to the end', () => _to(double.infinity)),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  /// Rows vary in height, so the end is found by jumping twice as the list learns its length.
  void _to(double where) {
    if (!_scroll.hasClients) return;
    if (where == 0) {
      _scroll.jumpTo(0);
      return;
    }
    _scroll.jumpTo(_scroll.position.maxScrollExtent);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }
}

class _Jump extends StatelessWidget {
  const _Jump(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return Press(
      onTap: onTap,
      label: label,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: g.bg1,
          shape: BoxShape.circle,
          border: Border.all(color: g.border),
        ),
        child: Icon(icon, size: 18, color: g.fg),
      ),
    );
  }
}

Future<void> shareLogs(BuildContext context, String text) => menu(context, 'These log lines', [
  MenuAction(LucideIcons.copy, 'Copy', () => copy(context, text, 'Logs copied')),
  MenuAction(LucideIcons.share2, 'Share as a text file', () {
    SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(utf8.encode(text), mimeType: 'text/plain')],
        fileNameOverrides: const ['vercel-logs.txt'],
      ),
    );
  }),
]);

/// Search, level filter, wrapping and export, shared by both log viewers.
class LogToolbar extends StatelessWidget {
  const LogToolbar({
    super.key,
    required this.search,
    required this.hint,
    required this.onChanged,
    required this.levels,
    required this.level,
    required this.onLevel,
    this.wrap,
    this.onWrap,
    this.onShare,
    this.extra,
  });
  final TextEditingController search;
  final String hint, level;
  final VoidCallback onChanged;
  final Map<String, String> levels;
  final ValueChanged<String> onLevel;
  final bool? wrap;
  final VoidCallback? onWrap, onShare;
  final Widget? extra;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return Container(
      padding: const EdgeInsets.fromLTRB(gutter, 12, gutter, 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: g.border)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: GInput(controller: search, icon: LucideIcons.search, hint: hint, onChanged: (_) => onChanged()),
              ),
              if (onWrap != null)
                IconBtn(
                  LucideIcons.wrapText,
                  label: wrap! ? 'Keep lines on one row' : 'Wrap long lines',
                  size: 19,
                  color: wrap! ? g.blue : g.muted,
                  onTap: onWrap,
                ),
              ?extra,
              IconBtn(LucideIcons.share, label: 'Copy or share', size: 19, color: g.muted, onTap: onShare),
            ],
          ),
          const SizedBox(height: 10),
          Segments<String>(options: levels, value: level, onTap: onLevel),
        ],
      ),
    );
  }
}

class BuildLogsScreen extends StatelessWidget {
  const BuildLogsScreen({super.key, required this.id, required this.active, this.title});
  final String id;
  final bool active;
  final String? title;
  @override
  Widget build(BuildContext context) => Screen(
    title: 'Build logs',
    subtitle: title,
    // Follows the deployment, so the log stops polling when the build ends.
    body: Watch<Query<Json>>(
      create: () {
        final api = session.api!;
        return Query<Json>(
          session.cache,
          'deployment:$id',
          () async => await api.get('/v13/deployments/$id', query: {'withGitRepoInfo': 'true'}) as Json,
          poll: (d) => Deployment(d).active ? const Duration(seconds: 4) : null,
        );
      },
      builder: (_, q) =>
          BuildLogs(id: id, active: q.data == null ? active : Deployment(q.data!).active, full: true, title: title),
    ),
  );
}

class LogText extends StatelessWidget {
  const LogText(this.l, {super.key, this.number, this.term = '', this.wrap = true, this.onTap, this.onLongPress});
  final LogLine l;
  final int? number;
  final String term;
  final bool wrap;
  final VoidCallback? onTap, onLongPress;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final c = l.isError ? g.red : (l.isWarning ? g.amber : null);
    final quiet = mono(11.5, color: g.g700);
    final row = Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: c?.withValues(alpha: .09),
        border: Border(left: BorderSide(width: 2, color: c ?? Colors.transparent)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 2, 12, 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (number != null)
            SizedBox(
              width: 36,
              child: Text('$number', style: quiet.copyWith(color: g.g500)),
            ),
          Text('${clock(l.at)}  ', style: quiet),
          Expanded(
            child: Text.rich(
              TextSpan(children: marked(l.text, term, g)),
              maxLines: wrap ? null : 1,
              overflow: wrap ? TextOverflow.clip : TextOverflow.ellipsis,
              style: mono(11.5, color: c ?? g.fg),
            ),
          ),
        ],
      ),
    );
    return onTap == null
        ? row
        : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, onLongPress: onLongPress, child: row);
  }
}

/// [text] with each occurrence of [term] highlighted.
List<TextSpan> marked(String text, String term, Geist g) {
  if (term.isEmpty) return [TextSpan(text: text)];
  final low = text.toLowerCase(), out = <TextSpan>[];
  // Some letters change length in lower case; then positions would not line up.
  if (low.length != text.length) return [TextSpan(text: text)];
  var at = 0;
  for (var i = low.indexOf(term); i >= 0; i = low.indexOf(term, at)) {
    if (i > at) out.add(TextSpan(text: text.substring(at, i)));
    at = i + term.length;
    out.add(
      TextSpan(
        text: text.substring(i, at),
        style: TextStyle(backgroundColor: g.amber.withValues(alpha: .35), color: g.fg),
      ),
    );
  }
  out.add(TextSpan(text: text.substring(at)));
  return out;
}

class RuntimeLogsScreen extends StatelessWidget {
  const RuntimeLogsScreen({super.key, required this.projectId, required this.deployment});
  final String projectId;
  final Deployment deployment;
  @override
  Widget build(BuildContext context) => Screen(
    title: 'Runtime logs',
    subtitle: deployment.url,
    below: const SizedBox(),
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
  bool _live = false;
  String _show = '';
  final _open = <String>{};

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
        .where(
          (r) => switch (_show) {
            'bad' => _bad(r),
            'log' => '${r['message'] ?? ''}'.trim().isNotEmpty,
            _ => true,
          },
        )
        .where((r) => term.isEmpty || '${r['requestPath']} ${r['message']} ${r['domain']}'.toLowerCase().contains(term))
        .toList();
    return Column(
      children: [
        LogToolbar(
          search: _search,
          hint: 'Filter by path or message',
          onChanged: () => setState(() {}),
          levels: {'': 'All ${_rows.length}', 'bad': 'Problems ${_rows.where(_bad).length}', 'log': 'With output'},
          level: _show,
          onLevel: (v) => setState(() => _show = v),
          extra: IconBtn(
            _live ? LucideIcons.pause : LucideIcons.play,
            label: _live ? 'Pause' : 'Resume',
            size: 19,
            onTap: _live ? _stop : _start,
          ),
          onShare: rows.isEmpty ? null : () => shareLogs(context, rows.reversed.map(_plain).join('\n')),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(gutter, 12, gutter, 0),
            child: ErrorNote(_error!, onRetry: _start),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(gutter, 10, gutter, 10),
          child: Row(
            children: [
              StatusDot(_live ? 'READY' : 'CANCELED'),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _live ? 'Live. Newest first, tap a row to open it' : 'Paused',
                  style: sans(12, color: g.muted),
                ),
              ),
              if (_rows.isNotEmpty)
                Press(
                  onTap: () => setState(() {
                    _rows.clear();
                    _open.clear();
                  }),
                  child: Text(
                    'Clear',
                    style: sans(13, w: FontWeight.w500, color: g.muted),
                  ),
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
                          ? (_live
                                ? 'Listening. New requests to this deployment show up here.\nEarlier logs are not part of Vercel’s public API.'
                                : 'No logs received.')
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
                  itemBuilder: (c, i) {
                    final id = '${rows[i]['rowId']}';
                    return _RuntimeRow(
                      key: ValueKey(id),
                      rows[i],
                      bad: _bad(rows[i]),
                      term: term,
                      open: _open.contains(id),
                      onTap: () => setState(() {
                        if (!_open.remove(id)) _open.add(id);
                      }),
                    );
                  },
                ),
        ),
      ],
    );
  }

  static String _plain(Json r) =>
      '${clock(r['timestampInMs'] as num? ?? 0, millis: true)} ${r['responseStatusCode'] ?? ''} ${r['requestMethod']} ${r['requestPath']} ${stripAnsi('${r['message'] ?? ''}').trim()}';
}

class _RuntimeRow extends StatelessWidget {
  const _RuntimeRow(this.r, {super.key, required this.bad, required this.open, required this.onTap, this.term = ''});
  final Json r;
  final bool bad, open;
  final VoidCallback onTap;
  final String term;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final code = (r['responseStatusCode'] as num?)?.toInt() ?? 0;
    final msg = stripAnsi('${r['message'] ?? ''}').trim();
    return Container(
      color: bad ? g.red.withValues(alpha: .07) : (open ? g.g100 : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(gutter, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(clock(r['timestampInMs'] as num? ?? 0), style: mono(12, color: g.g700)),
                      const SizedBox(width: 10),
                      Text(
                        code > 0 ? '$code' : '···',
                        style: mono(
                          12,
                          w: FontWeight.w600,
                          color: code >= 500 ? g.red : (code >= 400 ? g.amber : g.green),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text.rich(
                          TextSpan(children: marked('${r['requestMethod']} ${r['requestPath']}', term, g)),
                          maxLines: open ? null : 1,
                          overflow: open ? TextOverflow.clip : TextOverflow.ellipsis,
                          style: mono(12, color: g.fg),
                        ),
                      ),
                      const SizedBox(width: 6),
                      AnimatedRotation(
                        turns: open ? .5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: Icon(LucideIcons.chevronDown, size: 15, color: g.g700),
                      ),
                    ],
                  ),
                  if (msg.isNotEmpty && !open)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text.rich(
                        TextSpan(children: marked(msg, term, g)),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: mono(12, color: bad ? g.red : g.muted),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expand(
            open: open,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(gutter, 0, gutter, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (msg.isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: g.bg2,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: g.border),
                      ),
                      child: SelectableText(msg, style: mono(12, color: bad ? g.red : g.fg)),
                    ),
                  if (r['messageTruncated'] == true)
                    Text('Vercel shortened this message.', style: sans(12, color: g.amber)),
                  KV('Host', Text('${r['domain']}')),
                  KV('Source', Text(stateLabel('${r['source']}'.replaceAll('-', ' ').toUpperCase()))),
                  KV('Level', Text('${r['level']}')),
                  KV('Time', Text(clock(r['timestampInMs'] as num? ?? 0, millis: true))),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      GButton(
                        'Copy',
                        small: true,
                        icon: LucideIcons.copy,
                        onTap: () => copy(context, _RuntimeLogsState._plain(r)),
                      ),
                      const SizedBox(width: 8),
                      if (r['requestMethod'] == 'GET')
                        GButton(
                          'Open URL',
                          small: true,
                          icon: LucideIcons.externalLink,
                          onTap: () => openUrl(context, '${r['domain']}${r['requestPath']}'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
