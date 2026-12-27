import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/query.dart';
import '../core/theme.dart';
import '../widgets/motion.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';
import 'firewall.dart';
import 'project.dart';

const _protection = {
  'none': 'Off',
  'all_except_custom_domains': 'Everything except custom domains',
  'prod_deployment_urls_and_all_previews': 'Production URLs and all previews',
  'preview': 'Preview deployments only',
  'all': 'All deployments',
};
const _memory = {
  'standard_legacy': 'Basic (legacy)',
  'standard': 'Standard, 2 GB and 1 CPU',
  'performance': 'Performance, 4 GB and 2 CPUs',
};
const _machines = {
  'standard': 'Standard',
  'enhanced': 'Enhanced (billed per minute)',
  'turbo': 'Turbo (billed per minute)',
};
const _skew = {0: 'Off', 3600: '1 hour', 43200: '12 hours', 86400: '1 day', 604800: '7 days'};

/// Every setting of a project that Vercel's public API can change, by category.
class ProjectSettingsScreen extends StatefulWidget {
  const ProjectSettingsScreen(this.project, {super.key, this.tab = 'General'});
  final Project project;
  final String tab;
  @override
  State<ProjectSettingsScreen> createState() => _ProjectSettingsScreenState();
}

class _ProjectSettingsScreenState extends State<ProjectSettingsScreen> {
  static const _tabs = ['General', 'Build', 'Functions', 'Git', 'Security', 'Advanced'];
  late int _tab = _tabs.indexOf(widget.tab);

  Project get _seed => widget.project;

  void _changed() {
    session.cache.invalidate('project:${_seed.id}');
    session.cache.invalidate('projects:');
  }

  Future<Object?> _save(Json body) async {
    final r = await session.api!.patch('/v9/projects/${_seed.id}', body: body);
    _changed();
    return r;
  }

  Future<void> _set(Json body) => act(context, () => _save(body));

  Future<void> _text(Project p, String title, String field, {String? help, String? hint, bool required = false}) async {
    final c = TextEditingController(text: '${p.j[field] ?? ''}');
    final ok = await sheet<Object>(
      context,
      title,
      (_) => ListenableBuilder(
        listenable: c,
        builder: (_, _) => ActionForm(
          button: 'Save',
          enabled: !required || c.text.trim().isNotEmpty,
          run: () => _save({field: c.text.trim().isEmpty ? null : c.text.trim()}),
          children: [GInput(controller: c, monospace: true, hint: hint, help: help, autofocus: true)],
        ),
      ),
    );
    if (ok != null && mounted) toast(context, 'Saved');
  }

  @override
  Widget build(BuildContext context) => ProjectView(
    _seed.id,
    builder: (context, now, q) {
      final p = now ?? _seed;
      return Screen(
        title: 'Settings',
        subtitle: p.name,
        below: GTabs(tabs: _tabs, index: _tab, onTap: (i) => setState(() => _tab = i)),
        body: Swap(
          child: Body(
            key: ValueKey(_tab),
            onRefresh: q.refresh,
            children: switch (_tab) {
              0 => _general(p),
              1 => _build(p),
              2 => _functions(p),
              3 => _git(p),
              4 => _security(p),
              _ => _advanced(p),
            },
          ),
        ),
      );
    },
  );

