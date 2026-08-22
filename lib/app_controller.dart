import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_constants.dart';

class AppSettings {
  const AppSettings({
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    required this.clientReady,
  });

  final String supabaseUrl;
  final String supabaseAnonKey;
  final bool clientReady;

  bool get hasCredentials =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  AppSettings copyWith({
    String? supabaseUrl,
    String? supabaseAnonKey,
    bool? clientReady,
  }) {
    return AppSettings(
      supabaseUrl: supabaseUrl ?? this.supabaseUrl,
      supabaseAnonKey: supabaseAnonKey ?? this.supabaseAnonKey,
      clientReady: clientReady ?? this.clientReady,
    );
  }
}

class AppController extends ChangeNotifier {
  AppController();

  AppSettings settings = const AppSettings(
    supabaseUrl: '',
    supabaseAnonKey: '',
    clientReady: false,
  );

  Future<void> load() async {
    const envUrl = String.fromEnvironment('SUPABASE_URL');
    const envKey = String.fromEnvironment('SUPABASE_ANON_KEY');
    final prefs = await SharedPreferences.getInstance();
    final url = envUrl.isNotEmpty ? envUrl : (prefs.getString(kPrefsUrl) ?? '');
    final key =
        envKey.isNotEmpty ? envKey : (prefs.getString(kPrefsAnonKey) ?? '');
    settings = AppSettings(
      supabaseUrl: url.trim(),
      supabaseAnonKey: key.trim(),
      clientReady: false,
    );
    if (settings.hasCredentials) {
      try {
        await _initSupabase();
      } catch (error) {
        settings = settings.copyWith(clientReady: false);
        debugPrint('Supabase init failed: $error');
      }
    }
    notifyListeners();
  }

  Future<void> saveCredentials({
    required String url,
    required String anonKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kPrefsUrl, url.trim());
    await prefs.setString(kPrefsAnonKey, anonKey.trim());
    settings = AppSettings(
      supabaseUrl: url.trim(),
      supabaseAnonKey: anonKey.trim(),
      clientReady: false,
    );
    await _initSupabase();
    notifyListeners();
  }

  Future<void> _initSupabase() async {
    if (settings.clientReady) return;
    await Supabase.initialize(
      url: settings.supabaseUrl,
      publishableKey: settings.supabaseAnonKey,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
        detectSessionInUri: true,
      ),
    );
    settings = settings.copyWith(clientReady: true);
  }

  SupabaseClient get client => Supabase.instance.client;
}
