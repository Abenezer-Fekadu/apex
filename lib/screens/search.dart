import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';
import 'access.dart';
import 'appearance.dart';
import 'billing.dart';
import 'config_store.dart';
import 'deployment.dart';
import 'domains.dart';
import 'new_project.dart';
import 'project.dart';
import 'shared_env.dart';

/// Finds projects, deployments, domains and the app's own screens in the open scope.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _text = TextEditingController();
  Timer? _wait;
  int _turn = 0;
  bool _busy = false;
  Object? _error;
  List<Json> _projects = const [], _domains = const [];
  List<Deployment> _deployments = const [];

  /// Loaded once: Vercel cannot search these, so the newest hundred are searched here.
  Future<(List<Json>, List<Deployment>)>? _rest;

  @override
  void dispose() {
    _wait?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<(List<Json>, List<Deployment>)> _loadRest(Api api) async {
    final (d, r) = await (
      // A token that may not read domains can still search the rest.
      api
          .get('/v5/domains', query: {'limit': 100})
          .then<List<Json>>((r) => listOf(r['domains']))
          .catchError((Object _) => <Json>[], test: (e) => e is ApiException && !e.offline),
      api.get('/v7/deployments', query: {'limit': 100}),
    ).wait;
    return (d, listOf(r['deployments']).map(Deployment.new).toList());
  }

  void _changed(String _) {
    _wait?.cancel();
    setState(() {});
    if (_text.text.trim().length < 2) return;
    _wait = Timer(const Duration(milliseconds: 250), _go);
  }

  Future<void> _go() async {
    final q = _text.text.trim().toLowerCase(), turn = ++_turn, api = session.api!;
    setState(() => _busy = true);
    try {
      final (p, rest) = await (
        api.get('/v10/projects', query: {'limit': 8, 'search': q}),
        _rest ??= _loadRest(api),
      ).wait;
      if (!mounted || turn != _turn) return;
      bool has(Object? s) => '${s ?? ''}'.toLowerCase().contains(q);
      setState(() {
        _error = null;
        _projects = listOf(p['projects']);
        _domains = rest.$1.where((d) => has(d['name'])).take(6).toList();
        _deployments = rest.$2
            .where((d) => has(d.title) || has(d.name) || has(d.url) || has(d.branch) || has(d.id))
            .take(12)
            .toList();
      });
    } catch (e) {
      _rest = null;
      final first = e is ParallelWaitError ? (e.errors as (AsyncError?, AsyncError?)) : null;
      if (mounted && turn == _turn) setState(() => _error = first?.$1?.error ?? first?.$2?.error ?? e);
    } finally {
      if (mounted && turn == _turn) setState(() => _busy = false);
    }
  }

  List<(IconData, String, String, Widget)> get _screens {
    final s = session.scope!, team = s.id != null;
    return [
      (LucideIcons.plus, 'New project', 'import repository deploy template', const NewProjectScreen()),
      (
        LucideIcons.globe,
        'Domains',
        'dns nameservers',
        Screen(title: 'Domains', subtitle: s.name, body: const DomainsTab()),
      ),
      (LucideIcons.receipt, 'Usage and billing', 'cost invoice spend plan', const BillingScreen()),
      (LucideIcons.braces, 'Global Config', 'edge config store', const ConfigStoresScreen()),
      (LucideIcons.blocks, 'Integrations', 'marketplace database', const IntegrationsScreen()),
      (LucideIcons.keySquare, 'API tokens', 'access security revoke', const TokensScreen()),
      if (team) ...[
        (LucideIcons.keyRound, 'Shared variables', 'environment env secret', const SharedEnvScreen()),
        (LucideIcons.webhook, 'Webhooks', 'events', const WebhooksScreen()),
        (LucideIcons.cable, 'Drains', 'logs export datadog', const DrainsScreen()),
        (LucideIcons.users, 'Members', 'team invite role people', MembersScreen(s)),
      ],
      (LucideIcons.palette, 'Appearance', 'theme dark light accent', const AppearanceScreen()),
      (LucideIcons.bell, 'Notifications and widgets', 'alerts battery', const NotificationsScreen()),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g, q = _text.text.trim().toLowerCase(), typed = q.length >= 2;
    final screens = _screens.where((s) => q.isEmpty || '${s.$2} ${s.$3}'.toLowerCase().contains(q)).toList();
    final nothing =
        typed && !_busy && _error == null && [..._projects, ..._domains, ..._deployments, ...screens].isEmpty;
    return Screen(
      title: 'Search',
      subtitle: session.scope!.name,
      body: Body(
        children: [
          GInput(
            controller: _text,
            icon: LucideIcons.search,
            hint: 'Projects, deployments, domains, settings',
            autofocus: true,
            onChanged: _changed,
            suffix: _busy ? const Padding(padding: EdgeInsets.all(14), child: Spinner(size: 16)) : null,
          ),
          if (_error != null && typed) ...[const SizedBox(height: 12), ErrorNote(_error!, onRetry: _go)],
          if (typed && _projects.isNotEmpty) ...[
            const Section('Projects'),
            GList(
              children: [
                for (final p in _projects)
                  Row2(
                    '${p['name']}',
                    subtitle: p['framework'] == null ? null : frameworkName('${p['framework']}'),
                    leading: Tile('${p['name']}', size: 28),
                    onTap: () => push<void>(context, ProjectScreen(id: '${p['id']}', name: '${p['name']}')),
                  ),
              ],
            ),
          ],
          if (typed && _deployments.isNotEmpty) ...[
            const Section('Deployments'),
            GList(
              children: [
                for (final d in _deployments)
                  Row2(
                    d.title,
                    subtitle: '${d.name}  ·  ${ago(d.created)}',
                    leading: StatusDot(d.state),
                    onTap: () => push<void>(context, DeploymentScreen(id: d.id, seed: d)),
                  ),
              ],
            ),
          ],
          if (typed && _domains.isNotEmpty) ...[
            const Section('Domains'),
            GList(
              children: [
                for (final d in _domains)
                  Row2(
                    '${d['name']}',
                    leading: Icon(LucideIcons.globe, size: 18, color: g.muted),
                    onTap: () => push<void>(context, DomainScreen(d)),
                  ),
              ],
            ),
          ],
          if (screens.isNotEmpty) ...[
            Section(q.isEmpty ? 'Go to' : 'Screens'),
            GList(
              children: [
                for (final (icon, title, _, page) in screens)
                  Row2(
                    title,
                    leading: Icon(icon, size: 18, color: g.muted),
                    onTap: () => push<void>(context, page),
                  ),
              ],
            ),
          ],
          if (nothing)
            Empty(
              icon: LucideIcons.search,
              title: 'Nothing found for "$q"',
              text: 'Deployments are searched among the newest hundred.',
            ),
        ],
      ),
    );
  }
}
