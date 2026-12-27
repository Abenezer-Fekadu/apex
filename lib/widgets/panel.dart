import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/query.dart';
import '../core/theme.dart';
import 'page.dart';
import 'glow.dart';
import 'ui.dart';

/// Time ranges for charts, with the bucket each is drawn in.
enum Range {
  hour('1h', 'last hour', Duration(hours: 1), Duration(minutes: 1)),
  day('24h', 'last 24 hours', Duration(days: 1), Duration(hours: 1)),
  week('7d', 'last 7 days', Duration(days: 7), Duration(days: 1)),
  month('30d', 'last 30 days', Duration(days: 30), Duration(days: 1)),
  quarter('90d', 'last 90 days', Duration(days: 90), Duration(days: 1));

  const Range(this.label, this.words, this.span, this.step);
  final String label, words;
  final Duration span, step;

  /// Whole buckets ending now, so the first bar is never a partial one.
  (DateTime, DateTime) window([int back = 0]) {
    final size = step.inMilliseconds;
    final now = DateTime.now().toUtc();
    final last = (now.millisecondsSinceEpoch ~/ size + 1) * size;
    final from = DateTime.fromMillisecondsSinceEpoch(last - span.inMilliseconds, isUtc: true);
    if (back == 0) return (from, now);
    // The earlier window stops at the same point as this one, so an unfinished day is compared with a like part.
    return (from.subtract(span * back), now.subtract(span * back));
  }
}

String iso(DateTime t) => t.toUtc().toIso8601String().replaceFirst(RegExp(r'\.\d+Z$'), '.000Z');

class RangePicker extends StatelessWidget {
  const RangePicker(
    this.value,
    this.onTap, {
    super.key,
    this.options = const [Range.day, Range.week, Range.month, Range.quarter],
  });
  final Range value;
  final ValueChanged<Range> onTap;
  final List<Range> options;
  @override
  Widget build(BuildContext context) =>
      Segments<Range>(options: {for (final r in options) r: r.label}, value: value, onTap: onTap);
}

/// Loads one thing and draws it, or explains why it cannot be shown. [feature] names it in that explanation.
class Panel<T> extends StatelessWidget {
  const Panel({
    super.key,
    required this.cacheKey,
    required this.load,
    required this.builder,
    this.height = 200,
    this.needs,
    this.poll,
  });
  final String cacheKey;
  final Future<T> Function(Api api) load;
  final Widget Function(BuildContext, T, Query<T>) builder;
  final double height;
  final Duration? poll;

  /// What the plan or role must include, shown when Vercel refuses.
  final String? needs;

  @override
  Widget build(BuildContext context) => Watch<Query<T>>(
    key: ValueKey(cacheKey),
    create: () {
      final api = session.api!;
      return Query<T>(session.cache, cacheKey, () => load(api), poll: poll == null ? null : (_) => poll);
    },
    builder: (context, q) {
      final d = q.data, e = q.error;
      if (d != null) return builder(context, d, q);
      if (e == null) return Skeleton(height: height, radius: 14);
      return refused(e) && needs != null ? Locked(needs!, detail: messageOf(e)) : ErrorNote(e, onRetry: q.refresh);
    },
  );
}

/// Vercel answered, but this plan or token may not have it.
bool refused(Object e) => e is ApiException && !e.invalidToken && const {402, 403}.contains(e.status);

class Locked extends StatelessWidget {
  const Locked(this.text, {super.key, this.detail});
  final String text;
  final String? detail;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return GCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.lock, size: 18, color: g.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: sans(14, color: g.fg)),
                if (detail != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Vercel said: $detail', style: sans(12, color: g.muted)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A one-tap change with feedback.
Future<void> act(BuildContext context, Future<Object?> Function() run, {String done = 'Saved'}) async {
  try {
    await run();
    if (context.mounted) toast(context, done);
  } catch (e) {
    if (context.mounted) toast(context, messageOf(e), error: true);
  }
}

/// A row that opens another screen.
class NavRow extends StatelessWidget {
  const NavRow(this.icon, this.title, {super.key, this.subtitle, this.trailing, required this.onTap, this.tint});
  final Color? tint;
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return Row2(
      title,
      subtitle: subtitle,
      leading: tint != null && g.card == 'glow' ? HubIcon(icon, tint!) : Icon(icon, size: 19, color: g.muted),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailing != null) ...[trailing!, const SizedBox(width: 8)],
          Icon(LucideIcons.chevronRight, size: 17, color: g.g700),
        ],
      ),
      onTap: onTap,
    );
  }
}
