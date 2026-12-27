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
import 'widgets/page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Geist'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  session = Session(KeychainStore(), await SharedPreferences.getInstance());
  await session.restore();
  updater = Updater(KeychainStore('apex.updates'), session.prefs, AndroidInstaller());
  updater.start();
  watcher = Watcher(session)..onOpen = _open;
  runApp(const ApexApp());
  // After the first frame, so a tapped notification has a screen to open on.
  WidgetsBinding.instance.addPostFrameCallback((_) => watcher.start());
}

final _nav = GlobalKey<NavigatorState>();

/// Opens what a notification or widget points at.
void _open(String target) {
  final nav = _nav.currentState;
  if (nav == null || !session.signedIn) return;
  final [kind, ...rest] = target.split('/');
  final id = rest.where((r) => r.isNotEmpty).firstOrNull;
  final Widget page;
  if (kind == 'deployment' && id != null) {
    page = DeploymentScreen(id: id);
  } else if (kind == 'project' && id != null) {
    page = ProjectScreen(id: id, name: '');
  } else {
    nav.popUntil((r) => r.isFirst);
    return;
  }
  nav.push(MaterialPageRoute<void>(builder: (_) => page));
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
