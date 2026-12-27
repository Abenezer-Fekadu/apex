import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import 'motion.dart';

/// Colour pairs that give each project its own look.
const _pairs = [
  (Color(0xFFFF9F1C), Color(0xFFF25C05)), // orange
  (Color(0xFF5B6CFF), Color(0xFF14B8E6)), // blue to cyan
  (Color(0xFF38BDF8), Color(0xFF8B5CF6)), // sky to violet
  (Color(0xFFFF6FA8), Color(0xFF7E1FA8)), // pink to purple
  (Color(0xFF34D399), Color(0xFF0A9B73)), // emerald
  (Color(0xFFA99BFF), Color(0xFF7A45F0)), // lavender
  (Color(0xFFFFD04A), Color(0xFFE58A00)), // gold
  (Color(0xFFFF8A6B), Color(0xFFE0304E)), // coral
  (Color(0xFF9BE15D), Color(0xFF1FA97A)), // lime
  (Color(0xFF7AA2FF), Color(0xFF3B48D9)), // indigo
];

/// The same name always gets the same pair.
(Color, Color) pairOf(String seed) {
  var h = 75; // Spreads common project names over all pairs.
  for (final c in seed.codeUnits) {
    h = ((h ^ c) * 16777619) & 0xFFFFFFF;
  }
  return _pairs[(h ^ (h >> 15)) % _pairs.length];
}

/// A card lit from its top corner. [live] sends a light around its edge while something is happening.
class Glow extends StatefulWidget {
  const Glow({
    super.key,
    required this.color,
    required this.child,
    this.edge,
    this.live = false,
    this.fromTop = false,
    this.padding = EdgeInsets.zero,
  });
  final Color color;

  /// Outline colour for a state worth noticing, such as a failure.
  final Color? edge;
  final bool live, fromTop;
  final EdgeInsets padding;
  final Widget child;
  @override
  State<Glow> createState() => _GlowState();
}

