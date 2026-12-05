import 'package:chat_pro/core/supabase/supabase_chat_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<Map<String, dynamic>> rows(int count, {int start = 0}) => [
        for (var i = 0; i < count; i++)
          {'id': 'row-${start + i}', 'body': 'm${start + i}'},
      ];

  group('SupabaseChatService.walkPages', () {
    test('a short first page ends the walk', () async {
      final offsets = <int>[];
      final out = await SupabaseChatService.walkPages(
        (from, count) async {
          offsets.add(from);
          return rows(3);
        },
        pageSize: 200,
      );

      expect(offsets, [0]);
      expect(out, hasLength(3));
    });

    test('a full page is followed by the next one', () async {
      final offsets = <int>[];
      final out = await SupabaseChatService.walkPages(
        (from, count) async {
          offsets.add(from);
          return from == 0 ? rows(200) : rows(2, start: 200);
        },
        pageSize: 200,
      );

      expect(offsets, [0, 200]);
      expect(out, hasLength(202));
      expect(out.last['id'], 'row-201');
    });

    test('the cap stops a group that never runs short', () async {
      var calls = 0;
      final out = await SupabaseChatService.walkPages(
        (from, count) async {
          calls++;
          return rows(200, start: from);
        },
        pageSize: 200,
        maxPages: 3,
      );

      expect(calls, 3);
      expect(out, hasLength(600));
    });

    test('an empty queue costs one call and returns nothing', () async {
      var calls = 0;
      final out = await SupabaseChatService.walkPages(
        (from, count) async {
          calls++;
          return const [];
        },
        pageSize: 200,
      );

      expect(calls, 1);
      expect(out, isEmpty);
    });

    test('offsets advance by what was collected, not by page number', () async {
      final offsets = <int>[];
      await SupabaseChatService.walkPages(
        (from, count) async {
          offsets.add(from);
          if (from == 0) return rows(200);
          if (from == 200) return rows(200, start: 200);
          return rows(5, start: 400);
        },
        pageSize: 200,
      );

      expect(offsets, [0, 200, 400]);
    });
  });
}
