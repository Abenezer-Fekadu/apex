import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../core/updater.dart';
import 'ui.dart';

const _tokenPage = 'https://github.com/settings/personal-access-tokens/new?name=Apex%20updates&contents=read';

Future<void> _try(BuildContext context, Future<void> Function() run) async {
  try {
    await run();
  } catch (e) {
    if (context.mounted) toast(context, messageOf(e), error: true);
  }
}

Future<void> _check(BuildContext context) => _try(context, () async {
  await updater.check();
  if (context.mounted && updater.state == UpdateState.idle) toast(context, 'Apex is up to date');
});

Future<void> _connect(BuildContext context) async {
  final c = TextEditingController();
  await sheet<Object>(
    context,
    'Connect GitHub',
    (_) => ListenableBuilder(
      listenable: c,
      builder: (context, _) => ActionForm(
        button: 'Connect',
        enabled: c.text.trim().isNotEmpty,
        run: () => updater.connect(c.text).then((_) => true),
        secondary: GButton(
          'Create a token on GitHub',
          icon: LucideIcons.externalLink,
          expand: true,
          onTap: () => openUrl(context, _tokenPage),
        ),
        children: [
          GInput(
            controller: c,
            label: 'GitHub token',
            hint: 'github_pat_…',
            obscure: true,
            help: 'Limit it to the $updateRepo repository, with Contents set to read-only.',
          ),
        ],
      ),
    ),
    description: 'New versions are published in a private repository, so Apex needs a token that can read it.',
  );
}

/// Sits above the tab bar once there is something to install.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updater,
    builder: (context, _) {
      final g = context.g, s = updater.state;
      final show = const {
        UpdateState.available,
        UpdateState.downloading,
        UpdateState.ready,
        UpdateState.installing,
      }.contains(s);
      if (!show || updater.dismissed) return const SizedBox.shrink();
      return Container(
        padding: const EdgeInsets.only(left: gutter, right: 4, top: 6, bottom: 6),
        decoration: BoxDecoration(
          color: g.bg1,
          border: Border(top: BorderSide(color: g.border)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Apex ${updater.release!.version} is ${s == UpdateState.available || s == UpdateState.downloading ? 'available' : 'ready'}',
                style: sans(14, w: FontWeight.w500, color: g.fg),
              ),
            ),
            _action(context),
            IconBtn(LucideIcons.x, label: 'Hide update', size: 17, color: g.muted, onTap: updater.dismiss),
          ],
        ),
      );
    },
  );
}

Widget _action(BuildContext context) => switch (updater.state) {
  UpdateState.available => GButton('Download', small: true, onTap: () => _try(context, updater.download)),
  UpdateState.downloading => Text('${(updater.progress * 100).round()}%', style: sans(13, color: context.g.muted)),
  UpdateState.ready => GButton('Install', small: true, kind: Kind.primary, onTap: () => _try(context, updater.install)),
  UpdateState.checking || UpdateState.installing => const Spinner(size: 18),
  UpdateState.needsToken => GButton('Connect', small: true, onTap: () => _connect(context)),
  UpdateState.idle => GButton('Check now', small: true, onTap: () => _check(context)),
};

class UpdateSettings extends StatelessWidget {
  const UpdateSettings({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updater,
    builder: (context, _) {
      if (!updater.supported) return const SizedBox.shrink();
      final g = context.g, v = updater.release?.version;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Section('App updates'),
          GList(
            children: [
              Row2(
                'Version $appVersion',
                subtitle: switch (updater.state) {
                  UpdateState.checking => 'Checking for updates',
                  UpdateState.needsToken =>
                    updater.hasToken ? 'GitHub no longer accepts the saved token' : 'Connect GitHub to get updates',
                  UpdateState.available => '$v is available',
                  UpdateState.downloading => 'Downloading $v',
                  UpdateState.ready => '$v is ready. Apex closes while it installs.',
                  UpdateState.installing => 'Installing $v',
                  UpdateState.idle => updater.checkedAt == null ? 'Not checked yet' : 'Up to date',
                },
                trailing: _action(context),
              ),
              Row2(
                'Update automatically',
                subtitle: 'Checks when you open Apex and downloads on Wi-Fi',
                trailing: GSwitch(updater.auto, updater.setAuto, label: 'Update automatically'),
              ),
              if (updater.hasToken)
                Row2(
                  'GitHub token',
                  subtitle: 'Used only to read new versions',
                  leading: Icon(LucideIcons.keyRound, size: 18, color: g.muted),
                  trailing: IconBtn(
                    LucideIcons.trash2,
                    label: 'Remove GitHub token',
                    size: 17,
                    color: g.muted,
                    onTap: () => _try(context, updater.disconnect),
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );
}
