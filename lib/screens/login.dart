import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../widgets/glow.dart';
import '../widgets/page.dart';
import '../widgets/ui.dart';
import 'home.dart' show calm;

const tokenPage = 'https://vercel.com/account/settings/tokens';

/// The app's own mark: an open peak.
class Mark extends StatelessWidget {
  const Mark({super.key, this.size = 40});
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(size, size * .8), painter: _MarkPainter(context.g.fg));
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height, p = Paint()..color = color;
    canvas.drawPath(
      Path()
        ..moveTo(w * .5, 0)
        ..lineTo(w, h)
        ..lineTo(w * .74, h)
        ..lineTo(w * .5, h * .5)
        ..lineTo(w * .26, h)
        ..lineTo(0, h)
        ..close(),
      p,
    );
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key, this.adding = false});

  /// True when adding another token to an existing session.
  final bool adding;

  @override
  Widget build(BuildContext context) {
    final g = context.g;
    final body = Body(
      top: adding ? 24 : 72,
      children: [
        if (!adding) ...[
          const Align(alignment: Alignment.centerLeft, child: Mark()),
          const SizedBox(height: 28),
          Text(
            'Your Vercel projects, on your phone',
            style: sans(30, w: FontWeight.w600, color: g.fg, height: 1.15),
          ),
          const SizedBox(height: 12),
        ],
        Text(
          'Paste an access token. Apex works in whatever scope you gave it.',
          style: sans(16, color: g.muted, height: 1.5),
        ),
        const SizedBox(height: 28),
        const TokenForm(),
      ],
    );
    if (adding) return Screen(title: 'Add token', body: body);
    return Scaffold(
      body: Ambient(
        colors: calm,
        child: SafeArea(bottom: false, child: body),
      ),
    );
  }
}

class TokenForm extends StatefulWidget {
  const TokenForm({super.key});
  @override
  State<TokenForm> createState() => _TokenFormState();
}

class _TokenFormState extends State<TokenForm> {
  final _token = TextEditingController(), _team = TextEditingController();
  bool _show = false, _busy = false, _teamField = false;
  Object? _error;

  @override
  void dispose() {
    _token.dispose();
    _team.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_token.text.trim().isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final nav = Navigator.of(context);
    try {
      await session.addToken(_token.text, teamHint: _team.text);
      if (mounted) nav.popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text != null && mounted) setState(() => _token.text = d!.text!.trim());
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      GInput(
        controller: _token,
        label: 'Access token',
        hint: 'Paste your token',
        monospace: true,
        obscure: !_show,
        onChanged: (_) => setState(() => _error = null),
        onSubmitted: (_) => _submit(),
        suffix: _token.text.isEmpty
            ? Press(
                onTap: _paste,
                child: SizedBox(
                  width: 64,
                  height: 44,
                  child: Center(
                    child: Text(
                      'Paste',
                      style: sans(14, w: FontWeight.w500, color: context.g.blue),
                    ),
                  ),
                ),
              )
            : IconBtn(
                _show ? LucideIcons.eyeOff : LucideIcons.eye,
                label: _show ? 'Hide token' : 'Show token',
                size: 18,
                onTap: () => setState(() => _show = !_show),
              ),
      ),
      const SizedBox(height: 16),
      if (_teamField)
        GInput(
          controller: _team,
          label: 'Team slug or ID',
          hint: 'my-team or team_…',
          help: 'Only needed if your team is not found automatically.',
        )
      else
        Press(
          onTap: () => setState(() => _teamField = true),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('Set a team manually', style: sans(14, color: context.g.muted)),
          ),
        ),
      const SizedBox(height: 16),
      if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 16), child: ErrorNote(_error!)),
      GButton(
        'Continue',
        kind: Kind.primary,
        expand: true,
        busy: _busy,
        onTap: _token.text.trim().isEmpty ? null : _submit,
      ),
      const SizedBox(height: 12),
      GButton(
        'Create a token on Vercel',
        icon: LucideIcons.externalLink,
        expand: true,
        onTap: () => openUrl(context, tokenPage),
      ),
      const SizedBox(height: 24),
      const Note('The token is encrypted on this device and sent only to api.vercel.com.', icon: LucideIcons.lock),
    ],
  );
}
