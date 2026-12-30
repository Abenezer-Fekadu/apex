import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/numbers.dart';
import '../core/theme.dart';
import '../core/updater.dart';
import '../widgets/motion.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/ui.dart';
import 'login.dart' show Mark;

/// The one button for every stage of an update.
class _UpdateButton extends StatelessWidget {
  const _UpdateButton({this.small = false});
  final bool small;
  @override
  Widget build(BuildContext context) {
    final s = updater.state;
    if (small && s == UpdateState.downloading) {
      return Text('${(updater.progress * 100).round()}%', style: sans(13, color: context.g.muted));
    }
    if (s == UpdateState.idle || s == UpdateState.checking) {
      return GButton('Check for updates', small: small, expand: !small, busy: s == UpdateState.checking, onTap: _check);
    }
    return GButton(
      switch (s) {
        UpdateState.downloading => 'Downloading ${(updater.progress * 100).round()}%',
        UpdateState.installing => 'Installing',
        _ => small ? 'Update' : 'Update now',
      },
      kind: Kind.primary,
      small: small,
      expand: !small,
      busy: s == UpdateState.installing || s == UpdateState.downloading,
      onTap: updater.update,
    );
  }

  static Future<void> _check() async {
    try {
      await updater.check();
    } catch (e) {
      updater.fail(messageOf(e));
    }
  }
}

class _Bar extends StatelessWidget {
  const _Bar();
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(9),
    child: LinearProgressIndicator(
      value: updater.progress,
      minHeight: 4,
      color: context.g.accent,
      backgroundColor: context.g.g200,
    ),
  );
}

/// Sits above the tab bar when there is an update to install, or one was just installed.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updater,
    builder: (context, _) {
      final g = context.g, u = updater, s = u.state;
      final running = u.asked && (s == UpdateState.downloading || s == UpdateState.installing);
      final offer = running || !u.hidden && (s == UpdateState.available || s == UpdateState.ready);
      final open = offer || u.updated;
      return Expand(
        open: open,
        child: !open
            ? const SizedBox()
            : Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 432),
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: g.bg1, borderRadius: BorderRadius.circular(g.radius)),
                      child: GCard(
                        padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
                        onTap: () => push<void>(context, const UpdateScreen()),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    offer ? 'Apex ${u.release!.version} is here' : 'Updated to Apex $appVersion',
                                    style: sans(14, w: FontWeight.w500, color: g.fg),
                                  ),
                                  const SizedBox(height: 2),
                                  if (running)
                                    const Padding(padding: EdgeInsets.only(top: 6, bottom: 4, right: 12), child: _Bar())
                                  else
                                    Text(
                                      offer && u.problem != null ? u.problem! : "See what's new",
                                      maxLines: 2,
                                      style: sans(12, color: offer && u.problem != null ? g.red : g.muted),
                                    ),
                                ],
                              ),
                            ),
                            if (offer) const _UpdateButton(small: true),
                            if (running)
                              const SizedBox(width: 10)
                            else
                              IconBtn(
                                LucideIcons.x,
                                label: 'Hide',
                                size: 17,
                                color: g.muted,
                                onTap: offer ? u.dismiss : u.seen,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      );
    },
  );
}

