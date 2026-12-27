import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';
import 'deployment.dart';
import 'project.dart';

const _providers = {'github': 'GitHub', 'gitlab': 'GitLab', 'bitbucket': 'Bitbucket'};

/// Step 1: choose a repository Vercel can already see.
class NewProjectScreen extends StatefulWidget {
  const NewProjectScreen({super.key});
  @override
  State<NewProjectScreen> createState() => _NewProjectScreenState();
}

class _NewProjectScreenState extends State<NewProjectScreen> {
  String _provider = 'github', _term = '';
  Json? _space;
  final _search = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Screen(
    title: 'New project',
    body: Watch<Query<List<dynamic>>>(
      key: ValueKey(_provider),
      create: () {
        final api = session.api!, p = _provider;
        return Query<List<dynamic>>(session.cache, 'git:$p', () async {
          try {
            // Git accounts belong to the user, and Vercel refuses this request when it names a team.
            return listOf(await api.get('/v1/integrations/git-namespaces', query: {'provider': p}, scoped: false));
          } on ApiException catch (e) {
            if (!e.forbidden || e.invalidToken) rethrow;
            // A token limited to one team may not read the user's Git accounts, but can still search repositories.
            return [
              {'slug': 'All repositories'},
            ];
          }
        });
      },
      builder: (context, spaces) {
        final all = listOf(spaces.data);
        final space = all.where((s) => s['id'] == _space?['id']).firstOrNull ?? all.firstOrNull;
        return Body(
          onRefresh: spaces.refresh,
          children: [
            Text(
              'Import a Git repository',
              style: sans(20, w: FontWeight.w600, color: context.g.fg),
            ),
            const SizedBox(height: 16),
            Chips<String>(
              options: _providers,
              selected: {_provider},
              onTap: (p) => setState(() {
                _provider = p;
                _space = null;
              }),
            ),
            const SizedBox(height: 16),
            ...queryState(spaces, skeleton: const SkeletonList(count: 5, height: 56)),
            if (spaces.data != null && space == null)
              Empty(
                icon: LucideIcons.gitBranch,
                title: '${_providers[_provider]} is not connected',
                text: 'Connect it to your Vercel account once in the browser, then pull to refresh.',
                action: GButton('Connect on vercel.com', onTap: () => openUrl(context, 'https://vercel.com/new')),
              ),
            if (space != null) ...[
              SelectField(
                value: '${space['slug'] ?? space['name']}',
                onTap: () async {
                  final v = await pick<String>(context, 'Git account', {
                    for (final s in all) '${s['id']}': '${s['slug'] ?? s['name']}',
                  }, selected: '${space['id']}');
                  if (v != null && mounted) setState(() => _space = all.firstWhere((s) => '${s['id']}' == v));
                },
              ),
              const SizedBox(height: 8),
              GInput(
                controller: _search,
                icon: LucideIcons.search,
                hint: 'Search repositories…',
                onChanged: (v) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 300), () => setState(() => _term = v.trim()));
                },
              ),
              const SizedBox(height: 16),
              _Repos(key: ValueKey('$_provider/${space['id']}/$_term'), provider: _provider, space: space, term: _term),
            ],
          ],
        );
      },
    ),
  );
}

class _Repos extends StatelessWidget {
  const _Repos({super.key, required this.provider, required this.space, required this.term});
  final String provider, term;
  final Json space;
  @override
  Widget build(BuildContext context) => Watch<Query<List<dynamic>>>(
    create: () {
      final api = session.api!;
      return Query<List<dynamic>>(session.cache, 'repos:$provider:${space['id']}:$term', () async {
        final r = await api.get(
          '/v1/integrations/search-repo',
          query: {
            'provider': provider,
            'namespaceId': space['id'],
            'installationId': space['installationId'],
            'query': term,
          },
        );
        return listOf(r['repos']);
      });
    },
    builder: (context, q) {
      final repos = listOf(q.data), g = context.g;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...queryState(q, skeleton: const SkeletonList(count: 5, height: 56)),
          if (q.data != null && repos.isEmpty)
            Empty(
              icon: LucideIcons.search,
              title: 'No repositories found',
              text: 'Vercel only lists repositories its Git app was given access to.',
            ),
          if (repos.isNotEmpty)
            GList(
              children: [
                for (final r in repos)
                  Row2(
                    '${r['name'] ?? r['slug']}',
                    subtitle: r['updatedAt'] is num ? 'Updated ${ago(r['updatedAt'] as num)}' : null,
                    leading: Icon(
                      r['private'] == true ? LucideIcons.lock : LucideIcons.gitFork,
                      size: 16,
                      color: g.muted,
                    ),
                    trailing: Icon(LucideIcons.chevronRight, size: 18, color: g.g700),
                    onTap: () => push<void>(context, ConfigureScreen(provider: provider, repo: r)),
                  ),
              ],
            ),
        ],
      );
    },
  );
}

