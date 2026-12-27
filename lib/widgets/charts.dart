import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/numbers.dart';
import '../core/theme.dart';
import 'motion.dart';
import 'ui.dart';

/// Chart colours, checked for colour-blind separation and contrast on both backgrounds.
Color series(Geist g) => g.dark ? const Color(0xFF3291FF) : const Color(0xFF0070F3);
Color seriesBad(Geist g) => const Color(0xFFE5484D);

/// A round number at or above [v], for the top of the axis.
double niceMax(double v) {
  if (v <= 0) return 1;
  final p = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
  for (final m in const [1, 2, 3, 4, 5, 6, 8, 10]) {
    if (v <= m * p * 1.0000001) return m * p;
  }
  return 10 * p;
}

/// One or two measures over time that share a unit. Drag or tap to read values.
class TimeChart extends StatefulWidget {
  const TimeChart({
    super.key,
    required this.points,
    required this.step,
    required this.names,
    this.format = compact,
    this.bars = false,
    this.colors,
    this.height = 168,
  });
  final List<Point> points;
  final Duration step;
  final List<String> names;
  final String Function(num) format;
  final bool bars;
  final List<Color>? colors;
  final double height;
  @override
  State<TimeChart> createState() => _TimeChartState();
}

class _TimeChartState extends State<TimeChart> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  late final _t = CurvedAnimation(parent: _c, curve: Curves.easeOutQuart);
  int? _at;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    still(context) ? _c.value = 1 : _c.forward();
  }

  @override
  void didUpdateWidget(TimeChart old) {
    super.didUpdateWidget(old);
    if (_at != null && _at! >= widget.points.length) _at = null;
    if (old.points.length != widget.points.length || old.names.first != widget.names.first) {
      _at = null;
      if (!still(context)) _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _t.dispose();
    _c.dispose();
    super.dispose();
  }

  void _touch(double x, double width) {
    final n = widget.points.length;
    if (n == 0) return;
    final i = widget.bars || n == 1 ? (x / width * n).floor() : (x / width * (n - 1)).round();
    final v = i.clamp(0, n - 1);
    if (v == _at) return;
    HapticFeedback.selectionClick();
    setState(() => _at = v);
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g, p = widget.points;
    final colors = widget.colors ?? [series(g), seriesBad(g)];
    if (p.isEmpty) return SizedBox(height: widget.height);
    final top = niceMax(p.fold(0.0, (m, x) => math.max(m, x.values.fold(0.0, math.max))));
    final sel = _at == null ? null : p[_at!];
    final small = sans(12, color: g.muted, height: 1.3);
    Widget tick(DateTime at) => Text(pointLabel(at, widget.step), style: sans(11, color: g.g700, height: 1.3));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // One line that is the legend at rest and the reading while touched, so nothing covers the data.
        SizedBox(
          height: 22,
          child: Row(
            children: [
              Expanded(
                child: sel == null
                    ? (widget.names.length < 2
                          ? Text('Touch the chart to read values', style: small.copyWith(color: g.g700))
                          : const SizedBox())
                    : Text(pointLabel(sel.at, widget.step), maxLines: 1, style: small),
              ),
              for (final (i, name) in widget.names.indexed)
                if (sel != null || widget.names.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(color: colors[i], borderRadius: BorderRadius.circular(2)),
                        ),
                        const SizedBox(width: 6),
                        Text(sel == null ? name : '$name ', style: small),
                        if (sel != null)
                          Text(
                            widget.format(sel.values[i]),
                            style: sans(12, w: FontWeight.w600, color: g.fg, height: 1.3),
                          ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Semantics(
          label:
              '${widget.names.join(' and ')} chart, ${p.length} points from ${pointLabel(p.first.at, widget.step)} to ${pointLabel(p.last.at, widget.step)}',
          child: LayoutBuilder(
            builder: (_, box) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _touch(d.localPosition.dx, box.maxWidth),
              onTapUp: (_) {},
              onHorizontalDragStart: (d) => _touch(d.localPosition.dx, box.maxWidth),
              onHorizontalDragUpdate: (d) => _touch(d.localPosition.dx, box.maxWidth),
              onHorizontalDragEnd: (_) => setState(() => _at = null),
              child: CustomPaint(
                size: Size(box.maxWidth, widget.height),
                painter: _Plot(
                  points: p,
                  top: top,
                  t: _t,
                  at: _at,
                  bars: widget.bars,
                  colors: colors,
                  g: g,
                  format: widget.format,
                  scaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [tick(p.first.at), if (p.length > 4) tick(p[p.length ~/ 2].at), if (p.length > 1) tick(p.last.at)],
        ),
      ],
    );
  }
}

class _Plot extends CustomPainter {
  _Plot({
    required this.points,
    required this.top,
    required this.t,
    required this.at,
    required this.bars,
    required this.colors,
    required this.g,
    required this.format,
    required this.scaler,
  }) : super(repaint: t);
  final List<Point> points;
  final double top;
  final Animation<double> t;
  final int? at;
  final bool bars;
  final List<Color> colors;
  final Geist g;
  final String Function(num) format;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size s) {
    final n = points.length, grid = Paint()..color = g.border;
    const head = 16.0; // room for the top label
    double y(double v) => s.height - 1 - (v / top) * (s.height - 1 - head);
    for (final f in const [0.0, .5, 1.0]) {
      final gy = y(top * f);
      canvas.drawLine(Offset(0, gy), Offset(s.width, gy), grid);
      if (f < 1) continue; // only the top is labelled: a middle one would sit on the data
      final tp = TextPainter(
        text: TextSpan(
          text: format(top * f),
          style: sans(11, color: g.g700, height: 1.2),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      tp.paint(canvas, Offset(0, gy - tp.height - 1));
      tp.dispose();
    }
    if (bars) {
      final slot = s.width / n;
      final w = math.max(1.0, math.min(slot - 2, 24.0));
      for (var i = 0; i < n; i++) {
        final x = slot * i + (slot - w) / 2;
        // Later series sit in front of the first: they are part of it (failed out of all).
        for (var k = 0; k < colors.length && k < points[i].values.length; k++) {
          final v = points[i].values[k];
          if (v <= 0) continue;
          final h = math.max(2.0, (s.height - 1 - y(v)) * t.value);
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTWH(x, s.height - 1 - h, w, h),
              topLeft: Radius.circular(math.min(4, w / 2)),
              topRight: Radius.circular(math.min(4, w / 2)),
            ),
            Paint()..color = colors[k].withValues(alpha: at == null || at == i ? 1 : .35),
          );
        }
      }
      return;
    }
    double x(int i) => n == 1 ? s.width / 2 : s.width * i / (n - 1);
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(-6, -6, s.width * t.value + 6, s.height + 6));
    for (var k = points.first.values.length - 1; k >= 0; k--) {
      final line = Path()..moveTo(x(0), y(points[0].values[k]));
      for (var i = 1; i < n; i++) {
        line.lineTo(x(i), y(points[i].values[k]));
      }
      if (k == 0) {
        final area = Path.from(line)
          ..lineTo(x(n - 1), s.height - 1)
          ..lineTo(x(0), s.height - 1)
          ..close();
        canvas.drawPath(
          area,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [colors[k].withValues(alpha: .22), colors[k].withValues(alpha: 0)],
            ).createShader(Offset.zero & s),
        );
      }
      canvas.drawPath(
        line,
        Paint()
          ..color = colors[k]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
      if (n == 1) canvas.drawCircle(Offset(x(0), y(points[0].values[k])), 4, Paint()..color = colors[k]);
    }
    canvas.restore();
    if (at != null) {
      final px = x(at!);
      canvas.drawLine(Offset(px, head), Offset(px, s.height), Paint()..color = g.g500);
      for (var k = 0; k < points[at!].values.length; k++) {
        final o = Offset(px, y(points[at!].values[k]));
        canvas.drawCircle(o, 6, Paint()..color = g.bg1);
        canvas.drawCircle(o, 4, Paint()..color = colors[k]);
      }
    }
  }

  @override
  bool shouldRepaint(_Plot o) => o.at != at || o.points != points || o.g != g || o.top != top;
}

/// A titled chart with its headline number, change, and a table of the same data.
class ChartCard extends StatelessWidget {
  const ChartCard({
    super.key,
    required this.title,
    this.value,
    this.valueText,
    this.delta,
    this.upIsGood = true,
    required this.chart,
  });
  final String title;
  final double? value;
  final String? valueText;
  final double? delta;
  final bool? upIsGood;
  final TimeChart chart;

  void _table(BuildContext context) {
    final g = context.g;
    sheet<void>(
      context,
      title,
      (_) => Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Time', style: sans(12, color: g.muted)),
              ),
              for (final n in chart.names)
                SizedBox(
                  width: 92,
                  child: Text(
                    n,
                    textAlign: TextAlign.right,
                    style: sans(12, color: g.muted),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (final p in chart.points.reversed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(pointLabel(p.at, chart.step), style: sans(14, color: g.fg)),
                  ),
                  for (final v in p.values)
                    SizedBox(
                      width: 92,
                      child: Text(
                        chart.format(v),
                        textAlign: TextAlign.right,
                        style: mono(13, color: g.fg),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return GCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: sans(13, color: g.muted)),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Flexible(
                            child: valueText != null
                                ? Text(
                                    valueText!,
                                    style: sans(28, w: FontWeight.w600, color: g.fg, height: 1.2),
                                  )
                                : CountUp(
                                    value ?? 0,
                                    format: chart.format,
                                    style: sans(28, w: FontWeight.w600, color: g.fg, height: 1.2),
                                  ),
                          ),
                          if (delta != null) ...[const SizedBox(width: 10), Delta(delta!, upIsGood: upIsGood)],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              IconBtn(
                LucideIcons.table2,
                label: 'Show as a table',
                size: 17,
                color: g.g700,
                onTap: () => _table(context),
              ),
            ],
          ),
          const SizedBox(height: 10),
          chart,
        ],
      ),
    );
  }
}

/// Change against the previous period. [upIsGood] null means neither direction is good or bad.
class Delta extends StatelessWidget {
  const Delta(this.v, {super.key, this.upIsGood = true});
  final double v;
  final bool? upIsGood;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final flat = v.abs() < .005;
    final c = flat || upIsGood == null ? g.muted : ((v > 0) == upIsGood ? g.green : g.red);
    final pct = (v.abs() * 100);
    return Badge2(
      flat ? 'No change' : '${pct >= 1000 ? '>999' : pct.toStringAsFixed(pct >= 10 ? 0 : 1)}%',
      color: c,
      icon: flat ? null : (v > 0 ? LucideIcons.arrowUp : LucideIcons.arrowDown),
    );
  }
}

