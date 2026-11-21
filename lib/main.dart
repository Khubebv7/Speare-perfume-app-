import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_screen.dart';
import 'shell.dart';

// Public client config only. The publishable key is safe to ship; RLS is the security boundary.
// Never put a service-role key here.
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

const gold = Color(0xFFC9A646);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabaseUrl.isEmpty || supabasePublishableKey.isEmpty) {
    runApp(const _MissingConfig());
    return;
  }
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabasePublishableKey);
  runApp(const SpeareApp());
}

ThemeData speareTheme() => ThemeData(
  colorScheme: ColorScheme.fromSeed(
    seedColor: gold,
    brightness: Brightness.dark,
    primary: gold,
    surface: const Color(0xFF111111),
  ),
  scaffoldBackgroundColor: const Color(0xFF0A0A0A),
  appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF0A0A0A), foregroundColor: gold, centerTitle: true),
);

class SpeareApp extends StatelessWidget {
  const SpeareApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SPEARE',
      theme: speareTheme(),
      home: StreamBuilder<AuthState>(
        stream: Supabase.instance.client.auth.onAuthStateChange,
        builder: (context, _) {
          // Account required: no guest mode.
          final signedIn = Supabase.instance.client.auth.currentSession != null;
          return signedIn ? const MainShell() : const AuthScreen();
        },
      ),
    );
  }
}

class _MissingConfig extends StatelessWidget {
  const _MissingConfig();

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: speareTheme(),
    home: const Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Missing SUPABASE_URL / SUPABASE_PUBLISHABLE_KEY.\n'
            'Run with --dart-define-from-file=.env.json (see README).',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ),
  );
}
