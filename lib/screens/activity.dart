import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';

class ActivityTab extends StatelessWidget {
  const ActivityTab({super.key});

  @override
  Widget build(BuildContext context) => Watch<PagedQuery>(
    create: () {
      final api = session.api!;
      const size = 30;
      return PagedQuery(session.cache, 'activity', (until) async {
        final r = await api.get('/v3/events', query: {'limit': size, 'until': until});
        final events = listOf(r['events']);
        // This endpoint has no pagination object: continue from the oldest event.
        final next = events.length < size
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                (events.last['createdAt'] as num).toInt() - 1,
                isUtc: true,
              ).toIso8601String();
        return {'items': events, 'next': next};
      }, idOf: (e) => '${e['id']}');
    },
    builder: (context, q) => Body(
      storageKey: 'activity',
      onRefresh: q.refresh,
      onEnd: q.loadMore,
      children: [
        ...queryState(q, skeleton: const SkeletonList(count: 8, height: 56)),
        if (q.data != null && q.items.isEmpty) const Empty(icon: LucideIcons.activity, title: 'No activity yet'),
        for (final e in q.items) _Event(e),
        if (q.loadingMore)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: Spinner()),
          ),
      ],
    ),
  );
}

class _Event extends StatelessWidget {
  const _Event(this.e);
  final Json e;

  /// Vercel marks the names inside the sentence; those are shown stronger.
  List<TextSpan> _spans(Geist g) {
    final text = '${e['text'] ?? ''}';
    final marks = listOf(e['entities'])..sort((a, b) => (a['start'] as num).compareTo(b['start'] as num));
    final out = <TextSpan>[];
    var at = 0;
    for (final m in marks) {
      final s = (m['start'] as num).toInt(), t = (m['end'] as num).toInt();
      if (s < at || t > text.length || t <= s) continue;
      if (s > at) out.add(TextSpan(text: text.substring(at, s)));
      out.add(
        TextSpan(
          text: text.substring(s, t),
          style: sans(14, w: FontWeight.w500, color: g.fg),
        ),
      );
      at = t;
    }
    if (at < text.length) out.add(TextSpan(text: text.substring(at)));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final user = e['user'] is Map ? e['user'] as Map : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Avatar(hash: user?['avatar'] as String?, seed: '${user?['username'] ?? e['userId'] ?? 'vercel'}', size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(children: _spans(g)),
              style: sans(14, color: g.muted, height: 1.45),
            ),
          ),
          const SizedBox(width: 12),
          Text(ago(e['createdAt'] as num?), style: sans(12, color: g.g700)),
        ],
      ),
    );
  }
}