/// Step 2: name, preset and variables, then create and deploy.
class ConfigureScreen extends StatefulWidget {
  const ConfigureScreen({super.key, required this.provider, required this.repo});
  final String provider;
  final Json repo;
  @override
  State<ConfigureScreen> createState() => _ConfigureScreenState();
}

class _ConfigureScreenState extends State<ConfigureScreen> {
  late final _name = TextEditingController(
    text: '${widget.repo['slug'] ?? widget.repo['name']}'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]+'), '-'),
  );
  final _root = TextEditingController(),
      _build = TextEditingController(),
      _out = TextEditingController(),
      _env = TextEditingController();
  String? _framework; // null until chosen, '' for Other
  bool _more = false, _busy = false;
  Object? _error;

  /// Set once the project exists, so a retry after a failed deploy does not create it twice.
  Project? _created;

  @override
  void dispose() {
    for (final c in [_name, _root, _build, _out, _env]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _go() async {
    final api = session.api!, nav = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
      final env = parseDotenv(_env.text);
      final p = _created ??= Project(
        Json.from(
          await api.post(
            '/v11/projects',
            body: {
              'name': _name.text.trim(),
              if (_framework!.isNotEmpty) 'framework': _framework,
              'gitRepository': {'type': widget.provider, 'repo': '${widget.repo['namespace']}/${widget.repo['slug']}'},
              'rootDirectory': ?opt(_root),
              'buildCommand': ?opt(_build),
              'outputDirectory': ?opt(_out),
              if (env.isNotEmpty)
                'environmentVariables': [
                  for (final e in env.entries)
                    {
                      'key': e.key,
                      'value': e.value,
                      'type': 'encrypted',
                      'target': ['production', 'preview'],
                    },
                ],
            },
          ) as Map,
        ),
      );
      final source = p.gitSourceFor('${widget.repo['defaultBranch'] ?? p.productionBranch}');
      final d = Deployment(
        Json.from(
          await api.post(
            '/v13/deployments',
            query: {'skipAutoDetectionConfirmation': 1},
            body: {'name': p.name, 'project': p.id, 'target': 'production', 'gitSource': source},
          ) as Map,
        ),
      );
      deploymentsChanged();
      if (!mounted) return;
      nav.popUntil((r) => r.isFirst);
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => ProjectScreen(id: p.id, name: p.name),
        ),
      );
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => DeploymentScreen(id: d.id, seed: d),
        ),
      );
    } catch (e) {
      if (_created != null) deploymentsChanged();
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g, vars = parseDotenv(_env.text), locked = _created != null;
    return Screen(
      title: 'Configure project',
      subtitle: '${widget.repo['namespace']}/${widget.repo['slug']}',
      body: Body(
        children: [
          GInput(
            controller: _name,
            label: 'Project name',
            monospace: true,
            enabled: !locked,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 20),
          SelectField(
            label: 'Framework',
            value: _framework == null
                ? 'Choose a framework'
                : (_framework!.isEmpty ? 'Other' : frameworkName(_framework)),
            help: 'Sets the build command and output folder. Choose Other for a plain static site.',
            onTap: locked
                ? null
                : () async {
                    final v = await pick(context, 'Framework', {...frameworks, '': 'Other'}, selected: _framework);
                    if (v != null && mounted) setState(() => _framework = v);
                  },
          ),
          const SizedBox(height: 20),
          GInput(
            controller: _env,
            label: 'Environment variables (optional)',
            hint: 'Paste .env contents',
            lines: 3,
            monospace: true,
            enabled: !locked,
            help: vars.isEmpty ? null : 'Found: ${vars.keys.join(', ')}',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          if (!_more)
            Press(
              onTap: () => setState(() => _more = true),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text('Build and output settings', style: sans(14, color: g.muted)),
              ),
            )
          else ...[
            const SizedBox(height: 8),
            for (final (c, l, h) in [
              (_root, 'Root directory', './'),
              (_build, 'Build command', 'From the framework'),
              (_out, 'Output directory', 'From the framework'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: GInput(controller: c, label: l, hint: h, monospace: true, enabled: !locked),
              ),
          ],
          const SizedBox(height: 12),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: ErrorNote(_error!)),
          if (locked && _error != null)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Note('The project was created, but its first deployment did not start.'),
            ),
          GButton(
            locked ? 'Try deploying again' : 'Deploy',
            kind: Kind.primary,
            expand: true,
            busy: _busy,
            onTap: _name.text.trim().isEmpty || _framework == null ? null : _go,
          ),
        ],
      ),
    );
  }
}
