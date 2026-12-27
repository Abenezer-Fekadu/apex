import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/theme.dart';
import 'glow.dart';
import 'motion.dart';

export 'package:lucide_icons_flutter/lucide_icons.dart' show LucideIcons;

const gutter = 16.0;

/// Tappable with Vercel's quiet pressed state instead of a ripple.
class Press extends StatefulWidget {
  const Press({super.key, required this.onTap, required this.child, this.onLongPress, this.label});
  final VoidCallback? onTap, onLongPress;
  final Widget child;
  final String? label;
  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false;
  void _set(bool v) {
    if (mounted && widget.onTap != null) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: widget.onTap != null,
    label: widget.label,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap == null
          ? null
          : () {
              rememberPress(context);
              widget.onTap!();
            },
      onLongPress: widget.onLongPress,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      child: AnimatedScale(
        scale: _down && !still(context) ? .965 : 1,
        duration: Duration(milliseconds: _down ? 90 : 420),
        curve: _down ? swift : Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: _down ? .82 : 1,
          duration: Duration(milliseconds: _down ? 40 : 200),
          child: widget.child,
        ),
      ),
    ),
  );
}

enum Kind { primary, secondary, danger }

class GButton extends StatelessWidget {
  const GButton(
    this.text, {
    super.key,
    this.onTap,
    this.kind = Kind.secondary,
    this.icon,
    this.busy = false,
    this.expand = false,
    this.small = false,
  });
  final String text;
  final VoidCallback? onTap;
  final Kind kind;
  final IconData? icon;
  final bool busy, expand, small;

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final off = onTap == null && !busy;
    final (bg, fg, line) = off
        ? (g.g100, g.g700, g.border)
        : switch (kind) {
            Kind.primary => (g.accent, g.onAccent, g.accent),
            Kind.danger => (g.redFill, Colors.white, g.redFill),
            Kind.secondary => (g.bg1, g.fg, g.dark ? g.border : const Color(0xFFE0E0E0)),
          };
    final body = Container(
      height: small ? 36 : 44,
      width: expand ? double.infinity : null,
      padding: EdgeInsets.symmetric(horizontal: small ? 12 : 16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(small ? g.r2 * .85 : g.r2),
        border: Border.all(color: line),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (busy)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Spinner(color: fg, size: 15),
            )
          else if (icon != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Icon(icon, size: 16, color: fg),
            ),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sans(14, w: FontWeight.w500, color: fg),
            ),
          ),
        ],
      ),
    );
    return Press(onTap: busy ? null : onTap, child: body);
  }
}

class IconBtn extends StatelessWidget {
  const IconBtn(
    this.icon, {
    super.key,
    required this.label,
    this.onTap,
    this.color,
    this.size = 20,
    this.boxed = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  final double size;
  final bool boxed;
  @override
  Widget build(BuildContext context) => Press(
    onTap: onTap,
    label: label,
    child: Container(
      width: 44,
      height: 44,
      decoration: boxed
          ? BoxDecoration(color: context.g.accent, borderRadius: BorderRadius.circular(context.g.r2))
          : null,
      child: Icon(icon, size: size, color: color ?? (boxed ? context.g.onAccent : context.g.fg)),
    ),
  );
}

class Spinner extends StatefulWidget {
  const Spinner({super.key, this.size = 20, this.color});
  final double size;
  final Color? color;
  @override
  State<Spinner> createState() => _SpinnerState();
}

/// Geist's twelve-blade spinner.
class _SpinnerState extends State<Spinner> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.size,
    child: CustomPaint(painter: _Blades(_c, widget.color ?? context.g.muted)),
  );
}

class _Blades extends CustomPainter {
  _Blades(this.t, this.color) : super(repaint: t);
  final Animation<double> t;
  final Color color;
  @override
  void paint(Canvas canvas, Size s) {
    final r = s.width / 2;
    canvas.translate(r, r);
    for (var i = 0; i < 12; i++) {
      final age = (t.value * 12 - i) % 12 / 12;
      canvas.save();
      canvas.rotate(i * math.pi / 6);
      canvas.drawLine(
        Offset(0, -r * .5),
        Offset(0, -r * .92),
        Paint()
          ..color = color.withValues(alpha: 1 - age * .85)
          ..strokeWidth = r * .16
          ..strokeCap = StrokeCap.round,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Blades old) => old.color != color;
}

class GCard extends StatelessWidget {
  const GCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.onLongPress,
    this.borderColor,
  });
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap, onLongPress;
  final Color? borderColor;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final box = Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      padding: padding,
      decoration: g.surface(borderColor),
      child: child,
    );
    return onTap == null ? box : Press(onTap: onTap, onLongPress: onLongPress, child: box);
  }
}

