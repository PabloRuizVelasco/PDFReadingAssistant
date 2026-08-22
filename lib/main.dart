import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app_controller.dart';
import 'providers.dart';
import 'screens/auth_screen.dart';
import 'screens/library_screen.dart';
import 'screens/setup_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();
  final app = AppController();
  await app.load();
  runApp(
    ProviderScope(
      overrides: [appControllerProvider.overrideWith((ref) => app)],
      child: const AiPdfApp(),
    ),
  );
}

class AiPdfApp extends ConsumerWidget {
  const AiPdfApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appControllerProvider).settings;
    return MaterialApp(
      title: 'AI PDF Reader',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1F4E3D),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1F4E3D),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: !settings.hasCredentials
          ? const SetupScreen()
          : !settings.clientReady
              ? const Scaffold(body: Center(child: CircularProgressIndicator()))
              : const AuthGate(),
    );
  }
}

class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) {
      return const AuthScreen();
    }
    return const LibraryScreen();
  }
}