class _GlowState extends State<Glow> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));

  void _sync() {
    final run = widget.live && !still(context);
    if (run && !_c.isAnimating) _c.repeat();
    if (!run && _c.isAnimating) _c.reset();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(Glow old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    // A change of state flows from one colour to the next.
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: widget.color),
      duration: Duration(milliseconds: still(context) ? 0 : 700),
      builder: (_, color, child) => RepaintBoundary(
        child: CustomPaint(
          painter: _GlowPainter(_c, g, color!, widget.edge, widget.live, widget.fromTop),
          child: child,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(g.radius),
        child: Padding(padding: widget.padding, child: widget.child),
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.t, this.g, this.color, this.edge, this.live, this.fromTop) : super(repaint: t);
  final Animation<double> t;
  final Geist g;
  final Color color;
  final Color? edge;
  final bool live, fromTop;

  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s, r = Radius.circular(g.radius);
    final box = RRect.fromRectAndRadius(rect, r);
    final lit = g.card == 'glow';
    final breath = live ? .5 + .5 * math.sin(t.value * 2 * math.pi) : 0.0;
    if (g.card == 'raised' || (lit && !g.dark)) {
      canvas.drawRRect(
        box.shift(const Offset(0, 5)),
        Paint()
          ..color = (lit ? color : Colors.black).withValues(alpha: g.dark ? .5 : (lit ? .10 : .07))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      );
    }
    canvas.drawRRect(
      box,
      Paint()..color = lit ? (g.dark ? const Color(0xFF131313) : g.bg1) : (g.card == 'fill' ? g.g100 : g.bg1),
    );
    if (lit) {
      final strong = (g.dark ? .30 : .17) + breath * .08;
      final shader = fromTop
          ? LinearGradient(
              begin: Alignment.topCenter,
              end: const Alignment(0, .85),
              colors: [
                color.withValues(alpha: strong),
                color.withValues(alpha: 0),
              ],
            ).createShader(rect)
          : RadialGradient(
              center: Alignment(-1.1 + breath * .3, -1.0),
              radius: 1.25,
              colors: [
                color.withValues(alpha: strong + .04),
                color.withValues(alpha: strong * .42),
                color.withValues(alpha: 0),
              ],
              stops: const [0, .45, 1],
            ).createShader(rect);
      canvas.drawRRect(box, Paint()..shader = shader);
    }
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final edgeBox = box.deflate(.5);
    if (edge != null) {
      line.color = edge!.withValues(alpha: lit ? .5 : .6);
    } else if (lit) {
      line.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          color.withValues(alpha: g.dark ? .34 : .30),
          g.dark ? const Color(0x14FFFFFF) : const Color(0x12000000),
        ],
        stops: const [0, .6],
      ).createShader(rect);
    } else {
      line.color = g.border;
    }
    canvas.drawRRect(edgeBox, line);
    if (live && t.value > 0) {
      canvas.drawRRect(
        edgeBox,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..shader = SweepGradient(
            colors: [color.withValues(alpha: 0), color.withValues(alpha: 0), color, color.withValues(alpha: 0)],
            stops: const [0, .62, .92, 1],
            transform: GradientRotation(t.value * 2 * math.pi),
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_GlowPainter o) =>
      o.g != g || o.color != color || o.edge != edge || o.live != live || o.fromTop != fromTop;
}

/// Soft light behind the top of a screen, drifting slowly.
class Ambient extends StatefulWidget {
  const Ambient({super.key, required this.colors, required this.child});
  final (Color, Color) colors;
  final Widget child;
  @override
  State<Ambient> createState() => _AmbientState();
}

class _AmbientState extends State<Ambient> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 14));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // It settles after one pass, so an open screen does not keep the phone drawing.
    if (_c.status == AnimationStatus.dismissed) still(context) ? _c.value = 1 : _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    if (g.card != 'glow') return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 420,
          child: IgnorePointer(
            child: RepaintBoundary(
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: widget.colors.$1),
                duration: Duration(milliseconds: still(context) ? 0 : 900),
                builder: (_, a, _) => CustomPaint(painter: _Aurora(_c, a!, widget.colors.$2, g.dark)),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _Aurora extends CustomPainter {
  _Aurora(this.t, this.a, this.b, this.dark) : super(repaint: t);
  final Animation<double> t;
  final Color a, b;
  final bool dark;
  @override
  void paint(Canvas canvas, Size s) {
    final v = Curves.easeOutSine.transform(t.value) * math.pi * 2;
    final up = (t.value * 14 / .9).clamp(0.0, 1.0);
    void orb(Offset at, double r, Color c, double alpha) => canvas.drawRect(
      Offset.zero & s,
      Paint()
        ..shader = RadialGradient(
          colors: [
            c.withValues(alpha: alpha * up),
            c.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: at, radius: r)),
    );
    final k = dark ? 1.0 : .6;
    orb(Offset(s.width * (.18 + .12 * math.sin(v)), -20 + 18 * math.cos(v)), s.width * .85, a, .26 * k);
    orb(Offset(s.width * (.92 - .14 * math.sin(v)), 10 + 26 * math.sin(v)), s.width * .7, b, .16 * k);
  }

  @override
  bool shouldRepaint(_Aurora o) => o.a != a || o.b != b || o.dark != dark;
}

/// Where the last tap landed, so the next screen can grow out of it.
Rect? _origin;
DateTime _at = DateTime(0);

void rememberPress(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return;
  _origin = box.localToGlobal(Offset.zero) & box.size;
  _at = DateTime.now();
}

/// A screen that grows out of the card that opened it, and shrinks back into it.
class GrowRoute<T> extends PageRoute<T> {
  GrowRoute(this.page) : from = DateTime.now().difference(_at).inMilliseconds < 700 ? _origin : null;
  final Widget page;
  final Rect? from;

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 440);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 360);

  @override
  Widget buildPage(BuildContext context, Animation<double> a, Animation<double> b) => page;

  // The back gesture pulls the screen part of the way to its card, and letting go finishes from there.
  @override
  void handleStartBackGesture({double progress = 0}) {
    navigator?.didStartUserGesture();
    handleUpdateBackGestureProgress(progress: progress);
  }

  @override
  void handleUpdateBackGestureProgress({required double progress}) => controller?.value = 1 - .5 * progress;

  @override
  void handleCancelBackGesture() {
    controller?.forward();
    navigator?.didStopUserGesture();
  }

  @override
  void handleCommitBackGesture() {
    final nav = navigator;
    if (isCurrent) nav?.pop();
    nav?.didStopUserGesture();
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _BackGesture(
    this,
    still(context)
        ? FadeTransition(opacity: animation, child: child)
        : _Grow(animation: animation, from: from, radius: context.g.radius, color: context.g.bg2, child: child),
  );
}