/// A headline figure in a grid of them.
class Stat extends StatelessWidget {
  const Stat(
    this.label,
    this.value, {
    super.key,
    this.format = compact,
    this.delta,
    this.upIsGood = true,
    this.note,
    this.onTap,
    this.selected = false,
    this.color,
  });
  final String label;
  final double? value;
  final String Function(num) format;
  final double? delta;
  final bool? upIsGood;
  final String? note;
  final VoidCallback? onTap;
  final bool selected;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return GCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      borderColor: selected ? g.fg : null,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (color != null) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sans(13, color: g.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (value == null)
            Text(
              '–',
              style: sans(24, w: FontWeight.w600, color: g.g700, height: 1.2),
            )
          else
            CountUp(
              value!,
              format: format,
              style: sans(24, w: FontWeight.w600, color: g.fg, height: 1.2),
            ),
          if (delta != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Delta(delta!, upIsGood: upIsGood),
            ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                note!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sans(12, color: g.muted),
              ),
            ),
        ],
      ),
    );
  }
}

/// Stats side by side, equal height, wrapping to rows of [across].
class StatGrid extends StatelessWidget {
  const StatGrid(this.children, {super.key, this.across = 2});
  final List<Widget> children;
  final int across;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < children.length; i += across)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var k = 0; k < across; k++) ...[
                  if (k > 0) const SizedBox(width: 10),
                  Expanded(child: i + k < children.length ? children[i + k] : const SizedBox()),
                ],
              ],
            ),
          ),
        ),
    ],
  );
}

