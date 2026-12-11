import 'package:flutter/material.dart';

import 'data/api_config.dart';
import 'models/user.dart';
import 'pages/login_page.dart';
import 'pages/settings_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Ladt de door de gebruiker ingestelde server-URL (default: localhost:8080).
  await ApiConfig.load();
  runApp(const MyApp());
}

/// Flow (nog visueel, API-koppeling volgt):
/// [LoginPage] --inloggen--> [SettingsPage] --uitloggen--> [LoginPage].
/// De [SettingsPage] is ook vóór aanmelden bereikbaar (⚙️ op het loginscherm)
/// om o.a. de server-URL in te stellen.
class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  /// Visuele "sessie" — later vervangen door de echte token-opslag
  /// (API: access + refresh tokens, `docs/API.md` §2).
  User? _currentUser;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KitchenSync',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo)),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo, brightness: Brightness.dark),
      ),
      themeMode: ThemeMode.system,
      home: _currentUser == null
          ? LoginPage(
              onLoggedIn: () => setState(() => _currentUser = const User(
                    email: 'tonyl@voorbeeld.be',
                    name: 'Tony Lievens',
                    allergens: ['Gluten', 'Lactose'],
                  )),
            )
          : SettingsPage(
              user: _currentUser!,
              household: const Household(
                id: 'visual',
                name: 'Het huishouden van Tony',
                role: HouseholdRole.owner,
                isCurrent: true,
              ),
              onLogout: () => setState(() => _currentUser = null),
            ),
    );
  }
}