/// Rows in one bordered card, split by hairlines.
class GList extends StatelessWidget {
  const GList({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => GCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (i, c) in children.indexed) ...[if (i > 0) const Hairline(), c],
      ],
    ),
  );
}

class Hairline extends StatelessWidget {
  const Hairline({super.key});
  @override
  Widget build(BuildContext context) => Container(height: 1, color: context.g.border);
}

class Section extends StatelessWidget {
  const Section(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 28, bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: sans(19, w: FontWeight.w500, color: context.g.fg),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class Row2 extends StatelessWidget {
  const Row2(
    this.title, {
    super.key,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.danger = false,
    this.titleStyle,
  });
  final String title;
  final String? subtitle;
  final Widget? leading, trailing;
  final VoidCallback? onTap;
  final bool danger;
  final TextStyle? titleStyle;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final row = Container(
      constraints: BoxConstraints(minHeight: g.compact ? 46 : 54),
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: g.compact ? 6 : 11),
      child: Row(
        children: [
          if (leading != null) Padding(padding: const EdgeInsets.only(right: 12), child: leading),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle ?? sans(14, w: FontWeight.w500, color: danger ? g.red : g.fg),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: sans(13, color: g.muted),
                  ),
              ],
            ),
          ),
          if (trailing != null) Padding(padding: const EdgeInsets.only(left: 12), child: trailing),
        ],
      ),
    );
    return onTap == null ? row : Press(onTap: onTap, child: row);
  }
}

class KV extends StatelessWidget {
  const KV(this.label, this.child, {super.key});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 104,
          child: Text(label, style: sans(14, color: context.g.muted)),
        ),
        Expanded(
          child: DefaultTextStyle.merge(
            style: sans(14, color: context.g.fg),
            child: child,
          ),
        ),
      ],
    ),
  );
}

class Badge2 extends StatelessWidget {
  const Badge2(this.text, {super.key, this.color, this.icon});
  final String text;
  final Color? color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final c = color ?? g.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color == null ? g.g200 : c.withValues(alpha: g.dark ? .16 : .1),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color == null ? Colors.transparent : c.withValues(alpha: .22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(icon, size: 12, color: c),
            ),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sans(12, w: FontWeight.w500, color: c),
            ),
          ),
        ],
      ),
    );
  }
}

Color stateColor(Geist g, String state) => switch (state) {
  'READY' => g.teal,
  'ERROR' || 'BLOCKED' => g.dark ? const Color(0xFFFF4D4D) : const Color(0xFFE5484D),
  'CANCELED' || 'DELETED' || 'QUEUED' => g.g500,
  _ => const Color(0xFFF5A623),
};
String stateLabel(String s) => s.isEmpty ? '' : s[0] + s.substring(1).toLowerCase();

class StatusDot extends StatefulWidget {
  const StatusDot(this.state, {super.key, this.label = false});
  final String state;
  final bool label;
  @override
  State<StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<StatusDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  bool get _busy => const {'BUILDING', 'INITIALIZING', 'ANALYZING', 'DEPLOYING', 'UPLOADING'}.contains(widget.state);
  void _sync() {
    if (_busy && !_c.isAnimating) _c.repeat();
    if (!_busy) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(StatusDot old) {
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
    final c = stateColor(context.g, widget.state);
    final dot = SizedBox.square(dimension: 10, child: CustomPaint(painter: _Pulse(_c, c)));
    if (!widget.label) return Semantics(label: stateLabel(widget.state), child: dot);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        dot,
        const SizedBox(width: 8),
        Text(stateLabel(widget.state), style: sans(14, color: context.g.fg)),
      ],
    );
  }
}

