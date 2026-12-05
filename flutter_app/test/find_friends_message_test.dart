import 'package:chat_pro/features/chats/find_friends_screen.dart';
import 'package:chat_pro/features/social/friend_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Find Friends puts two actions on every row: the relation chip and Message.
/// Message opens a thread, so it must stay off a stranger's row - a stranger
/// sees Add Friend and nothing else.
void main() {
  test('Message is offered only once the relation is accepted', () {
    expect(showsMessageAction(FriendStatus.friends), isTrue);
    expect(showsMessageAction(FriendStatus.none), isFalse);
    expect(showsMessageAction(FriendStatus.requestedOut), isFalse);
    expect(showsMessageAction(FriendStatus.requestedIn), isFalse);
  });
}