/// The way to [UpdateScreen] from the More tab.
class UpdateRow extends StatelessWidget {
  const UpdateRow({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updater,
    builder: (context, _) => NavRow(
      LucideIcons.sparkles,
      updater.supported ? "Updates and what's new" : "What's new",
      tint: const Color(0xFF9B6BFF),
      subtitle: updater.release == null ? 'Version $appVersion' : 'Apex ${updater.release!.version} is here',
      trailing: updater.release == null && !updater.updated ? null : Badge2('New', color: context.g.accent),
      onTap: () => push<void>(context, const UpdateScreen()),
    ),
  );
}

/// Installs updates and shows what each version brought.
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});
  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  List<Change> _past = const [];
  final _open = {appVersion};

  @override
  void initState() {
    super.initState();
    rootBundle.loadString('CHANGELOG.md').then((t) {
      if (mounted) setState(() => _past = readChangelog(t));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => updater.seen());
  }

  String get _status {
    final u = updater, r = u.release;
    return switch (u.state) {
      UpdateState.checking => 'Looking for a new version',
      UpdateState.available => 'You have $appVersion. The download is ${bytes(r!.size)}.',
      UpdateState.downloading => 'You can keep using Apex meanwhile.',
      UpdateState.ready => 'Downloaded. Android may ask you to confirm, then Apex closes for a moment.',
      UpdateState.installing => 'Confirm if Android asks. The first time, allow Apex to install apps.',
      UpdateState.idle when u.checkedAt == null => 'Updates come straight from GitHub.',
      UpdateState.idle => 'You have the latest version. Checked ${ago(u.checkedAt!.millisecondsSinceEpoch)}.',
    };
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updater,
    builder: (context, _) {
      final g = context.g, u = updater;
      return Screen(
        title: u.supported ? 'Updates' : "What's new",
        body: Body(
          children: [
            GCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Mark(size: 34),
                  const SizedBox(height: 18),
                  Text(
                    u.release == null ? 'Apex $appVersion' : 'Apex ${u.release!.version} is here',
                    style: sans(24, w: FontWeight.w600, color: g.fg),
                  ),
                  if (u.supported) ...[
                    const SizedBox(height: 4),
                    Text(_status, style: sans(14, color: g.muted, height: 1.4)),
                    if (u.state == UpdateState.downloading)
                      const Padding(padding: EdgeInsets.only(top: 16), child: _Bar()),
                    if (u.problem != null) Padding(padding: const EdgeInsets.only(top: 16), child: Note(u.problem!)),
                    const SizedBox(height: 18),
                    const _UpdateButton(),
                  ],
                ],
              ),
            ),
            for (final r in u.newer) ...[
              Section(u.newer.length == 1 ? "What's new" : 'New in ${r.version}'),
              GCard(child: ReleaseNotes(r.notes)),
            ],
            if (u.supported) ...[
              const SizedBox(height: 12),
              GList(
                children: [
                  Row2(
                    'Get updates automatically',
                    subtitle: 'Downloads on Wi-Fi, you choose when to install',
                    trailing: GSwitch(u.auto, u.setAuto, label: 'Get updates automatically'),
                  ),
                ],
              ),
            ],
            if (_past.isNotEmpty) ...[
              Section(u.release == null ? "What's new" : 'Earlier versions'),
              GList(
                children: [
                  for (final c in _past)
                    Column(
                      children: [
                        Row2(
                          'Apex ${c.version}',
                          subtitle: [
                            if (c.date != null) date(c.date!.millisecondsSinceEpoch),
                            if (c.version == appVersion) 'On this phone',
                          ].join('  ·  '),
                          trailing: AnimatedRotation(
                            turns: _open.contains(c.version) ? .5 : 0,
                            duration: Duration(milliseconds: still(context) ? 0 : 240),
                            child: Icon(LucideIcons.chevronDown, size: 17, color: g.g700),
                          ),
                          onTap: () => setState(
                            () => _open.contains(c.version) ? _open.remove(c.version) : _open.add(c.version),
                          ),
                        ),
                        ClipRect(
                          child: Expand(
                            open: _open.contains(c.version),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                              child: ReleaseNotes(c.notes),
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            GButton(
              'All versions on GitHub',
              icon: LucideIcons.externalLink,
              expand: true,
              onTap: () => openUrl(context, releasesPage),
            ),
          ],
        ),
      );
    },
  );
}

/// Release notes with headings and bullets.
class ReleaseNotes extends StatelessWidget {
  const ReleaseNotes(this.notes, {super.key});
  final String notes;

  /// `**bold**` is the only styling inside a line.
  static List<TextSpan> _spans(String s, Color strong) => [
    for (final (i, part) in s.split('**').indexed)
      TextSpan(
        text: part,
        style: i.isOdd ? TextStyle(fontWeight: FontWeight.w600, color: strong) : null,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final g = context.g, body = sans(14, color: g.muted, height: 1.45);
    final lines = readNotes(notes);
    if (lines.isEmpty) return Text('Improvements.', style: body);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, (kind, text)) in lines.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : (kind == NoteKind.heading ? 18 : 8)),
            child: switch (kind) {
              NoteKind.heading => Text(
                text,
                style: sans(14, w: FontWeight.w600, color: g.fg),
              ),
              NoteKind.text => Text.rich(
                TextSpan(children: _spans(text, g.fg)),
                style: body.copyWith(color: g.fg),
              ),
              NoteKind.item => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 8, right: 12),
                    child: Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: g.accent),
                    ),
                  ),
                  Expanded(
                    child: Text.rich(TextSpan(children: _spans(text, g.fg)), style: body),
                  ),
                ],
              ),
            },
          ),
      ],
    );
  }
}
