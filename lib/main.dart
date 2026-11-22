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

const ink = Color(0xFF0A0A0A);
const panel = Color(0xFF161512);

ThemeData speareTheme() => ThemeData(
  colorScheme: ColorScheme.fromSeed(
    seedColor: gold,
    brightness: Brightness.dark,
    primary: gold,
    onPrimary: ink,
    surface: const Color(0xFF111111),
  ),
  scaffoldBackgroundColor: ink,
  appBarTheme: const AppBarTheme(
    backgroundColor: ink,
    foregroundColor: gold,
    centerTitle: true,
    surfaceTintColor: Colors.transparent,
    titleTextStyle: TextStyle(color: gold, fontSize: 16, letterSpacing: 4, fontWeight: FontWeight.w500),
  ),
  cardTheme: CardThemeData(
    color: panel,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: gold.withValues(alpha: 0.15)),
    ),
  ),
  navigationBarTheme: NavigationBarThemeData(
    backgroundColor: ink,
    indicatorColor: gold.withValues(alpha: 0.18),
    labelTextStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 11, letterSpacing: 0.5)),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: panel,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: gold),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  ),
);

/// Gold SPEARE wordmark. ponytail: text-based until the owner supplies a logo file.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 20});
  final double size;

  @override
  Widget build(BuildContext context) => ShaderMask(
    shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFE9D38C), gold, Color(0xFF8C6E24)]).createShader(r),
    child: Text(
      'SPEARE',
      style: TextStyle(fontSize: size, letterSpacing: size / 3, fontWeight: FontWeight.w300, color: Colors.white),
    ),
  );
}

class SpeareApp extends StatefulWidget {
  const SpeareApp({super.key});

  @override
  State<SpeareApp> createState() => _SpeareAppState();
}

class _SpeareAppState extends State<SpeareApp> {
  bool _splash = true;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _splash = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SPEARE',
      theme: speareTheme(),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 500),
        child: _splash
            ? const SplashScreen()
            : StreamBuilder<AuthState>(
                stream: Supabase.instance.client.auth.onAuthStateChange,
                builder: (context, _) {
                  // Account required: no guest mode.
                  final signedIn = Supabase.instance.client.auth.currentSession != null;
                  return signedIn ? const MainShell() : const AuthScreen();
                },
              ),
      ),
    );
  }
}

/// Picks up where the native splash (same mark, same background) leaves off.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (context, t, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset('assets/logo.png', width: 160, height: 160),
            const SizedBox(height: 24),
            Opacity(
              opacity: t,
              child: Transform.translate(offset: Offset(0, 12 * (1 - t)), child: const Wordmark(size: 28)),
            ),
            const SizedBox(height: 8),
            Opacity(opacity: t, child: const Text('Discover. Collect. Share.')),
          ],
        ),
      ),
    ),
  );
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
