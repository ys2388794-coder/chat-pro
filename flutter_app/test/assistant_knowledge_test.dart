import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The assistant answers questions about Chat Pro from APP_KNOWLEDGE inside
/// `supabase/functions/ai-chat/index.ts`, and from nothing else. If that text
/// drifts from the app, users get confident wrong answers, so these checks pin
/// the parts that are easy to get wrong: the privacy wording, the limits the
/// app enforces, and the features it does not have.
void main() {
  late String knowledge;

  setUpAll(() {
    final file = File('../supabase/functions/ai-chat/index.ts');
    expect(file.existsSync(), isTrue,
        reason: 'the ai-chat function must stay in the repository');
    final source = file.readAsStringSync();
    final start = source.indexOf('const APP_KNOWLEDGE = `');
    expect(start, greaterThanOrEqualTo(0));
    final end = source.indexOf('`;', start);
    expect(end, greaterThan(start));
    knowledge = source.substring(start, end);
  });

  test('says plainly that messages are not end-to-end encrypted', () {
    // messages.body is stored on the server as plain text, so the knowledge
    // may not promise privacy the code does not provide.
    expect(knowledge, contains('not end-to-end encrypted'));
    expect(knowledge, contains('the server can read it'));
    // The exact claim an earlier draft made, and the one users would repeat.
    expect(knowledge, isNot(contains('Direct chats are end-to-end encrypted')));
  });

  test('describes the five tabs and the limits the app enforces', () {
    for (final tab in ['Chats', 'Groups', 'Calls', 'Search', 'Profile']) {
      expect(knowledge, contains(tab));
    }
    expect(knowledge, contains('256'));
    expect(knowledge, contains('5,000'));
  });

  test('covers the four things people ask about most', () {
    expect(knowledge, contains('New chat'));
    expect(knowledge, contains('Document / file'));
    expect(knowledge, contains('NOTES'));
    expect(knowledge, contains('Security code'));
  });

  test('keeps the list of missing features explicit', () {
    expect(knowledge, contains('NOT IN THIS VERSION'));
    for (final missing in [
      'no polls',
      'no group calls',
      'no light theme',
    ]) {
      expect(knowledge, contains(missing));
    }
  });
}
