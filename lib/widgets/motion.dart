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
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));
  late final _fade = CurvedAnimation(parent: _c, curve: swift);
  late final _lift = Tween(begin: const Offset(0, 14), end: Offset.zero).animate(_fade);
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
    final wait = widget.index.clamp(0, 8) * 35;
    if (wait > 0) {
      // The delay is part of the animation, so nothing is left pending when the screen closes.
      _c.duration = Duration(milliseconds: 360 + wait);
      _fade.curve = Interval(wait / (360 + wait), 1, curve: swift);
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
      builder: (_, child) => Transform.translate(offset: _lift.value, child: child),
      child: widget.child,
    ),
  );
}

/// Cross-fades between screens or states; [child] needs a key that changes with it.
class Swap extends StatelessWidget {
  const Swap({super.key, required this.child, this.fill = true});
  final Widget child;
  final bool fill;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Duration(milliseconds: still(context) ? 0 : 260),
    reverseDuration: Duration(milliseconds: still(context) ? 0 : 90),
    switchInCurve: const Interval(.2, 1, curve: swift),
    switchOutCurve: Curves.easeIn,
    transitionBuilder: (child, a) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: .985, end: 1.0).animate(a), child: child),
    ),
    layoutBuilder: (now, before) => Stack(
      fit: fill ? StackFit.expand : StackFit.loose,
      alignment: Alignment.topCenter,
      children: [...before, ?now],
    ),
    child: child,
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
    duration: Duration(milliseconds: still(context) ? 1 : 240),
    curve: swift,
    alignment: Alignment.topCenter,
    child: open ? child : const SizedBox(width: double.infinity),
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
