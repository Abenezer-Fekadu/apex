import 'package:material_ui/material_ui.dart';

/// True when the phone asks apps to keep animation to a minimum.
bool still(BuildContext context) => MediaQuery.disableAnimationsOf(context);

const swift = Curves.easeOutCubic;

/// Fades and lifts its child in, once. When a placeholder is replaced by real content it plays again.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child, this.index = 0, this.play = true});
  final Widget child;
  final int index;
  final bool play;
  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final _fade = CurvedAnimation(parent: _c, curve: Curves.easeOutQuart);
  late final _lift = Tween(begin: const Offset(0, 28), end: Offset.zero).animate(_fade);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _run();
    }
  }

  Future<void> _run() async {
    if (!widget.play || still(context)) {
      _c.value = 1;
      return;
    }
    _c.value = 0;
    final wait = widget.index.clamp(0, 8) * 45;
    if (wait > 0) {
      // The delay is part of the animation, so nothing is left pending when the screen closes.
      _c.duration = Duration(milliseconds: 520 + wait);
      _fade.curve = Interval(wait / (520 + wait), 1, curve: Curves.easeOutQuart);
    }
    _c.forward();
  }

  @override
  void didUpdateWidget(Reveal old) {
    super.didUpdateWidget(old);
    if (old.child.runtimeType != widget.child.runtimeType && !_c.isAnimating) _run();
  }

  @override
  void dispose() {
    _fade.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _fade,
    child: AnimatedBuilder(
      animation: _lift,
      builder: (_, child) => Transform.translate(
        offset: _lift.value,
        child: Transform.scale(scale: 1 - _lift.value.dy / 700, child: child),
      ),
      child: widget.child,
    ),
  );
}

/// Slides between tabs in the direction of travel. [child] needs an integer [ValueKey]: its position.
class Swap extends StatefulWidget {
  const Swap({super.key, required this.child});
  final Widget child;
  @override
  State<Swap> createState() => _SwapState();
}

class _SwapState extends State<Swap> {
  double _dir = 1;
  static int? _pos(Widget w) => w.key is ValueKey<int> ? (w.key! as ValueKey<int>).value : null;

  @override
  void didUpdateWidget(Swap old) {
    super.didUpdateWidget(old);
    final a = _pos(old.child), b = _pos(widget.child);
    if (a != null && b != null && a != b) _dir = b > a ? 1 : -1;
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Duration(milliseconds: still(context) ? 0 : 380),
    reverseDuration: Duration(milliseconds: still(context) ? 0 : 140),
    switchInCurve: Curves.easeOutQuart,
    switchOutCurve: Curves.easeIn,
    transitionBuilder: (child, a) {
      final coming = child.key == widget.child.key;
      return FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(begin: Offset((coming ? .14 : -.08) * _dir, 0), end: Offset.zero).animate(a),
          child: child,
        ),
      );
    },
    layoutBuilder: (now, before) =>
        Stack(fit: StackFit.expand, alignment: Alignment.topCenter, children: [...before, ?now]),
    child: widget.child,
  );
}

/// Opens and closes smoothly in place.
class Expand extends StatelessWidget {
  const Expand({super.key, required this.open, required this.child});
  final bool open;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedSize(
    clipBehavior: Clip.none,
    duration: Duration(milliseconds: still(context) ? 1 : 320),
    curve: Curves.easeOutQuart,
    alignment: Alignment.topCenter,
    child: AnimatedSwitcher(
      duration: Duration(milliseconds: still(context) ? 0 : 240),
      reverseDuration: Duration.zero,
      layoutBuilder: (now, _) => now ?? const SizedBox(),
      child: open ? child : const SizedBox(width: double.infinity),
    ),
  );
}

/// A number that counts to its value when it changes.
class CountUp extends StatelessWidget {
  const CountUp(this.value, {super.key, required this.format, required this.style});
  final double value;
  final String Function(num) format;
  final TextStyle style;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value),
    duration: Duration(milliseconds: still(context) ? 0 : 650),
    curve: Curves.easeOutQuart,
    // Whole numbers stay whole on the way up.
    builder: (_, v, _) => Text(
      format(value == value.roundToDouble() ? v.round() : v),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      semanticsLabel: format(value),
      style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    ),
  );
}