/// A dot with a soft halo; while busy, rings spread out from it.
class _Pulse extends CustomPainter {
  _Pulse(this.t, this.color) : super(repaint: t);
  final Animation<double> t;
  final Color color;
  @override
  void paint(Canvas canvas, Size s) {
    final o = s.center(Offset.zero);
    if (t.value > 0) {
      canvas.drawCircle(o, 5 + 7 * t.value, Paint()..color = color.withValues(alpha: .4 * (1 - t.value)));
    } else {
      canvas.drawCircle(o, 8, Paint()..color = color.withValues(alpha: .14));
    }
    canvas.drawCircle(o, 4.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Pulse o) => o.color != color;
}

/// Team / user picture, falling back to Vercel-style generated gradients.
class Avatar extends StatelessWidget {
  const Avatar({super.key, this.hash, required this.seed, this.size = 24});
  final String? hash;
  final String seed;
  final double size;
  @override
  Widget build(BuildContext context) {
    var h = 7;
    for (final c in seed.codeUnits) {
      h = (h * 31 + c) & 0xFFFFFF;
    }
    final a = HSLColor.fromAHSL(1, (h % 360).toDouble(), .75, .58).toColor();
    final b = HSLColor.fromAHSL(1, ((h ~/ 360) * 47 + h + 110) % 360.0, .8, .45).toColor();
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [a, b]),
      ),
      child: const SizedBox.expand(),
    );
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: hash == null || hash!.isEmpty
            ? fallback
            : Image.network(
                'https://vercel.com/api/www/avatar/$hash?s=${(size * 3).round()}',
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
                frameBuilder: (_, child, frame, sync) => frame == null && !sync ? fallback : child,
              ),
      ),
    );
  }
}

/// A project's own shape and colours. In the other card styles it is a plain letter.
class Tile extends StatelessWidget {
  const Tile(this.name, {super.key, this.size = 32});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final g = context.g, fluid = g.card == 'glow';
    final letter = Center(
      child: Text(
        name.isEmpty ? '' : name[0].toUpperCase(),
        style: sans(size * .4, w: FontWeight.w600, color: fluid ? Colors.white : g.fg, height: 1, spacing: 0),
      ),
    );
    return SizedBox.square(
      dimension: size,
      child: fluid
          ? CustomPaint(painter: BlobPainter(pairOf(name), seedOf(name)), child: letter)
          : DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: g.g100,
                border: Border.all(color: g.border),
              ),
              child: letter,
            ),
    );
  }
}

class GInput extends StatelessWidget {
  const GInput({
    super.key,
    required this.controller,
    this.label,
    this.hint,
    this.icon,
    this.obscure = false,
    this.monospace = false,
    this.lines = 1,
    this.help,
    this.error,
    this.onChanged,
    this.onSubmitted,
    this.suffix,
    this.keyboard,
    this.enabled = true,
    this.autofocus = false,
    this.capitals = false,
  });
  final TextEditingController controller;
  final String? label, hint, help, error;
  final IconData? icon;
  final bool obscure, monospace, enabled, autofocus, capitals;
  final int lines;
  final ValueChanged<String>? onChanged, onSubmitted;
  final Widget? suffix;
  final TextInputType? keyboard;

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    OutlineInputBorder line(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(g.radius < 10 ? g.radius : 12),
      borderSide: BorderSide(color: c),
    );
    final style = monospace ? mono(14, color: g.fg) : sans(15, color: g.fg);
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(label!, style: sans(13, color: g.muted)),
            ),
          TextField(
            controller: controller,
            obscureText: obscure,
            enabled: enabled,
            autofocus: autofocus,
            minLines: lines,
            maxLines: obscure ? 1 : (lines == 1 ? 1 : lines + 4),
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            keyboardType: keyboard ?? (lines > 1 ? TextInputType.multiline : null),
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: capitals ? TextCapitalization.characters : TextCapitalization.none,
            style: style,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: enabled ? g.bg1 : g.g100,
              hintText: hint,
              hintStyle: style.copyWith(color: g.g700),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              prefixIcon: icon == null ? null : Icon(icon, size: 18, color: g.g700),
              prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 44),
              suffixIcon: suffix,
              suffixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              enabledBorder: line(error != null ? g.red : g.border),
              disabledBorder: line(g.border),
              focusedBorder: line(error != null ? g.red : g.g700),
            ),
          ),
          if (error != null || help != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(error ?? help!, style: sans(13, color: error != null ? g.red : g.muted)),
            ),
        ],
      ),
    );
  }
}