/// Names ranked by a value, each with a bar for its share of the largest.
class RankList extends StatefulWidget {
  const RankList(
    this.rows, {
    super.key,
    this.format = compact,
    this.onTap,
    this.bad = false,
    this.first = 6,
    this.note,
  });
  final List<(String, double)> rows;
  final String Function(num) format;
  final void Function(String)? onTap;
  final bool bad;
  final int first;
  final String Function(String)? note;
  @override
  State<RankList> createState() => _RankListState();
}

class _RankListState extends State<RankList> {
  bool _all = false;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final max = widget.rows.fold(0.0, (m, r) => math.max(m, r.$2));
    final shown = _all ? widget.rows : widget.rows.take(widget.first).toList();
    final color = widget.bad ? seriesBad(g) : series(g);
    return GCard(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          for (final (name, v) in shown)
            Press(
              onTap: widget.onTap == null ? null : () => widget.onTap!(name),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.note == null ? name : widget.note!(name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sans(14, color: g.fg),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(widget.format(v), style: mono(13, color: g.fg)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: max <= 0 ? 0 : (v / max).clamp(0, 1)),
                      duration: Duration(milliseconds: still(context) ? 0 : 600),
                      curve: Curves.easeOutQuart,
                      builder: (_, f, _) => Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: math.max(f, .004),
                          child: Container(
                            height: 4,
                            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (widget.rows.length > widget.first)
            Press(
              onTap: () => setState(() => _all = !_all),
              child: SizedBox(
                height: 40,
                child: Center(
                  child: Text(
                    _all ? 'Show less' : 'Show all ${widget.rows.length}',
                    style: sans(13, w: FontWeight.w500, color: g.muted),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A Core Web Vital on its good / needs work / poor scale.
class Vital extends StatelessWidget {
  const Vital(
    this.name,
    this.about,
    this.value, {
    super.key,
    required this.good,
    required this.poor,
    required this.format,
  });
  final String name, about;
  final double? value;
  final double good, poor;
  final String Function(num) format;
  @override
  Widget build(BuildContext context) {
    final g = context.g, v = value;
    final (word, color, icon) = v == null
        ? ('No data', g.muted, LucideIcons.minus)
        : v <= good
        ? ('Good', g.green, LucideIcons.circleCheck)
        : v <= poor
        ? ('Needs work', g.amber, LucideIcons.circleAlert)
        : ('Poor', g.red, LucideIcons.circleX);
    // Each band takes a third of the bar; the marker moves within its own band.
    final at = v == null
        ? null
        : v <= good
        ? v / good / 3
        : v <= poor
        ? 1 / 3 + (v - good) / (poor - good) / 3
        : math.min(1.0, 2 / 3 + (v - poor) / poor / 3);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: sans(14, w: FontWeight.w500, color: g.fg),
                    ),
                    Text(about, style: sans(12, color: g.muted)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    v == null ? '–' : format(v),
                    style: sans(18, w: FontWeight.w600, color: g.fg, height: 1.25),
                  ),
                  Row(
                    children: [
                      Icon(icon, size: 12, color: color),
                      const SizedBox(width: 4),
                      Text(
                        word,
                        style: sans(12, w: FontWeight.w500, color: color),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 12,
            child: LayoutBuilder(
              builder: (_, box) => Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Row(
                    children: [
                      for (final (i, c) in [g.green, g.amber, g.red].indexed) ...[
                        if (i > 0) const SizedBox(width: 2),
                        Expanded(
                          child: Container(
                            height: 4,
                            decoration: BoxDecoration(
                              color: c.withValues(alpha: .55),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (at != null)
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: at),
                      duration: Duration(milliseconds: still(context) ? 0 : 700),
                      curve: Curves.easeOutQuart,
                      builder: (_, f, _) => Transform.translate(
                        offset: Offset((box.maxWidth - 12) * f, 0),
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: g.fg,
                            shape: BoxShape.circle,
                            border: Border.all(color: g.bg1, width: 2),
                          ),
                        ),
                      ),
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

/// A small unlabelled trend beside a number.
class Spark extends StatelessWidget {
  const Spark(this.points, {super.key});
  final List<Point> points;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: Duration(milliseconds: still(context) ? 0 : 700),
    curve: Curves.easeOutQuart,
    builder: (_, t, _) => CustomPaint(painter: _Spark(points, t, series(context.g)), size: Size.infinite),
  );
}

class _Spark extends CustomPainter {
  _Spark(this.points, this.t, this.color);
  final List<Point> points;
  final double t;
  final Color color;
  @override
  void paint(Canvas canvas, Size s) {
    if (points.isEmpty) return;
    final top = math.max(1e-9, points.fold(0.0, (m, p) => math.max(m, p.total)));
    final slot = s.width / points.length, w = math.min(slot - 2, 14.0);
    for (final (i, p) in points.indexed) {
      final h = math.max(2.0, p.total / top * s.height * t);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(slot * i + (slot - w), s.height - h, w, h),
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        ),
        Paint()..color = p.total == 0 ? color.withValues(alpha: .3) : color,
      );
    }
  }

  @override
  bool shouldRepaint(_Spark o) => o.t != t || o.points != points || o.color != color;
}