  Widget _value(Object? v, [String empty = 'Auto']) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 170),
    child: Text(
      v == null || '$v'.isEmpty ? empty : '$v',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: sans(14, color: context.g.muted),
    ),
  );

  Widget _switch(String title, String about, bool on, Json Function(bool) body) => Row2(
    title,
    subtitle: about,
    trailing: GSwitch(on, (v) => _set(body(v)), label: title),
  );

  /// A row whose value is chosen from a list.
  Widget _choice<T>(
    String title,
    String? about,
    T now,
    Map<T, String> options,
    Json Function(T) body, {
    String? empty,
  }) => Row2(
    title,
    subtitle: about,
    trailing: _value(options[now] ?? empty ?? now),
    onTap: () async {
      final v = await pick<T>(context, title, options, selected: now);
      if (v != null && v != now && mounted) await _set(body(v));
    },
  );

  Widget _title(String s, [String? about]) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          s,
          style: sans(16, w: FontWeight.w600, color: context.g.fg),
        ),
        if (about != null) Text(about, style: sans(13, color: context.g.muted)),
      ],
    ),
  );

  List<Widget> _general(Project p) => [
    _title('Project'),
    GList(
      children: [
        Row2(
          'Name',
          trailing: _value(p.name),
          onTap: () => _text(
            p,
            'Project name',
            'name',
            required: true,
            help: 'Also changes the vercel.app address of new deployments.',
          ),
        ),
        Row2(
          'Project ID',
          subtitle: p.id,
          trailing: Icon(LucideIcons.copy, size: 15, color: context.g.g700),
          onTap: () => copy(context, p.id, 'Project ID copied'),
        ),
        if (p.repo != null)
          Row2(
            'Repository',
            trailing: _value(p.repo),
            onTap: p.repoUrl == null ? null : () => openUrl(context, p.repoUrl!),
          ),
      ],
    ),
    const SizedBox(height: 20),
    _title('Collaboration'),
    GList(
      children: [
        _switch(
          'Comments on previews',
          'The Vercel toolbar on preview deployments',
          p.j['enablePreviewFeedback'] != false,
          (v) => {'enablePreviewFeedback': v},
        ),
        _switch(
          'Toolbar in production',
          'Shown to team members on the live site',
          p.j['enableProductionFeedback'] == true,
          (v) => {'enableProductionFeedback': v},
        ),
      ],
    ),
    const SizedBox(height: 20),
    _title('People', 'Who has a role on this project'),
    _Members(p),
    const SizedBox(height: 28),
    _danger(p),
  ];

  List<Widget> _build(Project p) {
    final j = p.j;
    return [
      _title('Framework and commands'),
      GList(
        children: [
          _choice<String>('Framework', null, p.framework ?? '', {
            '': 'Other',
            ...frameworks,
          }, (v) => {'framework': v.isEmpty ? null : v}),
          for (final (label, field, hint) in const [
            ('Build command', 'buildCommand', 'npm run build'),
            ('Output directory', 'outputDirectory', 'dist'),
            ('Install command', 'installCommand', 'npm install'),
            ('Development command', 'devCommand', 'npm run dev'),
            ('Root directory', 'rootDirectory', 'apps/web'),
          ])
            Row2(
              label,
              trailing: _value(j[field], field == 'rootDirectory' ? './' : 'Auto'),
              onTap: () => _text(
                p,
                label,
                field,
                hint: hint,
                help: field == 'rootDirectory'
                    ? 'Leave empty for the repository root.'
                    : 'Leave empty to detect automatically.',
              ),
            ),
          _choice<String>('Node.js version', null, '${j['nodeVersion']}', {
            for (final v in const ['24.x', '22.x', '20.x']) v: v,
          }, (v) => {'nodeVersion': v}),
        ],
      ),
      const SizedBox(height: 20),
      _title('Builds'),
      GList(
        children: [
          _choice<String>(
            'Build machine',
            'Bigger machines build faster and cost more',
            '${_resource(p)['buildMachineType'] ?? 'standard'}',
            _machines,
            (v) => _patchResource(p, {'buildMachineType': v, 'buildMachineSelection': 'fixed'}),
          ),
          Row2(
            'Skip builds when',
            subtitle: 'A command that exits with 0 to skip',
            trailing: _value(j['commandForIgnoringBuildStep'], 'Never'),
            onTap: () => _text(
              p,
              'Ignored build step',
              'commandForIgnoringBuildStep',
              hint: 'git diff --quiet HEAD^ HEAD ./',
              help: 'Leave empty to build every commit.',
            ),
          ),
          _switch(
            'Files outside the root directory',
            'Lets a monorepo app use shared packages',
            j['sourceFilesOutsideRootDirectory'] == true,
            (v) => {'sourceFilesOutsideRootDirectory': v},
          ),
          _switch(
            'Skip unaffected projects',
            'In a monorepo, only build what changed',
            j['enableAffectedProjectsDeployments'] == true,
            (v) => {'enableAffectedProjectsDeployments': v},
          ),
        ],
      ),
      const SizedBox(height: 12),
      _applies(),
    ];
  }

  Json _resource(Project p) => p.j['resourceConfig'] is Map ? Json.from(p.j['resourceConfig'] as Map) : {};

  /// Sent whole, so nothing set elsewhere is lost; only fields the API lets people write.
  Json _patchResource(Project p, Json change) {
    final now = _resource(p);
    return {
      'resourceConfig': {
        for (final k in const [
          'buildMachineType',
          'buildMachineSelection',
          'buildQueue',
          'fluid',
          'functionDefaultRegions',
          'functionDefaultTimeout',
          'functionDefaultMemoryType',
          'functionZeroConfigFailover',
          'elasticConcurrencyEnabled',
        ])
          if (now[k] != null) k: now[k],
        ...change,
      },
    };
  }

  List<Widget> _functions(Project p) {
    final r = _resource(p);
    final def = p.j['defaultResourceConfig'] is Map ? p.j['defaultResourceConfig'] as Map : const {};
    Object? now(String k) => r[k] ?? def[k];
    final where = [
      for (final x in (now('functionDefaultRegions') as List?) ?? [p.j['serverlessFunctionRegion'] ?? 'iad1']) '$x',
    ];
    final limit = (now('functionDefaultTimeout') as num?)?.toInt();
    return [
      _title('Where functions run'),
      GList(
        children: [
          Row2(
            'Region',
            subtitle: 'Put it close to your database',
            trailing: _value(where.map((x) => regions[x] ?? x).join(', ')),
            onTap: () async {
              final v = await pick(context, 'Function region', {
                for (final e in regions.entries) e.key: '${e.value} (${e.key})',
              }, selected: where.first);
              if (v != null && mounted) {
                await _set(
                  _patchResource(p, {
                    'functionDefaultRegions': [v],
                  }),
                );
              }
            },
          ),
          Row2(
            'Fail over to another region',
            subtitle: 'Enterprise only',
            trailing: GSwitch(
              now('functionZeroConfigFailover') == true,
              (v) => _set(_patchResource(p, {'functionZeroConfigFailover': v})),
              label: 'Fail over to another region',
            ),
          ),
        ],
      ),
      const SizedBox(height: 20),
      _title('How they run'),
      GList(
        children: [
          Row2(
            'Fluid compute',
            subtitle: 'One instance serves several requests at once',
            trailing: GSwitch(
              now('fluid') == true,
              (v) => _set(_patchResource(p, {'fluid': v})),
              label: 'Fluid compute',
            ),
          ),
          _choice<String>(
            'Size',
            null,
            '${now('functionDefaultMemoryType') ?? 'standard'}',
            _memory,
            (v) => _patchResource(p, {'functionDefaultMemoryType': v}),
          ),
          _choice<int>(
            'Time limit',
            'The longest your plan allows may be lower',
            limit ?? 0,
            const {10: '10 seconds', 30: '30 seconds', 60: '1 minute', 300: '5 minutes', 800: '13 minutes'},
            (v) => _patchResource(p, {'functionDefaultTimeout': v}),
            empty: limit == null ? 'Default' : '$limit s',
          ),
        ],
      ),
      const SizedBox(height: 12),
      _applies(),
    ];
  }

  List<Widget> _git(Project p) {
    final j = p.j;
    final options = j['gitProviderOptions'] is Map ? j['gitProviderOptions'] as Map : const {};
    Json git(Json change) => {
      'gitProviderOptions': {
        for (final k in const [
          'createDeployments',
          'disableRepositoryDispatchEvents',
          'requireVerifiedCommits',
          'gitCommitStatus',
        ])
          if (options[k] != null) k: options[k],
        ...change,
      },
    };
    final comments = j['gitComments'] is Map ? j['gitComments'] as Map : const {};
    return [
      _title('Repository'),
      if (p.link == null)
        const Empty(
          icon: LucideIcons.gitFork,
          title: 'No repository connected',
          text: 'Connect one on vercel.com to deploy on every push.',
        )
      else
        GList(
          children: [
            Row2(
              p.repo ?? 'Connected',
              subtitle: 'Production branch: ${p.productionBranch}',
              leading: Icon(LucideIcons.gitFork, size: 18, color: context.g.muted),
              onTap: p.repoUrl == null ? null : () => openUrl(context, p.repoUrl!),
            ),
            _switch(
              'Deploy on push',
              'Create a deployment for every commit',
              options['createDeployments'] != 'disabled',
              (v) => git({'createDeployments': v ? 'enabled' : 'disabled'}),
            ),
            _switch(
              'Verified commits only',
              'Refuse commits without a valid signature',
              options['requireVerifiedCommits'] == true,
              (v) => git({'requireVerifiedCommits': v}),
            ),
            _switch('Git LFS', 'Download large files during builds', j['gitLFS'] == true, (v) => {'gitLFS': v}),
          ],
        ),
      const SizedBox(height: 20),
      _title('Comments from Vercel'),
      GList(
        children: [
          _switch(
            'On pull requests',
            'Preview links in the conversation',
            comments['onPullRequest'] != false,
            (v) => {
              'gitComments': {'onPullRequest': v, 'onCommit': comments['onCommit'] == true},
            },
          ),
          _switch(
            'On commits',
            'A comment on every deployed commit',
            comments['onCommit'] == true,
            (v) => {
              'gitComments': {'onPullRequest': comments['onPullRequest'] != false, 'onCommit': v},
            },
          ),
        ],
      ),
      const SizedBox(height: 20),
      _title('Going live'),
      GList(
        children: [
          _switch(
            'Go live on their own',
            'New production deployments get your domains when ready',
            j['autoAssignCustomDomains'] != false,
            (v) => {'autoAssignCustomDomains': v},
          ),
          _switch(
            'Preview deployments',
            'Build branches other than ${p.productionBranch}',
            j['previewDeploymentsDisabled'] != true,
            (v) => {'previewDeploymentsDisabled': !v},
          ),
        ],
      ),
    ];
  }

  Future<void> _password(Project p) async {
    final now = p.j['passwordProtection'] is Map ? '${p.j['passwordProtection']['deploymentType']}' : 'none';
    final c = TextEditingController();
    var type = now;
    final ok = await sheet<Object>(
      context,
      'Password protection',
      (_) => StatefulBuilder(
        builder: (x, set) => ActionForm(
          button: 'Save',
          enabled: type == 'none' || now != 'none' || c.text.isNotEmpty,
          run: () => _save({
            'passwordProtection': type == 'none'
                ? null
                : {'deploymentType': type, if (c.text.isNotEmpty) 'password': c.text},
          }),
          children: [
            SelectField(
              label: 'Ask for a password on',
              value: _protection[type] ?? type,
              onTap: () async {
                final v = await pick(x, 'Ask for a password on', _protection, selected: type);
                if (v != null) set(() => type = v);
              },
            ),
            if (type != 'none')
              GInput(
                controller: c,
                label: 'Password',
                hint: now == 'none' ? null : 'Leave empty to keep the current one',
                onChanged: (_) => set(() {}),
              ),
          ],
        ),
      ),
      description: 'Needs Enterprise, or the Advanced Deployment Protection add-on on Pro.',
    );
    if (ok != null && mounted) toast(context, 'Saved');
  }

  List<Widget> _security(Project p) {
    final j = p.j, g = context.g;
    final sso = j['ssoProtection'] is Map ? '${j['ssoProtection']['deploymentType']}' : 'none';
    final password = j['passwordProtection'] is Map ? '${j['passwordProtection']['deploymentType']}' : 'none';
    final bypass = j['protectionBypass'] is Map ? j['protectionBypass'] as Map : const {};
    final keys = [
      for (final e in bypass.entries)
        if (e.value is Map && e.value['scope'] == 'automation-bypass') e,
    ];
    final skew = (j['skewProtectionMaxAge'] as num?)?.toInt() ?? 0;
    return [
      _title('Who can open deployments'),
      GList(
        children: [
          Row2(
            'Vercel Authentication',
            subtitle: _protection[sso] ?? sso,
            leading: Icon(LucideIcons.userRoundCheck, size: 19, color: sso == 'none' ? g.muted : g.green),
            trailing: Icon(LucideIcons.chevronRight, size: 17, color: g.g700),
            onTap: () async {
              final v = await pick(context, 'Require a Vercel login for', _protection, selected: sso);
              if (v != null && mounted) {
                await _set({
                  'ssoProtection': v == 'none' ? null : {'deploymentType': v},
                });
              }
            },
          ),
          Row2(
            'Password',
            subtitle: _protection[password] ?? password,
            leading: Icon(LucideIcons.rectangleEllipsis, size: 19, color: password == 'none' ? g.muted : g.green),
            trailing: Icon(LucideIcons.chevronRight, size: 17, color: g.g700),
            onTap: () => _password(p),
          ),
          Row2(
            'Allowed IP addresses',
            subtitle: j['trustedIps'] is Map
                ? '${((j['trustedIps'] as Map)['addresses'] as List?)?.length ?? 0} allowed'
                : 'Off (Enterprise)',
            leading: Icon(LucideIcons.network, size: 19, color: g.muted),
          ),
        ],
      ),
      const SizedBox(height: 20),
      Row(
        children: [
          Expanded(child: _title('Automation bypass', 'Lets tests open protected deployments')),
          GButton(
            'Add',
            small: true,
            icon: LucideIcons.plus,
            onTap: () => act(context, () async {
              await session.api!.patch(
                '/v1/projects/${p.id}/protection-bypass',
                body: {
                  'generate': {'note': 'Created in Apex'},
                },
              );
              _changed();
              return true;
            }, done: 'Secret created'),
          ),
        ],
      ),
      if (keys.isEmpty)
        GCard(
          child: Text('No bypass secrets.', style: sans(14, color: g.muted)),
        )
      else
        GList(
          children: [
            for (final k in keys)
              Row2(
                '${k.key}'.length > 8 ? '••••••••${'${k.key}'.substring('${k.key}'.length - 4)}' : '••••••••',
                titleStyle: mono(13, w: FontWeight.w500, color: g.fg),
                subtitle: '${k.value['note'] ?? 'Created ${ago(k.value['createdAt'] as num?)}'}',
                trailing: Icon(LucideIcons.ellipsis, size: 17, color: g.g700),
                onTap: () => menu(context, 'Bypass secret', [
                  MenuAction(LucideIcons.copy, 'Copy secret', () => copy(context, '${k.key}', 'Secret copied')),
                  MenuAction(LucideIcons.trash2, 'Revoke', danger: true, () async {
                    final ok = await confirm(
                      context,
                      title: 'Revoke this secret?',
                      text: 'Tests and tools using it can no longer open protected deployments.',
                      button: 'Revoke secret',
                      danger: true,
                      done: 'Secret revoked',
                      run: () => session.api!.patch(
                        '/v1/projects/${p.id}/protection-bypass',
                        body: {
                          'revoke': {'secret': '${k.key}', 'regenerate': false},
                        },
                      ),
                    );
                    if (ok) _changed();
                  }),
                ]),
              ),
          ],
        ),
      const SizedBox(height: 20),
      _title('Traffic'),
      GList(
        children: [
          AttackModeRow(p),
          NavRow(
            LucideIcons.brickWallShield,
            'Firewall',
            subtitle: 'Rules, blocked addresses and bots',
            onTap: () => push<void>(context, FirewallScreen(p)),
          ),
        ],
      ),
      const SizedBox(height: 20),
      _title('Code and builds'),
      GList(
        children: [
          _switch(
            'Approve forks',
            'Pull requests from forks wait for approval before building',
            j['gitForkProtection'] != false,
            (v) => {'gitForkProtection': v},
          ),
          _switch(
            'Private source and logs',
            'Hide /_src and /_logs from the public',
            j['publicSource'] != true,
            (v) => {'publicSource': !v},
          ),
          _switch(
            'Protect source maps',
            'Production source maps need a login',
            j['protectedSourcemaps'] == true,
            (v) => {'protectedSourcemaps': v},
          ),
          _choice<String>(
            'Identity token issuer (OIDC)',
            'Used to sign in to cloud services without stored keys',
            '${(j['oidcTokenConfig'] as Map?)?['issuerMode'] ?? 'team'}',
            const {'team': 'This team only', 'global': 'Shared by all of Vercel'},
            (v) => {
              'oidcTokenConfig': {'issuerMode': v},
            },
          ),
          _choice<int>(
            'Skew protection',
            'Keeps open pages on the version they loaded',
            skew,
            _skew,
            (v) => {'skewProtectionMaxAge': v},
            empty: duration(skew * 1000),
          ),
        ],
      ),
    ];
  }

  List<Widget> _advanced(Project p) => [
    _title('Cache'),
    GList(
      children: [
        NavRow(
          LucideIcons.eraser,
          'Refresh cached content',
          subtitle: 'Marks everything with a cache tag as stale',
          onTap: () async {
            final tags = TextEditingController();
            var target = 'production';
            final ok = await sheet<Object>(
              context,
              'Refresh cached content',
              (_) => StatefulBuilder(
                builder: (c, set) => ActionForm(
                  button: 'Refresh',
                  enabled: tags.text.trim().isNotEmpty,
                  run: () async {
                    await session.api!.post(
                      '/v1/edge-cache/invalidate-by-tags',
                      query: {'projectIdOrName': p.id},
                      body: {
                        'tags': [
                          for (final t in tags.text.split(','))
                            if (t.trim().isNotEmpty) t.trim(),
                        ],
                        'target': target,
                      },
                    );
                    return true;
                  },
                  children: [
                    GInput(
                      controller: tags,
                      label: 'Cache tags, separated by commas',
                      hint: 'products, blog',
                      monospace: true,
                      onChanged: (_) => set(() {}),
                    ),
                    Segments<String>(
                      options: const {'production': 'Production', 'preview': 'Preview'},
                      value: target,
                      onTap: (v) => set(() => target = v),
                    ),
                  ],
                ),
              ),
            );
            if (ok != null && mounted) toast(context, 'Cache marked as stale');
          },
        ),
      ],
    ),
    const SizedBox(height: 20),
    _title('Behaviour'),
    GList(
      children: [
        _switch(
          'System variables',
          'Give builds VERCEL_URL and similar values',
          p.j['autoExposeSystemEnvs'] == true,
          (v) => {'autoExposeSystemEnvs': v},
        ),
        _switch(
          'Directory listing',
          'Show the files of a folder without an index page',
          p.j['directoryListing'] == true,
          (v) => {'directoryListing': v},
        ),
      ],
    ),
  ];

  Widget _applies() => Text('Changes apply to new deployments.', style: sans(12, color: context.g.g700));

  Widget _danger(Project p) => GCard(
    borderColor: context.g.red.withValues(alpha: .4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          p.paused
              ? 'This project is paused and not serving visitors.'
              : 'Pausing takes production offline until you resume it.',
          style: sans(14, color: context.g.muted),
        ),
        const SizedBox(height: 12),
        GButton(
          p.paused ? 'Resume project' : 'Pause project',
          icon: p.paused ? LucideIcons.play : LucideIcons.pause,
          expand: true,
          onTap: () async {
            final paused = p.paused;
            final ok = await confirm(
              context,
              title: paused ? 'Resume ${p.name}?' : 'Pause ${p.name}?',
              text: paused ? 'Production goes back online.' : 'Visitors will see an error page until you resume it.',
              button: paused ? 'Resume project' : 'Pause project',
              danger: !paused,
              done: paused ? 'Project resumed' : 'Project paused',
              run: () => session.api!.post('/v1/projects/${p.id}/${paused ? 'unpause' : 'pause'}'),
            );
            if (ok) _changed();
          },
        ),
        const SizedBox(height: 8),
        GButton(
          'Delete project',
          kind: Kind.danger,
          icon: LucideIcons.trash2,
          expand: true,
          onTap: () async {
            final nav = Navigator.of(context);
            final ok = await confirm(
              context,
              title: 'Delete ${p.name}?',
              text: 'Every deployment, domain assignment and environment variable in it is deleted. This cannot be undone.',
              button: 'Delete project',
              danger: true,
              typeToConfirm: p.name,
              done: 'Project deleted',
              run: () => session.api!.delete('/v9/projects/${p.id}'),
            );
            if (ok) {
              nav.popUntil((r) => r.isFirst);
              session.pin(p.id, false);
              session.cache.invalidate('projects:');
              session.cache.invalidate('deployments:');
            }
          },
        ),
      ],
    ),
  );
}

class _Members extends StatelessWidget {
  const _Members(this.p);
  final Project p;
  @override
  Widget build(BuildContext context) => Panel<List<dynamic>>(
    cacheKey: 'project-members:${p.id}',
    height: 68,
    needs: 'This token cannot list project members.',
    load: (api) async =>
        (await api.get('/v1/projects/${p.id}/members', query: {'limit': 50}))['members'] as List? ?? const [],
    builder: (context, d, _) => d.isEmpty
        ? GCard(
            child: Text('Only team-wide roles apply.', style: sans(14, color: context.g.muted)),
          )
        : GList(
            children: [
              for (final m in listOf(d))
                Row2(
                  '${m['name'] ?? m['username']}',
                  subtitle: '${m['email'] ?? m['username']}',
                  leading: Avatar(hash: m['avatar'] as String?, seed: '${m['username']}', size: 28),
                  trailing: Badge2(
                    stateLabel(
                      '${m['computedProjectRole'] ?? m['role']}'.replaceFirst('PROJECT_', '').replaceAll('_', ' '),
                    ),
                  ),
                ),
            ],
          ),
  );
}
