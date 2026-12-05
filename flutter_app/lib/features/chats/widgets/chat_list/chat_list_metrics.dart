/// Geometry of the Dark Trust chat list, in one place so the widgets and the
/// tests read the same numbers.
class ChatListMetrics {
  const ChatListMetrics._();

  /// Row height and horizontal padding ("72/16").
  static const double rowHeight = 72;
  static const double rowPadding = 16;

  /// Avatar: 48 square with a 13.5 corner radius.
  static const double avatarSize = 48;
  static const double avatarRadius = 13.5;

  /// Search pill: 44 high, 12 radius.
  static const double searchHeight = 44;
  static const double searchRadius = 12;

  /// Each swipe action is as tall as the row and at least this wide.
  static const double swipeActionWidth = 72;
}
