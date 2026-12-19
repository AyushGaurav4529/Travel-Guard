import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'core/api.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';

const apiBaseUrl = String.fromEnvironment('API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Release builds must use an encrypted connection.
  if (kReleaseMode && !apiBaseUrl.startsWith('https://')) {
    runApp(const MaterialApp(
      home: Scaffold(
        body: Center(child: Text('Build error: API_BASE_URL must use https.')),
      ),
    ));
    return;
  }
  final api = ApiClient(baseUrl: apiBaseUrl, store: const SecureKeyStore());
  await api.restore();
  runApp(TravelGuardApp(api: api));
}

class TravelGuardApp extends StatelessWidget {
  const TravelGuardApp({super.key, required this.api});
  final ApiClient api;

  ThemeData _theme(Brightness brightness) => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF00695C), brightness: brightness),
        inputDecorationTheme:
            const InputDecorationTheme(border: OutlineInputBorder()),
      );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: api.signedIn,
      builder: (context, signedIn, _) => MaterialApp(
        // A new key drops every open page when the user signs in or out.
        key: ValueKey(signedIn),
        title: 'TravelGuard AI',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: signedIn ? HomeScreen(api: api) : AuthScreen(api: api),
      ),
    );
  }
}
