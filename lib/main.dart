import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/session.dart';
import 'core/theme.dart';
import 'core/updater.dart';
import 'core/watcher.dart';
import 'screens/deployment.dart';
import 'screens/login.dart';
import 'screens/project.dart';
import 'screens/shell.dart';
import 'screens/update.dart';
import 'widgets/page.dart';
import 'widgets/ui.dart' show openUrl;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Geist'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  session = Session(KeychainStore(), await SharedPreferences.getInstance());
  await session.restore();
  updater = Updater(session.prefs, AndroidInstaller(), known: session.signedIn);
  updater.start();
  // Older versions kept a GitHub token for updates. They are public now, so it goes.
  KeychainStore('apex.updates').clear().catchError((Object _) {});
  watcher = Watcher(session)
    ..onOpen = _open
    ..onVisit = _visit;
  runApp(const ApexApp());
  // After the first frame, so a tapped notification has a screen to open on.
  WidgetsBinding.instance.addPostFrameCallback((_) => watcher.start());
}

final _nav = GlobalKey<NavigatorState>();

/// Opens what a notification or widget points at, in the scope it came from.
Future<void> _open(String target) async {
  if (!session.signedIn) return;
  final u = Uri.tryParse(target);
  if (u == null) return;
  final q = u.queryParameters;
  final a = session.accounts.where((x) => x.key == q['a']).firstOrNull;
  final s = a?.scopes.where((x) => (x.id ?? '') == q['s']).firstOrNull;
  if (a != null && s != null && (a != session.account || s.id != session.scope?.id)) {
    await session.select(a, s);
    await WidgetsBinding.instance.endOfFrame; // Let the screens of the old scope go first.
  }
  final nav = _nav.currentState;
  if (nav == null) return;
  final parts = u.pathSegments.where((r) => r.isNotEmpty).toList();
  final id = parts.length > 1 ? parts[1] : null;
  final Widget page;
  if (parts.firstOrNull == 'deployment' && id != null) {
    page = DeploymentScreen(id: id);
  } else if (parts.firstOrNull == 'project' && id != null) {
    page = ProjectScreen(id: id, name: '');
  } else if (parts.firstOrNull == 'update') {
    page = const UpdateScreen();
  } else {
    nav.popUntil((r) => r.isFirst);
    return;
  }
  nav.push(MaterialPageRoute<void>(builder: (_) => page));
}

void _visit(String url) {
  final c = _nav.currentContext;
  if (c != null) openUrl(c, url);
}

class ApexApp extends StatelessWidget {
  const ApexApp({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => MaterialApp(
      title: 'Apex',
      navigatorKey: _nav,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Geist.lightTokens.styled(session.look)),
      darkTheme: buildTheme(Geist.darkTokens.styled(session.look)),
      themeMode: switch (session.themeMode) {
        'dark' => ThemeMode.dark,
        'light' => ThemeMode.light,
        _ => ThemeMode.system,
      },
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: (context.g.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: context.g.dark ? Brightness.light : Brightness.dark,
          systemNavigationBarContrastEnforced: false,
        ),
        child: child!,
      ),
      // A new key per account + scope drops every screen that belonged to the previous one.
      home: session.signedIn
          ? Shell(key: ValueKey('${session.account!.key}/${session.scope!.id}'))
          : const LoginScreen(),
    ),
  );
}
