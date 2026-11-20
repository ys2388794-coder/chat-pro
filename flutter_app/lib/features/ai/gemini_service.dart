import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/supabase/supabase_service.dart';

/// The single built-in AI assistant, powered by Google Gemini.
///
/// The Gemini API key lives only in the `gemini-chat` Supabase Edge
/// Function (server-side secret). The APK sends chat turns to that proxy
/// and receives the assistant reply — the key is never bundled in the app.
class GeminiService {
  GeminiService(this._supabase);

  final SupabaseService _supabase;

  Future<String> ask({
    required String prompt,
    List<Map<String, String>> history = const [],
  }) async {
    final clean = prompt.trim();
    if (clean.isEmpty) return '';
    await _supabase.ensureInitialized();
    try {
      final response = await _supabase.client.functions.invoke(
        'gemini-chat',
        body: {'prompt': clean, 'history': history},
      );
      final data = response.data as Map<String, dynamic>?;
      final text = data?['text'] as String? ?? '';
      if (text.isEmpty) throw const BackendUnavailableException();
      return text;
    } on BackendUnavailableException {
      rethrow;
    } catch (_) {
      throw const BackendUnavailableException();
    }
  }
}

final geminiServiceProvider = Provider<GeminiService>((ref) {
  return GeminiService(ref.watch(supabaseServiceProvider));
});
