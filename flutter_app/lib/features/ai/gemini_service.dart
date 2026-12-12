import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/user_friendly_error.dart';
import '../../core/supabase/supabase_service.dart';

/// The single built-in AI assistant.
///
/// Calls the `ai-chat` Supabase Edge Function, which routes to a free-tier
/// provider in priority order: Groq (`GROQ_API_KEY`) -> OpenRouter
/// (`OPENROUTER_API_KEY`) -> Gemini (`GEMINI_API_KEY`). All keys live only
/// as server-side secrets — the APK never bundles an AI key.
class GeminiService {
  GeminiService(this._supabase);

  final SupabaseService _supabase;

  Future<String> ask({
    required String prompt,
    List<Map<String, String>> history = const [],
  }) async {
    final clean = prompt.trim();
    if (clean.isEmpty) return '';
    try {
      await _supabase.ensureInitialized();
      final response = await _supabase.client.functions.invoke(
        'ai-chat',
        body: {'prompt': clean, 'history': history},
      );
      final data = response.data as Map<String, dynamic>?;
      final text = data?['text'] as String? ?? '';
      if (text.isNotEmpty) return text;
    } catch (_) {
      // Any failure (thrown, non-2xx, or an empty answer) is the same
      // outcome for the person, and is worded below.
    }
    throw const AssistantUnavailableException();
  }
}

final geminiServiceProvider = Provider<GeminiService>((ref) {
  return GeminiService(ref.watch(supabaseServiceProvider));
});