class GSwitch extends StatelessWidget {
  const GSwitch(this.value, this.onChanged, {super.key, this.label});
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return MergeSemantics(
      child: Semantics(
        toggled: value,
        child: Press(
          label: label,
          onTap: onChanged == null ? null : () => onChanged!(!value),
          child: SizedBox(
            height: 44,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 40,
                height: 24,
                padding: const EdgeInsets.all(2),
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                decoration: BoxDecoration(
                  color: value ? (g.accent == g.fg ? const Color(0xFF0072F5) : g.accent) : g.g300,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pill chips for choosing one or several short options.
class Chips<T> extends StatelessWidget {
  const Chips({super.key, required this.options, required this.selected, required this.onTap});
  final Map<T, String> options;
  final Set<T> selected;
  final ValueChanged<T> onTap;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final e in options.entries)
          Semantics(
            selected: selected.contains(e.key),
            child: Press(
              onTap: () => onTap(e.key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: selected.contains(e.key) ? g.fg : g.bg1,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: selected.contains(e.key) ? g.fg : g.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      e.value,
                      style: sans(13, w: FontWeight.w500, color: selected.contains(e.key) ? g.bg1 : g.muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A segmented control whose thumb slides to the chosen option.
class Segments<T> extends StatelessWidget {
  const Segments({super.key, required this.options, required this.value, required this.onTap});
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onTap;
  @override
  Widget build(BuildContext context) {
    final g = context.g, keys = options.keys.toList(), n = keys.length;
    final i = keys.indexOf(value);
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: g.g100, borderRadius: BorderRadius.circular(12)),
      child: Stack(
        children: [
          if (i >= 0)
            AnimatedAlign(
              duration: Duration(milliseconds: still(context) ? 0 : 240),
              curve: swift,
              alignment: Alignment(n == 1 ? 0 : -1 + 2 * i / (n - 1), 0),
              child: FractionallySizedBox(
                widthFactor: 1 / n,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: g.dark ? g.g300 : g.bg1,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: g.border),
                  ),
                ),
              ),
            ),
          Row(
            children: [
              for (final e in options.entries)
                Expanded(
                  child: Semantics(
                    selected: e.key == value,
                    child: Press(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onTap(e.key);
                      },
                      child: Center(
                        child: Text(
                          e.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(13, w: FontWeight.w500, color: e.key == value ? g.fg : g.muted),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Tab strip whose underline slides to the chosen tab.
class GTabs extends StatefulWidget {
  const GTabs({super.key, required this.tabs, required this.index, required this.onTap});
  final List<String> tabs;
  final int index;
  final ValueChanged<int> onTap;
  @override
  State<GTabs> createState() => _GTabsState();
}

class _GTabsState extends State<GTabs> {
  late var _keys = [for (final _ in widget.tabs) GlobalKey()];
  final _row = GlobalKey();
  (double, double)? _bar;

  void _measure() {
    if (!mounted) return;
    final tab = _keys[widget.index].currentContext, row = _row.currentContext?.findRenderObject() as RenderBox?;
    final box = tab?.findRenderObject() as RenderBox?;
    if (box == null || row == null || !box.hasSize) return;
    final next = (box.localToGlobal(Offset.zero, ancestor: row).dx, box.size.width);
    if (next != _bar) setState(() => _bar = next);
  }

  @override
  void didUpdateWidget(GTabs old) {
    super.didUpdateWidget(old);
    if (old.tabs.length != widget.tabs.length) _keys = [for (final _ in widget.tabs) GlobalKey()];
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: g.border)),
      ),
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Stack(
          children: [
            Row(
              key: _row,
              children: [
                for (final (i, t) in widget.tabs.indexed)
                  Semantics(
                    selected: i == widget.index,
                    child: Press(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        widget.onTap(i);
                        Scrollable.ensureVisible(
                          _keys[i].currentContext!,
                          alignment: .5,
                          duration: const Duration(milliseconds: 260),
                          curve: swift,
                        );
                      },
                      child: Container(
                        key: _keys[i],
                        height: 44,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 180),
                          style: sans(14, w: FontWeight.w500, color: i == widget.index ? g.fg : g.muted),
                          child: Text(t),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (_bar != null)
              AnimatedPositioned(
                duration: Duration(milliseconds: still(context) ? 0 : 260),
                curve: swift,
                left: _bar!.$1 + 12,
                width: _bar!.$2 - 24,
                bottom: 0,
                height: 2,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: g.fg, borderRadius: BorderRadius.circular(2)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.height = 16, this.width = double.infinity, this.radius = 6});
  final double height, width, radius;
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => Container(
        height: widget.height,
        width: widget.width,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.height > 40 ? g.radius : widget.radius),
          gradient: LinearGradient(
            begin: Alignment(-3 + 4 * _c.value, -.3),
            end: Alignment(-1 + 4 * _c.value, .3),
            colors: [g.g100, g.g300, g.g100],
          ),
        ),
      ),
    );
  }
}

class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 4, this.height = 104});
  final int count;
  final double height;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < count; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Skeleton(height: height, radius: 14),
        ),
    ],
  );
}

class Empty extends StatelessWidget {
  const Empty({super.key, required this.icon, required this.title, this.text, this.action});
  final IconData icon;
  final String title;
  final String? text;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return GCard(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Column(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: g.border),
            ),
            child: Icon(icon, size: 22, color: g.muted),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: sans(15, w: FontWeight.w600, color: g.fg),
          ),
          if (text != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                text!,
                textAlign: TextAlign.center,
                style: sans(14, color: g.muted),
              ),
            ),
          if (action != null) Padding(padding: const EdgeInsets.only(top: 20), child: action),
        ],
      ),
    );
  }
}

class Note extends StatelessWidget {
  const Note(this.text, {super.key, this.color, this.icon, this.action});
  final String text;
  final Color? color;
  final IconData? icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final c = color ?? g.muted;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color == null ? g.bg1 : c.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color == null ? g.border : c.withValues(alpha: .35)),
      ),
      child: Row(
        children: [
          Icon(icon ?? LucideIcons.info, size: 16, color: c),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: sans(13, color: color == null ? g.muted : c)),
          ),
          ?action,
        ],
      ),
    );
  }
}

