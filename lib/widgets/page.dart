import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/watcher.dart';
import 'glow.dart';
import 'motion.dart';
import 'ui.dart';

/// Set once in main() (and by tests).
late Session session;
late Watcher watcher;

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

/// Standard scrolling body: pull to refresh, page gutter, optional load-more, and content that settles in.
class Body extends StatefulWidget {
  const Body({super.key, required this.children, this.onRefresh, this.onEnd, this.storageKey, this.top = 16});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final VoidCallback? onEnd;
  final String? storageKey;
  final double top;
  @override
  State<Body> createState() => _BodyState();
}

class _BodyState extends State<Body> {
  /// Only rows that appear right after content arrives animate, not every row scrolled into view.
  DateTime _fresh = DateTime.now();

  @override
  void didUpdateWidget(Body old) {
    super.didUpdateWidget(old);
    if (old.children.length < 6 && widget.children.length != old.children.length) _fresh = DateTime.now();
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    Widget list = ListView.builder(
      key: widget.storageKey == null ? null : PageStorageKey(widget.storageKey),
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(gutter, widget.top, gutter, 32 + MediaQuery.paddingOf(context).bottom),
      itemCount: widget.children.length,
      itemBuilder: (_, i) => Reveal(
        key: widget.children[i].key,
        index: i,
        play: DateTime.now().difference(_fresh).inMilliseconds < 400,
        child: widget.children[i],
      ),
    );
    if (widget.onEnd != null) {
      list = NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.depth == 0 && n.metrics.extentAfter < 500) widget.onEnd!();
          return false;
        },
        child: list,
      );
    }
    // Keep line lengths sensible on tablets and desktop.
    list = Center(
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: list),
    );
    return widget.onRefresh == null
        ? list
        : RefreshIndicator(
            color: g.fg,
            backgroundColor: g.g200,
            strokeWidth: 2,
            onRefresh: widget.onRefresh!,
            child: list,
          );
  }
}

/// A pushed screen: back button, title, actions, optional strip below.
class Screen extends StatefulWidget {
  const Screen({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.below,
    this.subtitle,
    this.leading,
    this.light,
    this.fade = true,
  });
  final String title;

  /// Colours of the light behind the top of the screen.
  final (Color, Color)? light;
  final String? subtitle;
  final Widget body;
  final List<Widget> actions;
  final Widget? below, leading;

  /// Whether [body] scrolls under the header.
  final bool fade;
  @override
  State<Screen> createState() => _ScreenState();
}

/// Lets part of a screen take all of it: the header, tabs and Android's bars go away until it is left.
class FullScreen extends InheritedNotifier<ValueNotifier<bool>> {
  const FullScreen({super.key, required super.notifier, required super.child});
  static ValueNotifier<bool>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FullScreen>()?.notifier;
}

class _ScreenState extends State<Screen> {
  final _full = ValueNotifier(false);

  /// Before Android 10 there is no edge-to-edge mode, so the bars are asked for by name first.
  static void _bars() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void initState() {
    super.initState();
    _full.addListener(() {
      _full.value ? SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky) : _bars();
      setState(() {});
    });
  }

  @override
  void dispose() {
    if (_full.value) _bars();
    _full.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Screen(:title, :light, :subtitle, :body, :actions, :below, :leading, :fade) = widget;
    final g = context.g;
    final content = SafeArea(
      bottom: false,
      child: Column(
        children: [
          Expand(
            open: !_full.value,
            child: SizedBox(
              height: 64,
              child: Row(
                children: [
                  const SizedBox(width: 4),
                  IconBtn(LucideIcons.arrowLeft, label: 'Back', onTap: () => Navigator.maybePop(context)),
                  const SizedBox(width: 4),
                  if (leading != null) ...[leading, const SizedBox(width: 10)],
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(19, w: FontWeight.w500, color: g.fg, height: 1.25),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle,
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
          ),
          if (below != null) Expand(open: !_full.value, child: below),
          Expanded(
            child: FullScreen(
              notifier: _full,
              child: fade ? TopFade(child: body) : body,
            ),
          ),
        ],
      ),
    );
    return PopScope(
      canPop: !_full.value,
      onPopInvokedWithResult: (left, _) {
        if (!left) _full.value = false;
      },
      child: Scaffold(
        body: light == null ? content : Ambient(colors: light, child: content),
      ),
    );
  }
}

Future<T?> push<T>(BuildContext context, Widget page) => Navigator.of(context).push<T>(GrowRoute(page));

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
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: g.compact ? 9 : 14),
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
