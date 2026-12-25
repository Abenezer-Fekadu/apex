import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// Geist colour tokens (the design system Vercel's dashboard is built on).
class Geist extends ThemeExtension<Geist> {
  final bool dark;
  final Color bg1, bg2, g100, g200, g300, border, g500, g700, muted, fg;
  final Color blue, red, amber, green, teal, redFill;
  const Geist._({
    required this.dark,
    required this.bg1,
    required this.bg2,
    required this.g100,
    required this.g200,
    required this.g300,
    required this.border,
    required this.g500,
    required this.g700,
    required this.muted,
    required this.fg,
    required this.blue,
    required this.red,
    required this.amber,
    required this.green,
    required this.teal,
    required this.redFill,
  });

  static const darkTokens = Geist._(
    dark: true,
    bg1: Color(0xFF0A0A0A),
    bg2: Color(0xFF000000),
    g100: Color(0xFF1A1A1A),
    g200: Color(0xFF1F1F1F),
    g300: Color(0xFF292929),
    border: Color(0xFF2E2E2E),
    g500: Color(0xFF454545),
    g700: Color(0xFF8F8F8F),
    muted: Color(0xFFA1A1A1),
    fg: Color(0xFFEDEDED),
    blue: Color(0xFF52A8FF),
    red: Color(0xFFFF6166),
    amber: Color(0xFFFF990A),
    green: Color(0xFF62C073),
    teal: Color(0xFF50E3C2),
    redFill: Color(0xFFDA3036),
  );
  static const lightTokens = Geist._(
    dark: false,
    bg1: Color(0xFFFFFFFF),
    bg2: Color(0xFFFAFAFA),
    g100: Color(0xFFF2F2F2),
    g200: Color(0xFFEBEBEB),
    g300: Color(0xFFE6E6E6),
    border: Color(0xFFEAEAEA),
    g500: Color(0xFFC9C9C9),
    g700: Color(0xFF7D7D7D),
    muted: Color(0xFF666666),
    fg: Color(0xFF171717),
    blue: Color(0xFF0068D6),
    red: Color(0xFFCB2A2F),
    amber: Color(0xFFA35200),
    green: Color(0xFF297A3A),
    teal: Color(0xFF45DEC4),
    redFill: Color(0xFFDA3036),
  );

  @override
  Geist copyWith() => this;
  @override
  Geist lerp(Geist? other, double t) => t < .5 ? this : (other ?? this);
}

extension GeistContext on BuildContext {
  Geist get g => Theme.of(this).extension<Geist>()!;
}

TextStyle sans(double size, {FontWeight w = FontWeight.w400, Color? color, double? height, double? spacing}) =>
    TextStyle(
      fontFamily: 'Geist',
      fontSize: size,
      fontWeight: w,
      fontVariations: [FontVariation.weight(w.value.toDouble())],
      color: color,
      height: height ?? 1.4,
      letterSpacing: spacing ?? (size >= 20 ? -size * 0.04 : (size >= 16 ? -size * 0.02 : 0)),
    );

TextStyle mono(double size, {FontWeight w = FontWeight.w400, Color? color, double? height}) => TextStyle(
  fontFamily: 'GeistMono',
  fontSize: size,
  fontWeight: w,
  fontVariations: [FontVariation.weight(w.value.toDouble())],
  color: color,
  height: height ?? 1.5,
  letterSpacing: 0,
);

ThemeData buildTheme(Geist g) {
  final base = ThemeData(brightness: g.dark ? Brightness.dark : Brightness.light, fontFamily: 'Geist');
  return base.copyWith(
    extensions: [g],
    scaffoldBackgroundColor: g.bg2,
    canvasColor: g.bg2,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    colorScheme: base.colorScheme.copyWith(
      primary: g.fg,
      onPrimary: g.bg1,
      surface: g.bg1,
      onSurface: g.fg,
      error: g.red,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: g.fg,
      selectionHandleColor: g.blue,
      selectionColor: g.blue.withValues(alpha: .3),
    ),
    textTheme: base.textTheme.apply(fontFamily: 'Geist', bodyColor: g.fg, displayColor: g.fg),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}
