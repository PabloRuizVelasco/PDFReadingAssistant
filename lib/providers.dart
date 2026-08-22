import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_controller.dart';
import '../models/models.dart';
import '../services/ai_services.dart';
import '../services/library_repository.dart';

final appControllerProvider = ChangeNotifierProvider<AppController>((ref) {
  throw UnimplementedError('appControllerProvider must be overridden');
});

final supabaseReadyProvider = Provider<bool>((ref) {
  return ref.watch(appControllerProvider).settings.clientReady;
});

final supabaseClientProvider = Provider<SupabaseClient>((ref) {
  final ready = ref.watch(supabaseReadyProvider);
  if (!ready) {
    throw StateError('Supabase is not initialized');
  }
  return ref.watch(appControllerProvider).client;
});

final authStateProvider = StreamProvider<AuthState?>((ref) {
  if (!ref.watch(supabaseReadyProvider)) {
    return Stream.value(null);
  }
  return ref.watch(supabaseClientProvider).auth.onAuthStateChange;
});

final currentUserProvider = Provider<User?>((ref) {
  if (!ref.watch(supabaseReadyProvider)) return null;
  final async = ref.watch(authStateProvider);
  return async.valueOrNull?.session?.user ??
      ref.watch(supabaseClientProvider).auth.currentUser;
});

final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository(ref.watch(supabaseClientProvider));
});

final documentsProvider = FutureProvider<List<LibraryDocument>>((ref) async {
  ref.watch(currentUserProvider);
  return ref.watch(libraryRepositoryProvider).listDocuments();
});

final ingestServiceProvider = Provider<PdfIngestService>((ref) {
  return PdfIngestService(
    ref.watch(supabaseClientProvider),
    ref.watch(libraryRepositoryProvider),
  );
});

final aiServiceProvider = Provider<AiAssistantService>((ref) {
  final settings = ref.watch(appControllerProvider).settings;
  return AiAssistantService(
    ref.watch(supabaseClientProvider),
    settings.supabaseUrl,
    settings.supabaseAnonKey,
  );
});
