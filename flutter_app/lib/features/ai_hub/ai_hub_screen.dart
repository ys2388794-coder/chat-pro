import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import 'ai_hub_service.dart';

/// Multi-Model AI Hub Screen supporting Google AI Studio (Gemini), Groq (Llama/Kimi),
/// OpenRouter (DeepSeek :free), and Hugging Face with local BYO free-tier API keys.
class AiHubScreen extends ConsumerStatefulWidget {
  const AiHubScreen({super.key});

  @override
  ConsumerState<AiHubScreen> createState() => _AiHubScreenState();
}

class _AiHubScreenState extends ConsumerState<AiHubScreen> {
  final _promptCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  AiProviderId _selectedProvider = AiProviderId.gemini;
  final List<AiChatMessage> _messages = [];
  bool _generating = false;

  static const _quickPrompts = [
    'Summarize my day in 3 bullet points',
    'Translate this text to natural Arabic & English',
    'Draft a friendly reply for a group chat',
    'Brainstorm 5 creative status ideas',
  ];

  @override
  void dispose() {
    _promptCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendPrompt([String? preset]) async {
    final text = (preset ?? _promptCtrl.text).trim();
    if (text.isEmpty || _generating) return;

    _promptCtrl.clear();
    setState(() {
      _messages.add(
        AiChatMessage(
          role: 'user',
          text: text,
          providerLabel: _selectedProvider.displayName,
          timestamp: DateTime.now(),
        ),
      );
      _generating = true;
    });
    _scrollToBottom();

    try {
      final reply = await ref.read(aiHubServiceProvider).sendPrompt(
            provider: _selectedProvider,
            prompt: text,
            history: _messages,
          );
      if (mounted) {
        setState(() {
          _messages.add(
            AiChatMessage(
              role: 'assistant',
              text: reply,
              providerLabel: '${_selectedProvider.displayName} · ${_selectedProvider.defaultModel}',
              timestamp: DateTime.now(),
            ),
          );
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _messages.add(
            AiChatMessage(
              role: 'assistant',
              text: '⚠️ ${e.toString().replaceFirst('Bad state: ', '')}',
              providerLabel: _selectedProvider.displayName,
              timestamp: DateTime.now(),
            ),
          );
        });
      }
    } finally {
      if (mounted) {
        setState(() => _generating = false);
        _scrollToBottom();
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _openQuickApiKeyDialog() async {
    final ai = ref.read(aiHubServiceProvider);
    final currentKey = await ai.getApiKey(_selectedProvider) ?? '';
    final keyCtrl = TextEditingController(text: currentKey);

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${_selectedProvider.displayName} Key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Stored encrypted on-device only. Never sent to any Chat Pro server.'),
            const SizedBox(height: 12),
            TextField(
              controller: keyCtrl,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'Free-tier API Key',
                hintText: 'Paste key for ${_selectedProvider.defaultModel}',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await ai.saveApiKey(_selectedProvider, keyCtrl.text);
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Save Key'),
          ),
        ],
      ),
    );
    keyCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Multi-Model AI Hub'),
        actions: [
          IconButton(
            tooltip: 'Configure Free API Key',
            icon: const Icon(Icons.vpn_key_outlined),
            onPressed: _openQuickApiKeyDialog,
          ),
          if (_messages.isNotEmpty)
            IconButton(
              tooltip: 'Clear Thread',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () => setState(() => _messages.clear()),
            ),
        ],
      ),
      body: Column(
        children: [
          // Model / Provider Selector Strip
          SizedBox(
            height: 46,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: AiProviderId.values.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final p = AiProviderId.values[i];
                return ChoiceChip(
                  label: Text(p.displayName),
                  selected: p == _selectedProvider,
                  onSelected: (_) => setState(() => _selectedProvider = p),
                );
              },
            ),
          ),
          const SizedBox(height: 6),

          Expanded(
            child: _messages.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Icon(Icons.auto_awesome_rounded, size: 48, color: theme.colorScheme.primary),
                      const SizedBox(height: 10),
                      Text(
                        'Zero-Cost BYO AI Assistant',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Connect your free-tier keys from Google AI Studio (Gemini), Groq (Llama/Kimi), OpenRouter (DeepSeek), or Hugging Face.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 20),
                      for (final prompt in _quickPrompts) ...[
                        FlatSurfaceCard(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          onTap: () => _sendPrompt(prompt),
                          child: Row(
                            children: [
                              const Icon(Icons.bolt_rounded, size: 18),
                              const SizedBox(width: 10),
                              Expanded(child: Text(prompt, style: const TextStyle(fontWeight: FontWeight.w600))),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  )
                : ListView.separated(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final msg = _messages[i];
                      final isUser = msg.role == 'user';
                      return Align(
                        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                        child: FlatSurfaceCard(
                          color: isUser
                              ? theme.colorScheme.primaryContainer
                              : theme.colorScheme.surfaceContainerLowest,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    isUser ? 'You' : msg.providerLabel,
                                    style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  if (!isUser) ...[
                                    const SizedBox(width: 8),
                                    InkWell(
                                      onTap: () {
                                        Clipboard.setData(ClipboardData(text: msg.text));
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(content: Text('Copied AI response')),
                                        );
                                      },
                                      child: const Icon(Icons.copy_rounded, size: 14),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 6),
                              SelectableText(msg.text),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          if (_generating) const LinearProgressIndicator(),

          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _promptCtrl,
                      minLines: 1,
                      maxLines: 4,
                      decoration: InputDecoration(
                        hintText: 'Ask ${_selectedProvider.displayName}...',
                      ),
                      onSubmitted: (_) => _sendPrompt(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    icon: const Icon(Icons.send_rounded),
                    onPressed: _generating ? null : () => _sendPrompt(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
