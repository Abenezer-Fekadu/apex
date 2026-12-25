import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/session.dart';
import '../core/theme.dart';
import 'ui.dart';

/// Set once in main() (and by tests).
late Session session;

/// Owns a query for as long as it is on screen.
class Watch<Q extends Query> extends StatefulWidget {
  const Watch({super.key, required this.create, required this.builder});
  final Q Function() create;
  final Widget Function(BuildContext, Q) builder;
  @override
  State<Watch<Q>> createState() => _WatchState<Q>();
}

class _WatchState<Q extends Query> extends State<Watch<Q>> {
  late final Q q = widget.create();
  @override
  void initState() {
    super.initState();
    q;
  }

  @override
  void dispose() {
    q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: q, builder: (c, _) => widget.builder(c, q));
}

/// Standard scrolling body: pull to refresh, page gutter, optional load-more.
class Body extends StatelessWidget {
  const Body({super.key, required this.children, this.onRefresh, this.onEnd, this.storageKey, this.top = 16});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final VoidCallback? onEnd;
  final String? storageKey;
  final double top;

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    Widget list = ListView(
      key: storageKey == null ? null : PageStorageKey(storageKey),
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(gutter, top, gutter, 32 + MediaQuery.paddingOf(context).bottom),
      children: children,
    );
    if (onEnd != null) {
      list = NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.depth == 0 && n.metrics.extentAfter < 500) onEnd!();
          return false;
        },
        child: list,
      );
    }
    // Keep line lengths sensible on tablets and desktop.
    list = Center(
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: list),
    );
    return onRefresh == null
        ? list
        : RefreshIndicator(color: g.fg, backgroundColor: g.g200, strokeWidth: 2, onRefresh: onRefresh!, child: list);
  }
}

/// A pushed screen: back button, title, actions, optional strip below.
class Screen extends StatelessWidget {
  const Screen({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.below,
    this.subtitle,
  });
  final String title;
  final String? subtitle;
  final Widget body;
  final List<Widget> actions;
  final Widget? below;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            SizedBox(
              height: 56,
              child: Row(
                children: [
                  const SizedBox(width: 4),
                  IconBtn(LucideIcons.arrowLeft, label: 'Back', onTap: () => Navigator.maybePop(context)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(16, w: FontWeight.w600, color: g.fg, height: 1.25),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sans(12, color: g.muted, height: 1.25),
                          ),
                      ],
                    ),
                  ),
                  ...actions,
                  const SizedBox(width: 8),
                ],
              ),
            ),
            below ?? const Hairline(),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

Future<T?> push<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));

/// The banner above cached content, or the full error when there is nothing cached.
List<Widget> queryState(Query q, {required Widget skeleton}) => [
  if (q.error != null)
    Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ErrorNote(q.error!, onRetry: q.refresh),
    ),
  if (q.data == null && q.error == null) skeleton,
];

/// Branch + short commit line used across the app.
class GitLine extends StatelessWidget {
  const GitLine(this.d, {super.key, this.time = true});
  final Deployment d;
  final bool time;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final style = sans(13, color: g.muted);
    return Row(
      children: [
        if (time) Text(ago(d.created), style: style),
        if (d.branch != null) ...[
          if (time) Text(' on ', style: style),
          Icon(LucideIcons.gitBranch, size: 13, color: g.muted),
          const SizedBox(width: 4),
          Flexible(
            child: Text(d.branch!, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
          ),
        ],
      ],
    );
  }
}

class DeploymentRow extends StatelessWidget {
  const DeploymentRow(this.d, {super.key, required this.onTap, this.showProject = false, this.current = false});
  final Deployment d;
  final VoidCallback onTap;
  final bool showProject, current;
  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final time = d.readyAt != null && d.buildingAt != null ? duration(d.readyAt! - d.buildingAt!) : null;
    return Press(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                StatusDot(d.state),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    d.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sans(14, w: FontWeight.w500, color: g.fg),
                  ),
                ),
                const SizedBox(width: 8),
                if (current)
                  Badge2('Current', color: g.blue)
                else if (d.environment != 'Preview')
                  Badge2(d.environment),
              ],
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 20),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        if (showProject) ...[
                          Flexible(
                            child: Text(
                              d.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: sans(13, w: FontWeight.w500, color: g.fg),
                            ),
                          ),
                          Text('  ·  ', style: sans(13, color: g.g500)),
                        ],
                        Flexible(flex: 2, child: GitLine(d)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(d.ready && time != null ? time : stateLabel(d.state), style: sans(13, color: g.muted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Deployment lists refresh quickly while something is building.
Duration? deploymentPoll(List<Json> items) =>
    items.any((d) => Deployment(d).active) ? const Duration(seconds: 5) : const Duration(seconds: 45);

PagedQuery deploymentsQuery({String? projectId, String? target, String? state, String? branch, int limit = 20}) {
  final api = session.api!;
  return PagedQuery(
    session.cache,
    'deployments:${projectId ?? 'all'}:${target ?? ''}:${state ?? ''}:${branch ?? ''}:$limit',
    (until) async {
      final r = await api.get(
        '/v7/deployments',
        query: {
          'projectId': projectId,
          'target': target,
          'state': state,
          'branch': branch,
          'limit': limit,
          'until': until,
        },
      );
      return {'items': r['deployments'], 'next': r['pagination']?['next']};
    },
    idOf: (d) => Deployment(d).id,
    disk: target == null && state == null && branch == null,
    poll: deploymentPoll,
  );
}
