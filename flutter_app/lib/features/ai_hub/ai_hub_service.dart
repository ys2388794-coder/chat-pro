import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

enum AiProviderId {
  gemini('Google AI Studio (Gemini)', 'gemini-2.5-flash', 'ai_key_gemini'),
  groq('Groq (Llama / Kimi)', 'llama-3.3-70b-versatile', 'ai_key_groq'),
  openRouter('OpenRouter (DeepSeek Free)', 'deepseek/deepseek-r1:free', 'ai_key_openrouter'),
  huggingFace('Hugging Face Inference', 'Qwen/Qwen2.5-72B-Instruct', 'ai_key_huggingface');

  const AiProviderId(this.displayName, this.defaultModel, this.storageKey);
  final String displayName;
  final String defaultModel;
  final String storageKey;
}

class AiChatMessage {
  const AiChatMessage({
    required this.role, // 'user' | 'assistant'
    required this.text,
    required this.providerLabel,
    required this.timestamp,
  });

  final String role;
  final String text;
  final String providerLabel;
  final DateTime timestamp;
}

/// Zero-Cost Multi-Model AI Hub Service.
/// Routes requests directly from the user's device to free-tier AI APIs using
/// locally stored BYO (Bring-Your-Own) API keys in hardware-backed secure storage.
class AiHubService {
  AiHubService({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  Future<void> saveApiKey(AiProviderId provider, String apiKey) async {
    final clean = apiKey.trim();
    if (clean.isEmpty) {
      await _storage.delete(key: provider.storageKey);
    } else {
      await _storage.write(key: provider.storageKey, value: clean);
    }
  }

  Future<String?> getApiKey(AiProviderId provider) =>
      _storage.read(key: provider.storageKey);

  Future<String> sendPrompt({
    required AiProviderId provider,
    required String prompt,
    String? customModel,
    List<AiChatMessage> history = const [],
  }) async {
    final apiKey = await getApiKey(provider);
    if (apiKey == null || apiKey.trim().isEmpty) {
      throw StateError(
        'Missing free API key for ${provider.displayName}. Configure it in Settings → AI Hub.',
      );
    }

    final model = (customModel != null && customModel.trim().isNotEmpty)
        ? customModel.trim()
        : provider.defaultModel;

    switch (provider) {
      case AiProviderId.gemini:
        return _callGemini(apiKey, model, prompt, history);
      case AiProviderId.groq:
        return _callOpenAiCompatible(
          endpoint: 'https://api.groq.com/openai/v1/chat/completions',
          apiKey: apiKey,
          model: model,
          prompt: prompt,
          history: history,
        );
      case AiProviderId.openRouter:
        return _callOpenAiCompatible(
          endpoint: 'https://openrouter.ai/api/v1/chat/completions',
          apiKey: apiKey,
          model: model,
          prompt: prompt,
          history: history,
          extraHeaders: {'HTTP-Referer': 'https://chatpro.local', 'X-Title': 'Chat Pro'},
        );
      case AiProviderId.huggingFace:
        return _callOpenAiCompatible(
          endpoint: 'https://router.huggingface.co/v1/chat/completions',
          apiKey: apiKey,
          model: model,
          prompt: prompt,
          history: history,
        );
    }
  }

  Future<String> _callGemini(
    String apiKey,
    String model,
    String prompt,
    List<AiChatMessage> history,
  ) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
    );

    final contents = >[
      for (final h in history.take(10))
        {
          'role': h.role == 'assistant' ? 'model' : 'user',
          'parts': [
            {'text': h.text}
          ],
        },
      {
        'role': 'user',
        'parts': [
          {'text': prompt}
        ],
      },
    ];

    final resp = await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'contents': contents}),
    );

    if (resp.statusCode != 200) {
      throw StateError('Gemini API (${resp.statusCode}): ${resp.body}');
    }

    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List<dynamic>? ?? [];
    if (candidates.isEmpty) return '(Empty response)';
    final parts = (candidates.first['content']?['parts'] as List<dynamic>?) ?? [];
    return parts.map((p) => p['text']?.toString() ?? '').join('\n').trim();
  }

  Future<String> _callOpenAiCompatible({
    required String endpoint,
    required String apiKey,
    required String model,
    required String prompt,
    required List<AiChatMessage> history,
    Map<String, String> extraHeaders = const {},
  }) async {
    final messages = >[
      {'role': 'system', 'content': 'You are Chat Pro AI Assistant. Be helpful, clear, and concise.'},
      for (final h in history.take(10)) {'role': h.role, 'content': h.text},
      {'role': 'user', 'content': prompt},
    ];

    final resp = await http.post(
      Uri.parse(endpoint),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $apiKey',
        ...extraHeaders,
      },
      body: jsonEncode({
        'model': model,
        'messages': messages,
        'temperature': 0.7,
      }),
    );

    if (resp.statusCode != 200) {
      throw StateError('AI Provider (${resp.statusCode}): ${resp.body}');
    }

    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final choices = decoded['choices'] as List<dynamic>? ?? [];
    if (choices.isEmpty) return '(Empty response)';
    return (choices.first['message']?['content'] as String? ?? '').trim();
  }
}

final aiHubServiceProvider = Provider<AiHubService>((ref) => AiHubService());