class ErrorNote extends StatelessWidget {
  const ErrorNote(this.error, {super.key, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) {
    final e = error;
    final offline = e is ApiException && e.offline;
    return Note(
      messageOf(e),
      color: offline ? context.g.amber : context.g.red,
      icon: offline ? LucideIcons.wifiOff : LucideIcons.circleAlert,
      action: onRetry == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(left: 8),
              child: GButton('Retry', small: true, onTap: onRetry),
            ),
    );
  }
}

String messageOf(Object e) => e is ApiException ? e.message : 'Something went wrong. Try again.';

// ---------------------------------------------------------------- actions

OverlayEntry? _toast;
Timer? _toastTimer;

/// Shown on the root overlay so it stays visible above sheets.
void toast(BuildContext context, String text, {bool error = false}) {
  final g = context.g;
  hideToast();
  final overlay = Overlay.of(context, rootOverlay: true);
  _toast = OverlayEntry(
    builder: (c) => Positioned(
      left: 16,
      right: 16,
      bottom: MediaQuery.viewPaddingOf(c).bottom + MediaQuery.viewInsetsOf(c).bottom + 76,
      child: IgnorePointer(
        child: Semantics(
          liveRegion: true,
          child: Center(
            child: Reveal(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                decoration: BoxDecoration(color: error ? g.redFill : g.fg, borderRadius: BorderRadius.circular(12)),
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: sans(
                    14,
                    w: FontWeight.w500,
                    color: error ? Colors.white : g.bg1,
                  ).copyWith(decoration: TextDecoration.none),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(_toast!);
  _toastTimer = Timer(Duration(seconds: error ? 5 : 2), hideToast);
}

void hideToast() {
  _toastTimer?.cancel();
  _toast?.remove();
  _toast = null;
}

Future<void> copy(BuildContext context, String value, [String what = 'Copied to clipboard']) async {
  await Clipboard.setData(ClipboardData(text: value));
  HapticFeedback.selectionClick();
  if (context.mounted) toast(context, what);
}

Future<void> openUrl(BuildContext context, String url) async {
  final u = Uri.tryParse(url.startsWith('http') ? url : 'https://$url');
  if (u == null || u.scheme != 'https' && u.scheme != 'http') return;
  var ok = false;
  try {
    ok = await launchUrl(u, mode: LaunchMode.externalApplication);
  } on PlatformException {
    ok = false;
  }
  if (!ok && context.mounted) toast(context, 'No browser could open that link', error: true);
}

/// A bottom sheet with the standard header.
Future<T?> sheet<T>(BuildContext context, String title, Widget Function(BuildContext) body, {String? description}) {
  final g = context.g;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: g.bg1,
    barrierColor: Colors.black.withValues(alpha: g.dark ? .65 : .4),
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      side: BorderSide(color: g.border),
    ),
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: g.g500, borderRadius: BorderRadius.circular(9)),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: sans(20, w: FontWeight.w600, color: g.fg),
              ),
              if (description != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(description, style: sans(14, color: g.muted)),
                ),
              const SizedBox(height: 20),
              body(c),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A sheet whose main button runs [run], shows failures inline, and only closes on success.
class ActionForm extends StatefulWidget {
  const ActionForm({
    super.key,
    required this.button,
    required this.run,
    this.children = const [],
    this.kind = Kind.primary,
    this.enabled = true,
    this.secondary,
  });
  final String button;
  final Future<Object?> Function() run;
  final List<Widget> children;
  final Kind kind;
  final bool enabled;
  final Widget? secondary;
  @override
  State<ActionForm> createState() => _ActionFormState();
}

class _ActionFormState extends State<ActionForm> {
  bool _busy = false;
  Object? _error;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.run();
      HapticFeedback.lightImpact();
      if (mounted) Navigator.pop(context, r ?? true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final c in widget.children) Padding(padding: const EdgeInsets.only(bottom: 16), child: c),
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 16), child: ErrorNote(_error!)),
        GButton(widget.button, kind: widget.kind, expand: true, busy: _busy, onTap: widget.enabled ? _go : null),
        if (widget.secondary != null) Padding(padding: const EdgeInsets.only(top: 8), child: widget.secondary),
      ],
    ),
  );
}