class _Grow extends StatelessWidget {
  const _Grow({
    required this.animation,
    required this.from,
    required this.radius,
    required this.color,
    required this.child,
  });
  final Animation<double> animation;
  final Rect? from;
  final double radius;
  final Color color;
  final Widget child;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final full = Offset.zero & box.biggest;
      // Without a card, or from a tiny button, it rises from just below the middle.
      final small = from == null || from!.width < 90;
      final start = small
          ? Rect.fromCenter(center: full.center.translate(0, 60), width: full.width * .86, height: full.height * .86)
          : from!;
      return AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (_, child) {
          final v = animation.value, t = Curves.fastOutSlowIn.transform(v);
          final r = Rect.lerp(start, full, t)!;
          final seen = Interval(0, small ? .6 : .35).transform(v);
          return Stack(
            children: [
              if (v < 1)
                Positioned.fill(
                  child: ColoredBox(color: Colors.black.withValues(alpha: .45 * t)),
                ),
              Positioned.fromRect(
                rect: r,
                child: Opacity(
                  opacity: seen,
                  child: ClipRRect(
                    clipBehavior: v == 1 ? Clip.none : Clip.antiAlias,
                    borderRadius: BorderRadius.circular(v == 1 ? 0 : radius + (1 - t) * 4),
                    child: ColoredBox(
                      color: color,
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        minWidth: full.width,
                        maxWidth: full.width,
                        minHeight: full.height,
                        maxHeight: full.height,
                        child: Transform.scale(scale: r.width / full.width, alignment: Alignment.topLeft, child: child),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

/// Passes Android's back swipe on to the route.
class _BackGesture extends StatefulWidget {
  const _BackGesture(this.route, this.child);
  final GrowRoute<dynamic> route;
  final Widget child;
  @override
  State<_BackGesture> createState() => _BackGestureState();
}

class _BackGestureState extends State<_BackGesture> with WidgetsBindingObserver {
  bool _on = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent e) {
    if (e.isButtonEvent || !widget.route.isCurrent || !widget.route.popGestureEnabled) return false;
    _on = true;
    widget.route.handleStartBackGesture(progress: e.progress);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent e) {
    if (_on) widget.route.handleUpdateBackGestureProgress(progress: e.progress);
  }

  @override
  void handleCancelBackGesture() {
    if (_on) widget.route.handleCancelBackGesture();
    _on = false;
  }

  @override
  void handleCommitBackGesture() {
    if (_on) widget.route.handleCommitBackGesture();
    _on = false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// An organic shape whose outline is its own for every seed. [t] (0 to 1, looping) makes it flow.
Path blobPath(Offset c, double r, int seed, double t, {double wobble = .09}) {
  const n = 72;
  final p = Path(), w = t * 2 * math.pi, a = seed % 97 / 97 * 6.28, b = seed % 53 / 53 * 6.28;
  for (var i = 0; i <= n; i++) {
    final q = i / n * 2 * math.pi;
    final k = r * (1 - wobble + wobble * (.6 * math.sin(2 * q + a + w) + .4 * math.sin(3 * q + b - w)));
    final o = c + Offset(math.cos(q), math.sin(q)) * k;
    i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
  }
  return p..close();
}

int seedOf(String s) => s.codeUnits.fold(11, (h, c) => (h * 31 + c) & 0xFFFFFF);

class BlobPainter extends CustomPainter {
  BlobPainter(this.colors, this.seed, {this.t, this.halo = false}) : super(repaint: t);
  final (Color, Color) colors;
  final int seed;
  final Animation<double>? t;
  final bool halo;
  @override
  void paint(Canvas canvas, Size s) {
    final v = t?.value ?? 0, c = s.center(Offset.zero), r = s.shortestSide / 2 * (halo ? .74 : 1);
    if (halo) {
      for (final (grow, alpha, turn) in const [(1.34, .10, .33), (1.17, .18, .66)]) {
        canvas.drawPath(
          blobPath(c, r * grow, seed + 7, (v + turn) % 1, wobble: .12),
          Paint()..color = colors.$1.withValues(alpha: alpha),
        );
      }
    }
    final shape = blobPath(c, r, seed, v, wobble: halo ? .11 : .07);
    final box = Rect.fromCircle(center: c, radius: r);
    canvas.drawPath(
      shape,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.$1, colors.$2],
        ).createShader(box),
    );
    // A highlight, so it reads as a drop and not a sticker.
    canvas.drawPath(
      shape,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.45, -.6),
          radius: .8,
          colors: [Colors.white.withValues(alpha: .38), Colors.white.withValues(alpha: 0)],
        ).createShader(box),
    );
  }

  @override
  bool shouldRepaint(BlobPainter o) => o.colors != colors || o.seed != seed || o.halo != halo;
}

/// The state of everything as one living shape. It keeps moving while something builds and otherwise comes to rest.
class Pulse extends StatefulWidget {
  const Pulse({super.key, required this.colors, required this.busy, this.size = 92, this.child});
  final (Color, Color) colors;
  final bool busy;
  final double size;
  final Widget? child;
  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 5));
  bool _first = true;

  void _sync() {
    if (still(context)) return _c.stop();
    if (widget.busy) {
      if (!_c.isAnimating || !_first) _c.repeat();
    } else {
      // Three slow turns, easing out, then rest.
      _c.animateWith(_Coast(_c.value));
    }
    _first = false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_first) _sync();
  }

  @override
  void didUpdateWidget(Pulse old) {
    super.didUpdateWidget(old);
    if (old.busy != widget.busy || old.colors != widget.colors) _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () {
      HapticFeedback.lightImpact();
      _sync();
    },
    child: RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: widget.colors.$1),
          duration: const Duration(milliseconds: 800),
          builder: (_, a, child) => CustomPaint(
            painter: BlobPainter((a!, widget.colors.$2), 41, t: _c, halo: true),
            child: child,
          ),
          child: Center(child: widget.child),
        ),
      ),
    ),
  );
}

