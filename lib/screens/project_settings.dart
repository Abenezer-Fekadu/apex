import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';

const _protection = {
  'none': 'Off',
  'all_except_custom_domains': 'Everything except custom domains',
  'prod_deployment_urls_and_all_previews': 'Production URLs and all previews',
  'preview': 'Preview deployments only',
  'all': 'All deployments',
};

class ProjectSettingsTab extends StatelessWidget {
  const ProjectSettingsTab({super.key, required this.project});
  final Project project;

  void _changed() {
    session.cache.invalidate('project:${project.id}');
    session.cache.invalidate('projects:');
  }

  Future<Object?> _save(Json body) async {
    final r = await session.api!.patch('/v9/projects/${project.id}', body: body);
    _changed();
    return r;
  }

  Future<void> _text(
    BuildContext context,
    String title,
    String field, {
    String? help,
    String? hint,
    bool required = false,
  }) async {
    final c = TextEditingController(text: '${project.j[field] ?? ''}');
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
    if (ok != null && context.mounted) toast(context, 'Saved');
  }

  /// Runs a one-tap setting change with feedback.
  Future<void> _quick(BuildContext context, Future<Object?> Function() run) async {
    try {
      await run();
      if (context.mounted) toast(context, 'Saved');
    } catch (e) {
      if (context.mounted) toast(context, messageOf(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.g, j = project.j, api = session.api!;
    Widget value(Object? v, [String empty = 'Auto']) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 170),
      child: Text(
        v == null || '$v'.isEmpty ? empty : '$v',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: sans(14, color: g.muted),
      ),
    );
    final sso = j['ssoProtection'] is Map ? '${j['ssoProtection']['deploymentType']}' : 'none';
    return Body(
      top: 0,
      onRefresh: () async => _changed(),
      children: [
        const Section('General'),
        GList(
          children: [
            Row2(
              'Name',
              trailing: value(project.name),
              onTap: () => _text(
                context,
                'Project name',
                'name',
                required: true,
                help: 'Also changes the vercel.app address of new deployments.',
              ),
            ),
            Row2(
              'Node.js version',
              trailing: value(j['nodeVersion']),
              onTap: () async {
                final v = await pick(context, 'Node.js version', {
                  for (final v in const ['24.x', '22.x', '20.x']) v: v,
                }, selected: '${j['nodeVersion']}');
                if (v != null && context.mounted) await _quick(context, () => _save({'nodeVersion': v}));
              },
            ),
          ],
        ),
        const Section('Build'),
        GList(
          children: [
            Row2(
              'Framework',
              trailing: value(frameworkName(project.framework)),
              onTap: () async {
                final v = await pick(context, 'Framework', {
                  '': 'Other',
                  ...frameworks,
                }, selected: project.framework ?? '');
                if (v != null && context.mounted) {
                  await _quick(context, () => _save({'framework': v.isEmpty ? null : v}));
                }
              },
            ),
            for (final (label, field, hint) in const [
              ('Build command', 'buildCommand', 'npm run build'),
              ('Output directory', 'outputDirectory', 'dist'),
              ('Install command', 'installCommand', 'npm install'),
              ('Root directory', 'rootDirectory', 'apps/web'),
            ])
              Row2(
                label,
                trailing: value(j[field], field == 'rootDirectory' ? './' : 'Auto'),
                onTap: () => _text(
                  context,
                  label,
                  field,
                  hint: hint,
                  help: field == 'rootDirectory'
                      ? 'Leave empty for the repository root.'
                      : 'Leave empty to detect automatically.',
                ),
              ),
          ],
        ),
        const Section('Protection'),
        GList(
          children: [
            Row2(
              'Vercel Authentication',
              subtitle: _protection[sso] ?? sso,
              trailing: Icon(LucideIcons.chevronRight, size: 18, color: g.g700),
              onTap: () async {
                final v = await pick(context, 'Require a Vercel login for', _protection, selected: sso);
                if (v != null && context.mounted) {
                  await _quick(
                    context,
                    () => _save({
                      'ssoProtection': v == 'none' ? null : {'deploymentType': v},
                    }),
                  );
                }
              },
            ),
            Row2(
              'Attack mode',
              subtitle: 'Challenge every visitor for the next 24 hours',
              trailing: GSwitch(project.attackMode, label: 'Attack mode', (on) async {
                final ok = await confirm(
                  context,
                  title: on ? 'Turn on attack mode?' : 'Turn off attack mode?',
                  text: on
                      ? 'All visitors see a browser check first. API clients and webhooks may be blocked while it is on. It ends by itself after 24 hours.'
                      : 'Visitors reach your site directly again.',
                  button: on ? 'Turn on' : 'Turn off',
                  done: on ? 'Attack mode on' : 'Attack mode off',
                  run: () => api.post(
                    '/v1/security/attack-mode',
                    body: {
                      'projectId': project.id,
                      'attackModeEnabled': on,
                      if (on)
                        'attackModeActiveUntil': DateTime.now().add(const Duration(hours: 24)).millisecondsSinceEpoch,
                    },
                  ),
                );
                if (ok) _changed();
              }),
            ),
          ],
        ),
        const Section('Danger zone'),
        GCard(
          borderColor: g.red.withValues(alpha: .4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                project.paused
                    ? 'This project is paused and not serving visitors.'
                    : 'Pausing takes production offline until you resume it.',
                style: sans(14, color: g.muted),
              ),
              const SizedBox(height: 12),
              GButton(
                project.paused ? 'Resume project' : 'Pause project',
                icon: project.paused ? LucideIcons.play : LucideIcons.pause,
                expand: true,
                onTap: () async {
                  final paused = project.paused;
                  final ok = await confirm(
                    context,
                    title: paused ? 'Resume ${project.name}?' : 'Pause ${project.name}?',
                    text: paused
                        ? 'Production goes back online.'
                        : 'Visitors will see an error page until you resume it.',
                    button: paused ? 'Resume project' : 'Pause project',
                    danger: !paused,
                    done: paused ? 'Project resumed' : 'Project paused',
                    run: () => api.post('/v1/projects/${project.id}/${paused ? 'unpause' : 'pause'}'),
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
                    title: 'Delete ${project.name}?',
                    text: 'Every deployment, domain assignment and environment variable in it is deleted. This cannot be undone.',
                    button: 'Delete project',
                    danger: true,
                    typeToConfirm: project.name,
                    done: 'Project deleted',
                    run: () => api.delete('/v9/projects/${project.id}'),
                  );
                  if (ok) {
                    nav.popUntil((r) => r.isFirst);
                    session.cache.invalidate('projects:');
                    session.cache.invalidate('deployments:');
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