/// Confirms, runs, and reports. [typeToConfirm] guards the irreversible ones.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String button,
  required Future<Object?> Function() run,
  String? done,
  bool danger = false,
  String? typeToConfirm,
}) async {
  final typed = TextEditingController();
  final ok = await sheet<Object>(
    context,
    title,
    (_) => ListenableBuilder(
      listenable: typed,
      builder: (_, _) => ActionForm(
        button: button,
        kind: danger ? Kind.danger : Kind.primary,
        enabled: typeToConfirm == null || typed.text.trim() == typeToConfirm,
        run: run,
        children: [
          if (typeToConfirm != null)
            GInput(controller: typed, label: 'Type $typeToConfirm to confirm', hint: typeToConfirm),
        ],
      ),
    ),
    description: text,
  );
  if (ok != null && done != null && context.mounted) toast(context, done);
  return ok != null;
}

class MenuAction {
  const MenuAction(this.icon, this.label, this.onTap, {this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;
}

Future<void> menu(BuildContext context, String title, List<MenuAction> actions) => sheet<void>(
  context,
  title,
  (c) => Column(
    children: [
      for (final a in actions)
        Press(
          onTap: () {
            Navigator.pop(c);
            a.onTap();
          },
          child: SizedBox(
            height: 50,
            child: Row(
              children: [
                Icon(a.icon, size: 18, color: a.danger ? context.g.red : context.g.muted),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(a.label, style: sans(15, color: a.danger ? context.g.red : context.g.fg)),
                ),
              ],
            ),
          ),
        ),
    ],
  ),
);

/// Picks one of [options]; long lists get a filter box.
Future<T?> pick<T>(BuildContext context, String title, Map<T, String> options, {T? selected}) {
  final q = TextEditingController();
  return sheet<T>(
    context,
    title,
    (c) => ListenableBuilder(
      listenable: q,
      builder: (_, _) => Column(
        children: [
          if (options.length > 8) ...[
            GInput(controller: q, icon: LucideIcons.search, hint: 'Search…'),
            const SizedBox(height: 8),
          ],
          for (final e in options.entries.where((e) => e.value.toLowerCase().contains(q.text.toLowerCase())))
            Press(
              onTap: () => Navigator.pop(c, e.key),
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        e.value,
                        overflow: TextOverflow.ellipsis,
                        style: sans(15, color: context.g.fg),
                      ),
                    ),
                    if (e.key == selected) Icon(LucideIcons.check, size: 18, color: context.g.fg),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Looks like an input, opens a picker.
class SelectField extends StatelessWidget {
  const SelectField({super.key, this.label, required this.value, required this.onTap, this.help});
  final String? label, help;
  final String value;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(label!, style: sans(13, color: g.muted)),
          ),
        Press(
          onTap: onTap,
          label: label,
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: g.bg1,
              borderRadius: BorderRadius.circular(g.radius < 10 ? g.radius : 12),
              border: Border.all(color: g.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sans(15, color: g.fg),
                  ),
                ),
                Icon(LucideIcons.chevronDown, size: 16, color: g.g700),
              ],
            ),
          ),
        ),
        if (help != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(help!, style: sans(13, color: g.muted)),
          ),
      ],
    );
  }
}