/// Turns that slow to a stop. The controller only holds 0 to 1, so whole turns wrap around.
class _Coast extends Simulation {
  _Coast(this.from);
  final double from;
  static const _turns = 3.0, _time = 16.0;
  @override
  double x(double time) => (from + _turns * Curves.easeOutCubic.transform((time / _time).clamp(0, 1))) % 1;
  @override
  double dx(double time) => 0;
  @override
  bool isDone(double time) => time >= _time;
}

/// An icon in a soft bubble of its category's colour.
class HubIcon extends StatelessWidget {
  const HubIcon(this.icon, this.tint, {super.key});
  final IconData icon;
  final Color tint;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    if (g.card != 'glow') return Icon(icon, size: 20, color: g.accent);
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: tint.withValues(alpha: g.dark ? .16 : .12),
      ),
      child: Icon(
        icon,
        size: 19,
        color: g.dark ? Color.lerp(tint, Colors.white, .25) : Color.lerp(tint, Colors.black, .2),
      ),
    );
  }
}

/// Lets scrolled content fade out under the header instead of being cut off.
class TopFade extends StatelessWidget {
  const TopFade({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => context.g.card != 'glow'
      ? child
      : ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [Color(0x00000000), Color(0xFF000000)],
            stops: [0, 18 / r.height],
          ).createShader(r),
          child: child,
        );
}
