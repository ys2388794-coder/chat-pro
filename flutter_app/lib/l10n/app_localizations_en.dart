// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'Chat Pro';

  @override
  String get chats => 'Chats';

  @override
  String get statusAndFeed => 'Feed';

  @override
  String get groupsAndCommunities => 'Communities';

  @override
  String get aiHub => 'AI Hub';

  @override
  String get profile => 'Profile';

  @override
  String get search => 'Search @username or conversations...';

  @override
  String get yourNote => 'Your note';

  @override
  String get notePlaceholder => 'Note...';

  @override
  String get newNote => 'New Note (24h)';

  @override
  String get leaveNewNote => 'Leave a new note';

  @override
  String get deleteNote => 'Delete note';

  @override
  String get sharedWithMutual => 'Shared with mutual friends';

  @override
  String get sharedWithCloseFriends => 'Shared with Close Friends';

  @override
  String replyToUser(String username) {
    return 'Reply to @$username...';
  }

  @override
  String get pinned => 'Pinned';

  @override
  String get starred => 'Starred';

  @override
  String get lockedChats => 'Locked Chats';

  @override
  String get typeMessage => 'Encrypted message...';

  @override
  String get continueWithGoogle => 'Continue with Google';

  @override
  String get settings => 'Settings';

  @override
  String get closeFriends => 'Close Friends';

  @override
  String get mutualContacts => 'Mutual Contacts';

  @override
  String get scheduleMessage => 'Schedule Message';

  @override
  String get viewOnce => 'View Once';

  @override
  String get viewTwice => 'View Twice';

  @override
  String get liveLocation => 'Live Location';

  @override
  String get screenShare => 'Share Screen P2P';

  @override
  String get importWhatsApp => 'Import WhatsApp .txt';

  @override
  String get deviceMigration => 'Device Migration';
}
