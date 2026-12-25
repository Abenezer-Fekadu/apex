import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/session.dart';
import 'core/theme.dart';
import 'core/updater.dart';
import 'screens/login.dart';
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
  runApp(const ApexApp());
}

class ApexApp extends StatelessWidget {
  const ApexApp({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => MaterialApp(
      title: 'Apex',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Geist.lightTokens),
      darkTheme: buildTheme(Geist.darkTokens),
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
