import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'screens/auth_screen.dart';
import 'screens/home_shell.dart';
import 'screens/profile_setup_screen.dart';
import 'services/api_client.dart';
import 'services/local_store.dart';
import 'state/app_state.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(ApiClient(), LocalStore());
  state.bootstrap();
  runApp(ChangeNotifierProvider.value(value: state, child: const MoonTimeApp()));
}

class MoonTimeApp extends StatelessWidget {
  const MoonTimeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MoonTime',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const AuthGate(),
    );
  }
}

/// Routes by authentication state (Figure 3.3: sign in -> first-login profile -> dashboard).
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return switch (app.status) {
      AuthStatus.signedOut => const AuthScreen(),
      AuthStatus.needsProfile => const ProfileSetupScreen(),
      AuthStatus.signedIn => const HomeShell(),
      AuthStatus.unknown => Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('🌙', style: TextStyle(fontSize: 56)),
                const SizedBox(height: 16),
                if (app.lastError == null)
                  const CircularProgressIndicator()
                else ...[
                  Text(app.lastError!, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: app.refresh, child: const Text('Try again')),
                  TextButton(onPressed: app.logout, child: const Text('Sign out')),
                ],
              ]),
            ),
          ),
        ),
    };
  }
}
