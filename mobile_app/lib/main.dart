import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'services/api_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiService.instance.init();
  runApp(const MuseCommunityApp());
}

class MuseCommunityApp extends StatelessWidget {
  const MuseCommunityApp({super.key});

  @override
  Widget build(BuildContext context) {
    final loggedIn = ApiService.instance.currentUser != null;

    return MaterialApp(
      title: 'Muse Community',
      debugShowCheckedModeBanner: false,
      theme: buildMuseTheme(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: loggedIn ? const HomeScreen() : const AuthScreen(),
    );
  }
}
