import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// How the user likes the app to look. Saved on the phone.
class Look {
  const Look({
    this.accent = 'mono',
    this.card = 'glow',
    this.corners = 'round',
    this.compact = false,
    this.projects = 'cards',
    this.start = 0,
    this.home = homeCards,
  });
  final String accent, card, corners, projects;
  final bool compact;
  final int start;

  /// Home cards to show, in order.
  final List<String> home;

  static const homeCards = ['status', 'attention', 'building', 'projects', 'numbers', 'activity', 'recent', 'spend'];

  /// The outlined look of version 2.0.
  static const classic = Look(card: 'line', corners: 'soft');

  factory Look.fromJson(Map<String, dynamic> j) {
    // Saved by 2.0: its defaults become the fluid ones, anything the user picked stays.
    final old = j['v'] == null;
    final card = '${j['card'] ?? 'glow'}', corners = '${j['corners'] ?? 'round'}';
    final home = [for (final h in (j['home'] as List?) ?? homeCards) h == 'pinned' ? 'projects' : '$h'];
    return Look(
      accent: accents.containsKey(j['accent']) ? j['accent'] as String : 'mono',
      card: old && card == 'line' ? 'glow' : card,
      corners: old && corners == 'soft' ? 'round' : corners,
      compact: j['compact'] == true,
      projects: '${j['projects'] ?? 'cards'}',
      start: ((j['start'] as num?) ?? 0).toInt().clamp(0, 3),
      home: [
        if (old && !home.contains('status')) 'status',
        for (final h in home)
          if (homeCards.contains(h)) h,
      ],
    );
  }
  Map<String, dynamic> toJson() => {
    'v': 2,
    'accent': accent,
    'card': card,
    'corners': corners,
    'compact': compact,
    'projects': projects,
    'start': start,
    'home': home,
  };
  Look copy({
    String? accent,
    String? card,
    String? corners,
    bool? compact,
    String? projects,
    int? start,
    List<String>? home,
  }) => Look(
    accent: accent ?? this.accent,
    card: card ?? this.card,
    corners: corners ?? this.corners,
    compact: compact ?? this.compact,
    projects: projects ?? this.projects,
    start: start ?? this.start,
    home: home ?? this.home,
  );
}

/// Accent choices: name, colour on light, colour on dark. All readable as a button behind white (light) or black (dark).
const accents = <String, (String, Color, Color)>{
  'mono': ('Mono', Color(0xFF171717), Color(0xFFEDEDED)),
  'blue': ('Blue', Color(0xFF0068D6), Color(0xFF52A8FF)),
  'purple': ('Purple', Color(0xFF7820BC), Color(0xFFBF7AF0)),
  'pink': ('Pink', Color(0xFFBD2864), Color(0xFFF75F8F)),
  'green': ('Green', Color(0xFF107D32), Color(0xFF62C073)),
  'amber': ('Amber', Color(0xFFA35200), Color(0xFFFF990A)),
  'teal': ('Teal', Color(0xFF067A6E), Color(0xFF0AC7B4)),
};

/// Geist colour tokens (the design system Vercel's dashboard is built on).
class Geist extends ThemeExtension<Geist> {
  final bool dark;
  final Color bg1, bg2, g100, g200, g300, border, g500, g700, muted, fg;
  final Color blue, red, amber, green, teal, redFill;

  /// Main buttons, switches and the selected tab.
  final Color accent;
  final double radius;
  final String card;
  final bool compact;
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
    required this.accent,
    this.radius = 14,
    this.card = 'line',
    this.compact = false,
  });

  Geist styled(Look k) => Geist._(
    dark: dark,
    bg1: bg1,
    bg2: bg2,
    g100: g100,
    g200: g200,
    g300: g300,
    border: border,
    g500: g500,
    g700: g700,
    muted: muted,
    fg: fg,
    blue: blue,
    red: red,
    amber: amber,
    green: green,
    teal: teal,
    redFill: redFill,
    accent: dark ? accents[k.accent]!.$3 : accents[k.accent]!.$2,
    radius: switch (k.corners) {
      'sharp' => 4,
      'round' => 24,
      _ => 14,
    },
    card: k.card,
    compact: k.compact,
  );

  /// Corners for buttons and fields, in step with the cards.
  double get r2 => radius >= 24 ? 99 : (radius * .72);
  Color get onAccent => dark ? const Color(0xFF0A0A0A) : const Color(0xFFFFFFFF);

  BoxDecoration surface([Color? line]) => BoxDecoration(
    color: card == 'fill' ? g100 : bg1,
    // Lit from above, like the coloured cards but without a colour.
    gradient: card != 'glow'
        ? null
        : LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark ? const [Color(0xFF1C1C1E), Color(0xFF111112)] : const [Color(0xFFFFFFFF), Color(0xFFFCFCFD)],
          ),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color:
          line ??
          (card == 'line'
              ? border
              : card == 'glow'
              ? (dark ? const Color(0x14FFFFFF) : const Color(0x10000000))
              : (card == 'raised' ? border.withValues(alpha: .5) : g100)),
    ),
    boxShadow: card != 'raised' && (card != 'glow' || dark)
        ? null
        : [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? .5 : .07),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
  );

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
    accent: Color(0xFFEDEDED),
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
    accent: Color(0xFF171717),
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
      primary: g.accent,
      onPrimary: g.onAccent,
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
