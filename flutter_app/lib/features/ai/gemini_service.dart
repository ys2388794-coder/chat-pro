import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/supabase/supabase_service.dart';

/// The single built-in AI assistant.
///
/// Calls the `ai-chat` Supabase Edge Function, which routes to a free-tier
/// provider in priority order: Groq (`GROQ_API_KEY`) -> OpenRouter
/// (`OPENROUTER_API_KEY`) -> Gemini (`GEMINI_API_KEY`). All keys live only
/// as server-side secrets — the APK never bundles an AI key. Falls back to
/// the legacy `gemini-chat` function when `ai-chat` is not deployed.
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
    for (final functionName in const ['ai-chat', 'gemini-chat']) {
      try {
        final response = await _supabase.client.functions.invoke(
          functionName,
          body: {'prompt': clean, 'history': history},
        );
        final data = response.data as Map<String, dynamic>?;
        final text = data?['text'] as String? ?? '';
        if (text.isNotEmpty) return text;
      } catch (_) {
        // Try the next function name, then give up politely below.
      }
    }
    throw const BackendUnavailableException();
  }
}

final geminiServiceProvider = Provider<GeminiService>((ref) {
  return GeminiService(ref.watch(supabaseServiceProvider));
});
