// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $LocalAccountsTable extends LocalAccounts
    with TableInfo<$LocalAccountsTable, LocalAccount> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalAccountsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _uidMeta = const VerificationMeta('uid');
  @override
  late final GeneratedColumn<String> uid = GeneratedColumn<String>(
    'uid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _emailMeta = const VerificationMeta('email');
  @override
  late final GeneratedColumn<String> email = GeneratedColumn<String>(
    'email',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _usernameMeta = const VerificationMeta(
    'username',
  );
  @override
  late final GeneratedColumn<String> username = GeneratedColumn<String>(
    'username',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _avatarMeta = const VerificationMeta('avatar');
  @override
  late final GeneratedColumn<String> avatar = GeneratedColumn<String>(
    'avatar',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('🦊'),
  );
  static const VerificationMeta _publicKeyMeta = const VerificationMeta(
    'publicKey',
  );
  @override
  late final GeneratedColumn<String> publicKey = GeneratedColumn<String>(
    'public_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isActiveMeta = const VerificationMeta(
    'isActive',
  );
  @override
  late final GeneratedColumn<bool> isActive = GeneratedColumn<bool>(
    'is_active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_active" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _lastUsedAtMeta = const VerificationMeta(
    'lastUsedAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastUsedAt = GeneratedColumn<DateTime>(
    'last_used_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    uid,
    email,
    username,
    displayName,
    avatar,
    publicKey,
    isActive,
    lastUsedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_accounts';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalAccount> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('uid')) {
      context.handle(
        _uidMeta,
        uid.isAcceptableOrUnknown(data['uid']!, _uidMeta),
      );
    } else if (isInserting) {
      context.missing(_uidMeta);
    }
    if (data.containsKey('email')) {
      context.handle(
        _emailMeta,
        email.isAcceptableOrUnknown(data['email']!, _emailMeta),
      );
    } else if (isInserting) {
      context.missing(_emailMeta);
    }
    if (data.containsKey('username')) {
      context.handle(
        _usernameMeta,
        username.isAcceptableOrUnknown(data['username']!, _usernameMeta),
      );
    } else if (isInserting) {
      context.missing(_usernameMeta);
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_displayNameMeta);
    }
    if (data.containsKey('avatar')) {
      context.handle(
        _avatarMeta,
        avatar.isAcceptableOrUnknown(data['avatar']!, _avatarMeta),
      );
    }
    if (data.containsKey('public_key')) {
      context.handle(
        _publicKeyMeta,
        publicKey.isAcceptableOrUnknown(data['public_key']!, _publicKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_publicKeyMeta);
    }
    if (data.containsKey('is_active')) {
      context.handle(
        _isActiveMeta,
        isActive.isAcceptableOrUnknown(data['is_active']!, _isActiveMeta),
      );
    }
    if (data.containsKey('last_used_at')) {
      context.handle(
        _lastUsedAtMeta,
        lastUsedAt.isAcceptableOrUnknown(
          data['last_used_at']!,
          _lastUsedAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {uid};
  @override
  LocalAccount map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalAccount(
      uid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}uid'],
      )!,
      email: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}email'],
      )!,
      username: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}username'],
      )!,
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      )!,
      avatar: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}avatar'],
      )!,
      publicKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}public_key'],
      )!,
      isActive: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_active'],
      )!,
      lastUsedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_used_at'],
      )!,
    );
  }

  @override
  $LocalAccountsTable createAlias(String alias) {
    return $LocalAccountsTable(attachedDatabase, alias);
  }
}

class LocalAccount extends DataClass implements Insertable<LocalAccount> {
  final String uid;
  final String email;
  final String username;
  final String displayName;
  final String avatar;
  final String publicKey;
  final bool isActive;
  final DateTime lastUsedAt;
  const LocalAccount({
    required this.uid,
    required this.email,
    required this.username,
    required this.displayName,
    required this.avatar,
    required this.publicKey,
    required this.isActive,
    required this.lastUsedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['uid'] = Variable<String>(uid);
    map['email'] = Variable<String>(email);
    map['username'] = Variable<String>(username);
    map['display_name'] = Variable<String>(displayName);
    map['avatar'] = Variable<String>(avatar);
    map['public_key'] = Variable<String>(publicKey);
    map['is_active'] = Variable<bool>(isActive);
    map['last_used_at'] = Variable<DateTime>(lastUsedAt);
    return map;
  }

  LocalAccountsCompanion toCompanion(bool nullToAbsent) {
    return LocalAccountsCompanion(
      uid: Value(uid),
      email: Value(email),
      username: Value(username),
      displayName: Value(displayName),
      avatar: Value(avatar),
      publicKey: Value(publicKey),
      isActive: Value(isActive),
      lastUsedAt: Value(lastUsedAt),
    );
  }

  factory LocalAccount.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalAccount(
      uid: serializer.fromJson<String>(json['uid']),
      email: serializer.fromJson<String>(json['email']),
      username: serializer.fromJson<String>(json['username']),
      displayName: serializer.fromJson<String>(json['displayName']),
      avatar: serializer.fromJson<String>(json['avatar']),
      publicKey: serializer.fromJson<String>(json['publicKey']),
      isActive: serializer.fromJson<bool>(json['isActive']),
      lastUsedAt: serializer.fromJson<DateTime>(json['lastUsedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'uid': serializer.toJson<String>(uid),
      'email': serializer.toJson<String>(email),
      'username': serializer.toJson<String>(username),
      'displayName': serializer.toJson<String>(displayName),
      'avatar': serializer.toJson<String>(avatar),
      'publicKey': serializer.toJson<String>(publicKey),
      'isActive': serializer.toJson<bool>(isActive),
      'lastUsedAt': serializer.toJson<DateTime>(lastUsedAt),
    };
  }

  LocalAccount copyWith({
    String? uid,
    String? email,
    String? username,
    String? displayName,
    String? avatar,
    String? publicKey,
    bool? isActive,
    DateTime? lastUsedAt,
  }) => LocalAccount(
    uid: uid ?? this.uid,
    email: email ?? this.email,
    username: username ?? this.username,
    displayName: displayName ?? this.displayName,
    avatar: avatar ?? this.avatar,
    publicKey: publicKey ?? this.publicKey,
    isActive: isActive ?? this.isActive,
    lastUsedAt: lastUsedAt ?? this.lastUsedAt,
  );
  LocalAccount copyWithCompanion(LocalAccountsCompanion data) {
    return LocalAccount(
      uid: data.uid.present ? data.uid.value : this.uid,
      email: data.email.present ? data.email.value : this.email,
      username: data.username.present ? data.username.value : this.username,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      avatar: data.avatar.present ? data.avatar.value : this.avatar,
      publicKey: data.publicKey.present ? data.publicKey.value : this.publicKey,
      isActive: data.isActive.present ? data.isActive.value : this.isActive,
      lastUsedAt: data.lastUsedAt.present
          ? data.lastUsedAt.value
          : this.lastUsedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalAccount(')
          ..write('uid: $uid, ')
          ..write('email: $email, ')
          ..write('username: $username, ')
          ..write('displayName: $displayName, ')
          ..write('avatar: $avatar, ')
          ..write('publicKey: $publicKey, ')
          ..write('isActive: $isActive, ')
          ..write('lastUsedAt: $lastUsedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    uid,
    email,
    username,
    displayName,
    avatar,
    publicKey,
    isActive,
    lastUsedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalAccount &&
          other.uid == this.uid &&
          other.email == this.email &&
          other.username == this.username &&
          other.displayName == this.displayName &&
          other.avatar == this.avatar &&
          other.publicKey == this.publicKey &&
          other.isActive == this.isActive &&
          other.lastUsedAt == this.lastUsedAt);
}

class LocalAccountsCompanion extends UpdateCompanion<LocalAccount> {
  final Value<String> uid;
  final Value<String> email;
  final Value<String> username;
  final Value<String> displayName;
  final Value<String> avatar;
  final Value<String> publicKey;
  final Value<bool> isActive;
  final Value<DateTime> lastUsedAt;
  final Value<int> rowid;
  const LocalAccountsCompanion({
    this.uid = const Value.absent(),
    this.email = const Value.absent(),
    this.username = const Value.absent(),
    this.displayName = const Value.absent(),
    this.avatar = const Value.absent(),
    this.publicKey = const Value.absent(),
    this.isActive = const Value.absent(),
    this.lastUsedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalAccountsCompanion.insert({
    required String uid,
    required String email,
    required String username,
    required String displayName,
    this.avatar = const Value.absent(),
    required String publicKey,
    this.isActive = const Value.absent(),
    this.lastUsedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : uid = Value(uid),
       email = Value(email),
       username = Value(username),
       displayName = Value(displayName),
       publicKey = Value(publicKey);
  static Insertable<LocalAccount> custom({
    Expression<String>? uid,
    Expression<String>? email,
    Expression<String>? username,
    Expression<String>? displayName,
    Expression<String>? avatar,
    Expression<String>? publicKey,
    Expression<bool>? isActive,
    Expression<DateTime>? lastUsedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (uid != null) 'uid': uid,
      if (email != null) 'email': email,
      if (username != null) 'username': username,
      if (displayName != null) 'display_name': displayName,
      if (avatar != null) 'avatar': avatar,
      if (publicKey != null) 'public_key': publicKey,
      if (isActive != null) 'is_active': isActive,
      if (lastUsedAt != null) 'last_used_at': lastUsedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalAccountsCompanion copyWith({
    Value<String>? uid,
    Value<String>? email,
    Value<String>? username,
    Value<String>? displayName,
    Value<String>? avatar,
    Value<String>? publicKey,
    Value<bool>? isActive,
    Value<DateTime>? lastUsedAt,
    Value<int>? rowid,
  }) {
    return LocalAccountsCompanion(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      avatar: avatar ?? this.avatar,
      publicKey: publicKey ?? this.publicKey,
      isActive: isActive ?? this.isActive,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (uid.present) {
      map['uid'] = Variable<String>(uid.value);
    }
    if (email.present) {
      map['email'] = Variable<String>(email.value);
    }
    if (username.present) {
      map['username'] = Variable<String>(username.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (avatar.present) {
      map['avatar'] = Variable<String>(avatar.value);
    }
    if (publicKey.present) {
      map['public_key'] = Variable<String>(publicKey.value);
    }
    if (isActive.present) {
      map['is_active'] = Variable<bool>(isActive.value);
    }
    if (lastUsedAt.present) {
      map['last_used_at'] = Variable<DateTime>(lastUsedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalAccountsCompanion(')
          ..write('uid: $uid, ')
          ..write('email: $email, ')
          ..write('username: $username, ')
          ..write('displayName: $displayName, ')
          ..write('avatar: $avatar, ')
          ..write('publicKey: $publicKey, ')
          ..write('isActive: $isActive, ')
          ..write('lastUsedAt: $lastUsedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ContactsTable extends Contacts with TableInfo<$ContactsTable, Contact> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ContactsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerUidMeta = const VerificationMeta(
    'ownerUid',
  );
  @override
  late final GeneratedColumn<String> ownerUid = GeneratedColumn<String>(
    'owner_uid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _peerUidMeta = const VerificationMeta(
    'peerUid',
  );
  @override
  late final GeneratedColumn<String> peerUid = GeneratedColumn<String>(
    'peer_uid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _usernameMeta = const VerificationMeta(
    'username',
  );
  @override
  late final GeneratedColumn<String> username = GeneratedColumn<String>(
    'username',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _privateNicknameMeta = const VerificationMeta(
    'privateNickname',
  );
  @override
  late final GeneratedColumn<String> privateNickname = GeneratedColumn<String>(
    'private_nickname',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _avatarMeta = const VerificationMeta('avatar');
  @override
  late final GeneratedColumn<String> avatar = GeneratedColumn<String>(
    'avatar',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('🦊'),
  );
  static const VerificationMeta _moodMeta = const VerificationMeta('mood');
  @override
  late final GeneratedColumn<String> mood = GeneratedColumn<String>(
    'mood',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _bioMeta = const VerificationMeta('bio');
  @override
  late final GeneratedColumn<String> bio = GeneratedColumn<String>(
    'bio',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _identityKeyMeta = const VerificationMeta(
    'identityKey',
  );
  @override
  late final GeneratedColumn<String> identityKey = GeneratedColumn<String>(
    'identity_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _profileJsonMeta = const VerificationMeta(
    'profileJson',
  );
  @override
  late final GeneratedColumn<String> profileJson = GeneratedColumn<String>(
    'profile_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  static const VerificationMeta _isCloseFriendMeta = const VerificationMeta(
    'isCloseFriend',
  );
  @override
  late final GeneratedColumn<bool> isCloseFriend = GeneratedColumn<bool>(
    'is_close_friend',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_close_friend" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isBlockedMeta = const VerificationMeta(
    'isBlocked',
  );
  @override
  late final GeneratedColumn<bool> isBlocked = GeneratedColumn<bool>(
    'is_blocked',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_blocked" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _streakCountMeta = const VerificationMeta(
    'streakCount',
  );
  @override
  late final GeneratedColumn<int> streakCount = GeneratedColumn<int>(
    'streak_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lastStreakDayMeta = const VerificationMeta(
    'lastStreakDay',
  );
  @override
  late final GeneratedColumn<String> lastStreakDay = GeneratedColumn<String>(
    'last_streak_day',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _cachedAtMeta = const VerificationMeta(
    'cachedAt',
  );
  @override
  late final GeneratedColumn<DateTime> cachedAt = GeneratedColumn<DateTime>(
    'cached_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerUid,
    peerUid,
    username,
    displayName,
    privateNickname,
    avatar,
    mood,
    bio,
    identityKey,
    profileJson,
    isCloseFriend,
    isBlocked,
    streakCount,
    lastStreakDay,
    cachedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'contacts';
  @override
  VerificationContext validateIntegrity(
    Insertable<Contact> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_uid')) {
      context.handle(
        _ownerUidMeta,
        ownerUid.isAcceptableOrUnknown(data['owner_uid']!, _ownerUidMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerUidMeta);
    }
    if (data.containsKey('peer_uid')) {
      context.handle(
        _peerUidMeta,
        peerUid.isAcceptableOrUnknown(data['peer_uid']!, _peerUidMeta),
      );
    } else if (isInserting) {
      context.missing(_peerUidMeta);
    }
    if (data.containsKey('username')) {
      context.handle(
        _usernameMeta,
        username.isAcceptableOrUnknown(data['username']!, _usernameMeta),
      );
    } else if (isInserting) {
      context.missing(_usernameMeta);
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_displayNameMeta);
    }
    if (data.containsKey('private_nickname')) {
      context.handle(
        _privateNicknameMeta,
        privateNickname.isAcceptableOrUnknown(
          data['private_nickname']!,
          _privateNicknameMeta,
        ),
      );
    }
    if (data.containsKey('avatar')) {
      context.handle(
        _avatarMeta,
        avatar.isAcceptableOrUnknown(data['avatar']!, _avatarMeta),
      );
    }
    if (data.containsKey('mood')) {
      context.handle(
        _moodMeta,
        mood.isAcceptableOrUnknown(data['mood']!, _moodMeta),
      );
    }
    if (data.containsKey('bio')) {
      context.handle(
        _bioMeta,
        bio.isAcceptableOrUnknown(data['bio']!, _bioMeta),
      );
    }
    if (data.containsKey('identity_key')) {
      context.handle(
        _identityKeyMeta,
        identityKey.isAcceptableOrUnknown(
          data['identity_key']!,
          _identityKeyMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_identityKeyMeta);
    }
    if (data.containsKey('profile_json')) {
      context.handle(
        _profileJsonMeta,
        profileJson.isAcceptableOrUnknown(
          data['profile_json']!,
          _profileJsonMeta,
        ),
      );
    }
    if (data.containsKey('is_close_friend')) {
      context.handle(
        _isCloseFriendMeta,
        isCloseFriend.isAcceptableOrUnknown(
          data['is_close_friend']!,
          _isCloseFriendMeta,
        ),
      );
    }
    if (data.containsKey('is_blocked')) {
      context.handle(
        _isBlockedMeta,
        isBlocked.isAcceptableOrUnknown(data['is_blocked']!, _isBlockedMeta),
      );
    }
    if (data.containsKey('streak_count')) {
      context.handle(
        _streakCountMeta,
        streakCount.isAcceptableOrUnknown(
          data['streak_count']!,
          _streakCountMeta,
        ),
      );
    }
    if (data.containsKey('last_streak_day')) {
      context.handle(
        _lastStreakDayMeta,
        lastStreakDay.isAcceptableOrUnknown(
          data['last_streak_day']!,
          _lastStreakDayMeta,
        ),
      );
    }
    if (data.containsKey('cached_at')) {
      context.handle(
        _cachedAtMeta,
        cachedAt.isAcceptableOrUnknown(data['cached_at']!, _cachedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerUid, peerUid};
  @override
  Contact map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Contact(
      ownerUid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_uid'],
      )!,
      peerUid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}peer_uid'],
      )!,
      username: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}username'],
      )!,
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      )!,
      privateNickname: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}private_nickname'],
      ),
      avatar: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}avatar'],
      )!,
      mood: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mood'],
      )!,
      bio: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bio'],
      )!,
      identityKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}identity_key'],
      )!,
      profileJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}profile_json'],
      )!,
      isCloseFriend: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_close_friend'],
      )!,
      isBlocked: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_blocked'],
      )!,
      streakCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}streak_count'],
      )!,
      lastStreakDay: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_streak_day'],
      ),
      cachedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}cached_at'],
      )!,
    );
  }

  @override
  $ContactsTable createAlias(String alias) {
    return $ContactsTable(attachedDatabase, alias);
  }
}

class Contact extends DataClass implements Insertable<Contact> {
  final String ownerUid;
  final String peerUid;
  final String username;
  final String displayName;
  final String? privateNickname;
  final String avatar;
  final String mood;
  final String bio;
  final String identityKey;
  final String profileJson;
  final bool isCloseFriend;
  final bool isBlocked;
  final int streakCount;
  final String? lastStreakDay;
  final DateTime cachedAt;
  const Contact({
    required this.ownerUid,
    required this.peerUid,
    required this.username,
    required this.displayName,
    this.privateNickname,
    required this.avatar,
    required this.mood,
    required this.bio,
    required this.identityKey,
    required this.profileJson,
    required this.isCloseFriend,
    required this.isBlocked,
    required this.streakCount,
    this.lastStreakDay,
    required this.cachedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_uid'] = Variable<String>(ownerUid);
    map['peer_uid'] = Variable<String>(peerUid);
    map['username'] = Variable<String>(username);
    map['display_name'] = Variable<String>(displayName);
    if (!nullToAbsent || privateNickname != null) {
      map['private_nickname'] = Variable<String>(privateNickname);
    }
    map['avatar'] = Variable<String>(avatar);
    map['mood'] = Variable<String>(mood);
    map['bio'] = Variable<String>(bio);
    map['identity_key'] = Variable<String>(identityKey);
    map['profile_json'] = Variable<String>(profileJson);
    map['is_close_friend'] = Variable<bool>(isCloseFriend);
    map['is_blocked'] = Variable<bool>(isBlocked);
    map['streak_count'] = Variable<int>(streakCount);
    if (!nullToAbsent || lastStreakDay != null) {
      map['last_streak_day'] = Variable<String>(lastStreakDay);
    }
    map['cached_at'] = Variable<DateTime>(cachedAt);
    return map;
  }

  ContactsCompanion toCompanion(bool nullToAbsent) {
    return ContactsCompanion(
      ownerUid: Value(ownerUid),
      peerUid: Value(peerUid),
      username: Value(username),
      displayName: Value(displayName),
      privateNickname: privateNickname == null && nullToAbsent
          ? const Value.absent()
          : Value(privateNickname),
      avatar: Value(avatar),
      mood: Value(mood),
      bio: Value(bio),
      identityKey: Value(identityKey),
      profileJson: Value(profileJson),
      isCloseFriend: Value(isCloseFriend),
      isBlocked: Value(isBlocked),
      streakCount: Value(streakCount),
      lastStreakDay: lastStreakDay == null && nullToAbsent
          ? const Value.absent()
          : Value(lastStreakDay),
      cachedAt: Value(cachedAt),
    );
  }

  factory Contact.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Contact(
      ownerUid: serializer.fromJson<String>(json['ownerUid']),
      peerUid: serializer.fromJson<String>(json['peerUid']),
      username: serializer.fromJson<String>(json['username']),
      displayName: serializer.fromJson<String>(json['displayName']),
      privateNickname: serializer.fromJson<String?>(json['privateNickname']),
      avatar: serializer.fromJson<String>(json['avatar']),
      mood: serializer.fromJson<String>(json['mood']),
      bio: serializer.fromJson<String>(json['bio']),
      identityKey: serializer.fromJson<String>(json['identityKey']),
      profileJson: serializer.fromJson<String>(json['profileJson']),
      isCloseFriend: serializer.fromJson<bool>(json['isCloseFriend']),
      isBlocked: serializer.fromJson<bool>(json['isBlocked']),
      streakCount: serializer.fromJson<int>(json['streakCount']),
      lastStreakDay: serializer.fromJson<String?>(json['lastStreakDay']),
      cachedAt: serializer.fromJson<DateTime>(json['cachedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerUid': serializer.toJson<String>(ownerUid),
      'peerUid': serializer.toJson<String>(peerUid),
      'username': serializer.toJson<String>(username),
      'displayName': serializer.toJson<String>(displayName),
      'privateNickname': serializer.toJson<String?>(privateNickname),
      'avatar': serializer.toJson<String>(avatar),
      'mood': serializer.toJson<String>(mood),
      'bio': serializer.toJson<String>(bio),
      'identityKey': serializer.toJson<String>(identityKey),
      'profileJson': serializer.toJson<String>(profileJson),
      'isCloseFriend': serializer.toJson<bool>(isCloseFriend),
      'isBlocked': serializer.toJson<bool>(isBlocked),
      'streakCount': serializer.toJson<int>(streakCount),
      'lastStreakDay': serializer.toJson<String?>(lastStreakDay),
      'cachedAt': serializer.toJson<DateTime>(cachedAt),
    };
  }

  Contact copyWith({
    String? ownerUid,
    String? peerUid,
    String? username,
    String? displayName,
    Value<String?> privateNickname = const Value.absent(),
    String? avatar,
    String? mood,
    String? bio,
    String? identityKey,
    String? profileJson,
    bool? isCloseFriend,
    bool? isBlocked,
    int? streakCount,
    Value<String?> lastStreakDay = const Value.absent(),
    DateTime? cachedAt,
  }) => Contact(
    ownerUid: ownerUid ?? this.ownerUid,
    peerUid: peerUid ?? this.peerUid,
    username: username ?? this.username,
    displayName: displayName ?? this.displayName,
    privateNickname: privateNickname.present
        ? privateNickname.value
        : this.privateNickname,
    avatar: avatar ?? this.avatar,
    mood: mood ?? this.mood,
    bio: bio ?? this.bio,
    identityKey: identityKey ?? this.identityKey,
    profileJson: profileJson ?? this.profileJson,
    isCloseFriend: isCloseFriend ?? this.isCloseFriend,
    isBlocked: isBlocked ?? this.isBlocked,
    streakCount: streakCount ?? this.streakCount,
    lastStreakDay: lastStreakDay.present
        ? lastStreakDay.value
        : this.lastStreakDay,
    cachedAt: cachedAt ?? this.cachedAt,
  );
  Contact copyWithCompanion(ContactsCompanion data) {
    return Contact(
      ownerUid: data.ownerUid.present ? data.ownerUid.value : this.ownerUid,
      peerUid: data.peerUid.present ? data.peerUid.value : this.peerUid,
      username: data.username.present ? data.username.value : this.username,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      privateNickname: data.privateNickname.present
          ? data.privateNickname.value
          : this.privateNickname,
      avatar: data.avatar.present ? data.avatar.value : this.avatar,
      mood: data.mood.present ? data.mood.value : this.mood,
      bio: data.bio.present ? data.bio.value : this.bio,
      identityKey: data.identityKey.present
          ? data.identityKey.value
          : this.identityKey,
      profileJson: data.profileJson.present
          ? data.profileJson.value
          : this.profileJson,
      isCloseFriend: data.isCloseFriend.present
          ? data.isCloseFriend.value
          : this.isCloseFriend,
      isBlocked: data.isBlocked.present ? data.isBlocked.value : this.isBlocked,
      streakCount: data.streakCount.present
          ? data.streakCount.value
          : this.streakCount,
      lastStreakDay: data.lastStreakDay.present
          ? data.lastStreakDay.value
          : this.lastStreakDay,
      cachedAt: data.cachedAt.present ? data.cachedAt.value : this.cachedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Contact(')
          ..write('ownerUid: $ownerUid, ')
          ..write('peerUid: $peerUid, ')
          ..write('username: $username, ')
          ..write('displayName: $displayName, ')
          ..write('privateNickname: $privateNickname, ')
          ..write('avatar: $avatar, ')
          ..write('mood: $mood, ')
          ..write('bio: $bio, ')
          ..write('identityKey: $identityKey, ')
          ..write('profileJson: $profileJson, ')
          ..write('isCloseFriend: $isCloseFriend, ')
          ..write('isBlocked: $isBlocked, ')
          ..write('streakCount: $streakCount, ')
          ..write('lastStreakDay: $lastStreakDay, ')
          ..write('cachedAt: $cachedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    ownerUid,
    peerUid,
    username,
    displayName,
    privateNickname,
    avatar,
    mood,
    bio,
    identityKey,
    profileJson,
    isCloseFriend,
    isBlocked,
    streakCount,
    lastStreakDay,
    cachedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Contact &&
          other.ownerUid == this.ownerUid &&
          other.peerUid == this.peerUid &&
          other.username == this.username &&
          other.displayName == this.displayName &&
          other.privateNickname == this.privateNickname &&
          other.avatar == this.avatar &&
          other.mood == this.mood &&
          other.bio == this.bio &&
          other.identityKey == this.identityKey &&
          other.profileJson == this.profileJson &&
          other.isCloseFriend == this.isCloseFriend &&
          other.isBlocked == this.isBlocked &&
          other.streakCount == this.streakCount &&
          other.lastStreakDay == this.lastStreakDay &&
          other.cachedAt == this.cachedAt);
}

class ContactsCompanion extends UpdateCompanion<Contact> {
  final Value<String> ownerUid;
  final Value<String> peerUid;
  final Value<String> username;
  final Value<String> displayName;
  final Value<String?> privateNickname;
  final Value<String> avatar;
  final Value<String> mood;
  final Value<String> bio;
  final Value<String> identityKey;
  final Value<String> profileJson;
  final Value<bool> isCloseFriend;
  final Value<bool> isBlocked;
  final Value<int> streakCount;
  final Value<String?> lastStreakDay;
  final Value<DateTime> cachedAt;
  final Value<int> rowid;
  const ContactsCompanion({
    this.ownerUid = const Value.absent(),
    this.peerUid = const Value.absent(),
    this.username = const Value.absent(),
    this.displayName = const Value.absent(),
    this.privateNickname = const Value.absent(),
    this.avatar = const Value.absent(),
    this.mood = const Value.absent(),
    this.bio = const Value.absent(),
    this.identityKey = const Value.absent(),
    this.profileJson = const Value.absent(),
    this.isCloseFriend = const Value.absent(),
    this.isBlocked = const Value.absent(),
    this.streakCount = const Value.absent(),
    this.lastStreakDay = const Value.absent(),
    this.cachedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ContactsCompanion.insert({
    required String ownerUid,
    required String peerUid,
    required String username,
    required String displayName,
    this.privateNickname = const Value.absent(),
    this.avatar = const Value.absent(),
    this.mood = const Value.absent(),
    this.bio = const Value.absent(),
    required String identityKey,
    this.profileJson = const Value.absent(),
    this.isCloseFriend = const Value.absent(),
    this.isBlocked = const Value.absent(),
    this.streakCount = const Value.absent(),
    this.lastStreakDay = const Value.absent(),
    this.cachedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : ownerUid = Value(ownerUid),
       peerUid = Value(peerUid),
       username = Value(username),
       displayName = Value(displayName),
       identityKey = Value(identityKey);
  static Insertable<Contact> custom({
    Expression<String>? ownerUid,
    Expression<String>? peerUid,
    Expression<String>? username,
    Expression<String>? displayName,
    Expression<String>? privateNickname,
    Expression<String>? avatar,
    Expression<String>? mood,
    Expression<String>? bio,
    Expression<String>? identityKey,
    Expression<String>? profileJson,
    Expression<bool>? isCloseFriend,
    Expression<bool>? isBlocked,
    Expression<int>? streakCount,
    Expression<String>? lastStreakDay,
    Expression<DateTime>? cachedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerUid != null) 'owner_uid': ownerUid,
      if (peerUid != null) 'peer_uid': peerUid,
      if (username != null) 'username': username,
      if (displayName != null) 'display_name': displayName,
      if (privateNickname != null) 'private_nickname': privateNickname,
      if (avatar != null) 'avatar': avatar,
      if (mood != null) 'mood': mood,
      if (bio != null) 'bio': bio,
      if (identityKey != null) 'identity_key': identityKey,
      if (profileJson != null) 'profile_json': profileJson,
      if (isCloseFriend != null) 'is_close_friend': isCloseFriend,
      if (isBlocked != null) 'is_blocked': isBlocked,
      if (streakCount != null) 'streak_count': streakCount,
      if (lastStreakDay != null) 'last_streak_day': lastStreakDay,
      if (cachedAt != null) 'cached_at': cachedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ContactsCompanion copyWith({
    Value<String>? ownerUid,
    Value<String>? peerUid,
    Value<String>? username,
    Value<String>? displayName,
    Value<String?>? privateNickname,
    Value<String>? avatar,
    Value<String>? mood,
    Value<String>? bio,
    Value<String>? identityKey,
    Value<String>? profileJson,
    Value<bool>? isCloseFriend,
    Value<bool>? isBlocked,
    Value<int>? streakCount,
    Value<String?>? lastStreakDay,
    Value<DateTime>? cachedAt,
    Value<int>? rowid,
  }) {
    return ContactsCompanion(
      ownerUid: ownerUid ?? this.ownerUid,
      peerUid: peerUid ?? this.peerUid,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      privateNickname: privateNickname ?? this.privateNickname,
      avatar: avatar ?? this.avatar,
      mood: mood ?? this.mood,
      bio: bio ?? this.bio,
      identityKey: identityKey ?? this.identityKey,
      profileJson: profileJson ?? this.profileJson,
      isCloseFriend: isCloseFriend ?? this.isCloseFriend,
      isBlocked: isBlocked ?? this.isBlocked,
      streakCount: streakCount ?? this.streakCount,
      lastStreakDay: lastStreakDay ?? this.lastStreakDay,
      cachedAt: cachedAt ?? this.cachedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerUid.present) {
      map['owner_uid'] = Variable<String>(ownerUid.value);
    }
    if (peerUid.present) {
      map['peer_uid'] = Variable<String>(peerUid.value);
    }
    if (username.present) {
      map['username'] = Variable<String>(username.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (privateNickname.present) {
      map['private_nickname'] = Variable<String>(privateNickname.value);
    }
    if (avatar.present) {
      map['avatar'] = Variable<String>(avatar.value);
    }
    if (mood.present) {
      map['mood'] = Variable<String>(mood.value);
    }
    if (bio.present) {
      map['bio'] = Variable<String>(bio.value);
    }
    if (identityKey.present) {
      map['identity_key'] = Variable<String>(identityKey.value);
    }
    if (profileJson.present) {
      map['profile_json'] = Variable<String>(profileJson.value);
    }
    if (isCloseFriend.present) {
      map['is_close_friend'] = Variable<bool>(isCloseFriend.value);
    }
    if (isBlocked.present) {
      map['is_blocked'] = Variable<bool>(isBlocked.value);
    }
    if (streakCount.present) {
      map['streak_count'] = Variable<int>(streakCount.value);
    }
    if (lastStreakDay.present) {
      map['last_streak_day'] = Variable<String>(lastStreakDay.value);
    }
    if (cachedAt.present) {
      map['cached_at'] = Variable<DateTime>(cachedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ContactsCompanion(')
          ..write('ownerUid: $ownerUid, ')
          ..write('peerUid: $peerUid, ')
          ..write('username: $username, ')
          ..write('displayName: $displayName, ')
          ..write('privateNickname: $privateNickname, ')
          ..write('avatar: $avatar, ')
          ..write('mood: $mood, ')
          ..write('bio: $bio, ')
          ..write('identityKey: $identityKey, ')
          ..write('profileJson: $profileJson, ')
          ..write('isCloseFriend: $isCloseFriend, ')
          ..write('isBlocked: $isBlocked, ')
          ..write('streakCount: $streakCount, ')
          ..write('lastStreakDay: $lastStreakDay, ')
          ..write('cachedAt: $cachedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ConversationsTable extends Conversations
    with TableInfo<$ConversationsTable, Conversation> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ConversationsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ownerUidMeta = const VerificationMeta(
    'ownerUid',
  );
  @override
  late final GeneratedColumn<String> ownerUid = GeneratedColumn<String>(
    'owner_uid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('direct'),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _avatarMeta = const VerificationMeta('avatar');
  @override
  late final GeneratedColumn<String> avatar = GeneratedColumn<String>(
    'avatar',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('💬'),
  );
  static const VerificationMeta _lastMessagePreviewMeta =
      const VerificationMeta('lastMessagePreview');
  @override
  late final GeneratedColumn<String> lastMessagePreview =
      GeneratedColumn<String>(
        'last_message_preview',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
        defaultValue: const Constant(''),
      );
  static const VerificationMeta _lastMessageAtMeta = const VerificationMeta(
    'lastMessageAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastMessageAt =
      GeneratedColumn<DateTime>(
        'last_message_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _unreadCountMeta = const VerificationMeta(
    'unreadCount',
  );
  @override
  late final GeneratedColumn<int> unreadCount = GeneratedColumn<int>(
    'unread_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isPinnedMeta = const VerificationMeta(
    'isPinned',
  );
  @override
  late final GeneratedColumn<bool> isPinned = GeneratedColumn<bool>(
    'is_pinned',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_pinned" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isLockedMeta = const VerificationMeta(
    'isLocked',
  );
  @override
  late final GeneratedColumn<bool> isLocked = GeneratedColumn<bool>(
    'is_locked',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_locked" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isMutedMeta = const VerificationMeta(
    'isMuted',
  );
  @override
  late final GeneratedColumn<bool> isMuted = GeneratedColumn<bool>(
    'is_muted',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_muted" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _mutedUntilMeta = const VerificationMeta(
    'mutedUntil',
  );
  @override
  late final GeneratedColumn<DateTime> mutedUntil = GeneratedColumn<DateTime>(
    'muted_until',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pinnedMessageIdMeta = const VerificationMeta(
    'pinnedMessageId',
  );
  @override
  late final GeneratedColumn<String> pinnedMessageId = GeneratedColumn<String>(
    'pinned_message_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _metadataJsonMeta = const VerificationMeta(
    'metadataJson',
  );
  @override
  late final GeneratedColumn<String> metadataJson = GeneratedColumn<String>(
    'metadata_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    ownerUid,
    kind,
    title,
    avatar,
    lastMessagePreview,
    lastMessageAt,
    unreadCount,
    isPinned,
    isLocked,
    isMuted,
    mutedUntil,
    pinnedMessageId,
    metadataJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'conversations';
  @override
  VerificationContext validateIntegrity(
    Insertable<Conversation> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('owner_uid')) {
      context.handle(
        _ownerUidMeta,
        ownerUid.isAcceptableOrUnknown(data['owner_uid']!, _ownerUidMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerUidMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('avatar')) {
      context.handle(
        _avatarMeta,
        avatar.isAcceptableOrUnknown(data['avatar']!, _avatarMeta),
      );
    }
    if (data.containsKey('last_message_preview')) {
      context.handle(
        _lastMessagePreviewMeta,
        lastMessagePreview.isAcceptableOrUnknown(
          data['last_message_preview']!,
          _lastMessagePreviewMeta,
        ),
      );
    }
    if (data.containsKey('last_message_at')) {
      context.handle(
        _lastMessageAtMeta,
        lastMessageAt.isAcceptableOrUnknown(
          data['last_message_at']!,
          _lastMessageAtMeta,
        ),
      );
    }
    if (data.containsKey('unread_count')) {
      context.handle(
        _unreadCountMeta,
        unreadCount.isAcceptableOrUnknown(
          data['unread_count']!,
          _unreadCountMeta,
        ),
      );
    }
    if (data.containsKey('is_pinned')) {
      context.handle(
        _isPinnedMeta,
        isPinned.isAcceptableOrUnknown(data['is_pinned']!, _isPinnedMeta),
      );
    }
    if (data.containsKey('is_locked')) {
      context.handle(
        _isLockedMeta,
        isLocked.isAcceptableOrUnknown(data['is_locked']!, _isLockedMeta),
      );
    }
    if (data.containsKey('is_muted')) {
      context.handle(
        _isMutedMeta,
        isMuted.isAcceptableOrUnknown(data['is_muted']!, _isMutedMeta),
      );
    }
    if (data.containsKey('muted_until')) {
      context.handle(
        _mutedUntilMeta,
        mutedUntil.isAcceptableOrUnknown(data['muted_until']!, _mutedUntilMeta),
      );
    }
    if (data.containsKey('pinned_message_id')) {
      context.handle(
        _pinnedMessageIdMeta,
        pinnedMessageId.isAcceptableOrUnknown(
          data['pinned_message_id']!,
          _pinnedMessageIdMeta,
        ),
      );
    }
    if (data.containsKey('metadata_json')) {
      context.handle(
        _metadataJsonMeta,
        metadataJson.isAcceptableOrUnknown(
          data['metadata_json']!,
          _metadataJsonMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerUid, id};
  @override
  Conversation map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Conversation(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      ownerUid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_uid'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      avatar: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}avatar'],
      )!,
      lastMessagePreview: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_message_preview'],
      )!,
      lastMessageAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_message_at'],
      ),
      unreadCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}unread_count'],
      )!,
      isPinned: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_pinned'],
      )!,
      isLocked: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_locked'],
      )!,
      isMuted: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_muted'],
      )!,
      mutedUntil: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}muted_until'],
      ),
      pinnedMessageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pinned_message_id'],
      ),
      metadataJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}metadata_json'],
      )!,
    );
  }

  @override
  $ConversationsTable createAlias(String alias) {
    return $ConversationsTable(attachedDatabase, alias);
  }
}

class Conversation extends DataClass implements Insertable<Conversation> {
  final String id;
  final String ownerUid;
  final String kind;
  final String title;
  final String avatar;
  final String lastMessagePreview;
  final DateTime? lastMessageAt;
  final int unreadCount;
  final bool isPinned;
  final bool isLocked;

  /// Deprecated and never written: mute state lives in [mutedUntil] only, so
  /// there is one source of truth and a chat cannot be muted in one field
  /// while it rings in the other.
  final bool isMuted;

  /// When the mute ends, in the same shape as the server's
  /// conversation_members.muted_until (timestamptz, nullable).
  /// Null means not muted.
  final DateTime? mutedUntil;
  final String? pinnedMessageId;
  final String metadataJson;
  const Conversation({
    required this.id,
    required this.ownerUid,
    required this.kind,
    required this.title,
    required this.avatar,
    required this.lastMessagePreview,
    this.lastMessageAt,
    required this.unreadCount,
    required this.isPinned,
    required this.isLocked,
    required this.isMuted,
    this.mutedUntil,
    this.pinnedMessageId,
    required this.metadataJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['owner_uid'] = Variable<String>(ownerUid);
    map['kind'] = Variable<String>(kind);
    map['title'] = Variable<String>(title);
    map['avatar'] = Variable<String>(avatar);
    map['last_message_preview'] = Variable<String>(lastMessagePreview);
    if (!nullToAbsent || lastMessageAt != null) {
      map['last_message_at'] = Variable<DateTime>(lastMessageAt);
    }
    map['unread_count'] = Variable<int>(unreadCount);
    map['is_pinned'] = Variable<bool>(isPinned);
    map['is_locked'] = Variable<bool>(isLocked);
    map['is_muted'] = Variable<bool>(isMuted);
    if (!nullToAbsent || mutedUntil != null) {
      map['muted_until'] = Variable<DateTime>(mutedUntil);
    }
    if (!nullToAbsent || pinnedMessageId != null) {
      map['pinned_message_id'] = Variable<String>(pinnedMessageId);
    }
    map['metadata_json'] = Variable<String>(metadataJson);
    return map;
  }

  ConversationsCompanion toCompanion(bool nullToAbsent) {
    return ConversationsCompanion(
      id: Value(id),
      ownerUid: Value(ownerUid),
      kind: Value(kind),
      title: Value(title),
      avatar: Value(avatar),
      lastMessagePreview: Value(lastMessagePreview),
      lastMessageAt: lastMessageAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastMessageAt),
      unreadCount: Value(unreadCount),
      isPinned: Value(isPinned),
      isLocked: Value(isLocked),
      isMuted: Value(isMuted),
      mutedUntil: mutedUntil == null && nullToAbsent
          ? const Value.absent()
          : Value(mutedUntil),
      pinnedMessageId: pinnedMessageId == null && nullToAbsent
          ? const Value.absent()
          : Value(pinnedMessageId),
      metadataJson: Value(metadataJson),
    );
  }

  factory Conversation.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Conversation(
      id: serializer.fromJson<String>(json['id']),
      ownerUid: serializer.fromJson<String>(json['ownerUid']),
      kind: serializer.fromJson<String>(json['kind']),
      title: serializer.fromJson<String>(json['title']),
      avatar: serializer.fromJson<String>(json['avatar']),
      lastMessagePreview: serializer.fromJson<String>(
        json['lastMessagePreview'],
      ),
      lastMessageAt: serializer.fromJson<DateTime?>(json['lastMessageAt']),
      unreadCount: serializer.fromJson<int>(json['unreadCount']),
      isPinned: serializer.fromJson<bool>(json['isPinned']),
      isLocked: serializer.fromJson<bool>(json['isLocked']),
      isMuted: serializer.fromJson<bool>(json['isMuted']),
      mutedUntil: serializer.fromJson<DateTime?>(json['mutedUntil']),
      pinnedMessageId: serializer.fromJson<String?>(json['pinnedMessageId']),
      metadataJson: serializer.fromJson<String>(json['metadataJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'ownerUid': serializer.toJson<String>(ownerUid),
      'kind': serializer.toJson<String>(kind),
      'title': serializer.toJson<String>(title),
      'avatar': serializer.toJson<String>(avatar),
      'lastMessagePreview': serializer.toJson<String>(lastMessagePreview),
      'lastMessageAt': serializer.toJson<DateTime?>(lastMessageAt),
      'unreadCount': serializer.toJson<int>(unreadCount),
      'isPinned': serializer.toJson<bool>(isPinned),
      'isLocked': serializer.toJson<bool>(isLocked),
      'isMuted': serializer.toJson<bool>(isMuted),
      'mutedUntil': serializer.toJson<DateTime?>(mutedUntil),
      'pinnedMessageId': serializer.toJson<String?>(pinnedMessageId),
      'metadataJson': serializer.toJson<String>(metadataJson),
    };
  }

  Conversation copyWith({
    String? id,
    String? ownerUid,
    String? kind,
    String? title,
    String? avatar,
    String? lastMessagePreview,
    Value<DateTime?> lastMessageAt = const Value.absent(),
    int? unreadCount,
    bool? isPinned,
    bool? isLocked,
    bool? isMuted,
    Value<DateTime?> mutedUntil = const Value.absent(),
    Value<String?> pinnedMessageId = const Value.absent(),
    String? metadataJson,
  }) => Conversation(
    id: id ?? this.id,
    ownerUid: ownerUid ?? this.ownerUid,
    kind: kind ?? this.kind,
    title: title ?? this.title,
    avatar: avatar ?? this.avatar,
    lastMessagePreview: lastMessagePreview ?? this.lastMessagePreview,
    lastMessageAt: lastMessageAt.present
        ? lastMessageAt.value
        : this.lastMessageAt,
    unreadCount: unreadCount ?? this.unreadCount,
    isPinned: isPinned ?? this.isPinned,
    isLocked: isLocked ?? this.isLocked,
    isMuted: isMuted ?? this.isMuted,
    mutedUntil: mutedUntil.present ? mutedUntil.value : this.mutedUntil,
    pinnedMessageId: pinnedMessageId.present
        ? pinnedMessageId.value
        : this.pinnedMessageId,
    metadataJson: metadataJson ?? this.metadataJson,
  );
  Conversation copyWithCompanion(ConversationsCompanion data) {
    return Conversation(
      id: data.id.present ? data.id.value : this.id,
      ownerUid: data.ownerUid.present ? data.ownerUid.value : this.ownerUid,
      kind: data.kind.present ? data.kind.value : this.kind,
      title: data.title.present ? data.title.value : this.title,
      avatar: data.avatar.present ? data.avatar.value : this.avatar,
      lastMessagePreview: data.lastMessagePreview.present
          ? data.lastMessagePreview.value
          : this.lastMessagePreview,
      lastMessageAt: data.lastMessageAt.present
          ? data.lastMessageAt.value
          : this.lastMessageAt,
      unreadCount: data.unreadCount.present
          ? data.unreadCount.value
          : this.unreadCount,
      isPinned: data.isPinned.present ? data.isPinned.value : this.isPinned,
      isLocked: data.isLocked.present ? data.isLocked.value : this.isLocked,
      isMuted: data.isMuted.present ? data.isMuted.value : this.isMuted,
      mutedUntil: data.mutedUntil.present
          ? data.mutedUntil.value
          : this.mutedUntil,
      pinnedMessageId: data.pinnedMessageId.present
          ? data.pinnedMessageId.value
          : this.pinnedMessageId,
      metadataJson: data.metadataJson.present
          ? data.metadataJson.value
          : this.metadataJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Conversation(')
          ..write('id: $id, ')
          ..write('ownerUid: $ownerUid, ')
          ..write('kind: $kind, ')
          ..write('title: $title, ')
          ..write('avatar: $avatar, ')
          ..write('lastMessagePreview: $lastMessagePreview, ')
          ..write('lastMessageAt: $lastMessageAt, ')
          ..write('unreadCount: $unreadCount, ')
          ..write('isPinned: $isPinned, ')
          ..write('isLocked: $isLocked, ')
          ..write('isMuted: $isMuted, ')
          ..write('mutedUntil: $mutedUntil, ')
          ..write('pinnedMessageId: $pinnedMessageId, ')
          ..write('metadataJson: $metadataJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    ownerUid,
    kind,
    title,
    avatar,
    lastMessagePreview,
    lastMessageAt,
    unreadCount,
    isPinned,
    isLocked,
    isMuted,
    mutedUntil,
    pinnedMessageId,
    metadataJson,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Conversation &&
          other.id == this.id &&
          other.ownerUid == this.ownerUid &&
          other.kind == this.kind &&
          other.title == this.title &&
          other.avatar == this.avatar &&
          other.lastMessagePreview == this.lastMessagePreview &&
          other.lastMessageAt == this.lastMessageAt &&
          other.unreadCount == this.unreadCount &&
          other.isPinned == this.isPinned &&
          other.isLocked == this.isLocked &&
          other.isMuted == this.isMuted &&
          other.mutedUntil == this.mutedUntil &&
          other.pinnedMessageId == this.pinnedMessageId &&
          other.metadataJson == this.metadataJson);
}

class ConversationsCompanion extends UpdateCompanion<Conversation> {
  final Value<String> id;
  final Value<String> ownerUid;
  final Value<String> kind;
  final Value<String> title;
  final Value<String> avatar;
  final Value<String> lastMessagePreview;
  final Value<DateTime?> lastMessageAt;
  final Value<int> unreadCount;
  final Value<bool> isPinned;
  final Value<bool> isLocked;
  final Value<bool> isMuted;
  final Value<DateTime?> mutedUntil;
  final Value<String?> pinnedMessageId;
  final Value<String> metadataJson;
  final Value<int> rowid;
  const ConversationsCompanion({
    this.id = const Value.absent(),
    this.ownerUid = const Value.absent(),
    this.kind = const Value.absent(),
    this.title = const Value.absent(),
    this.avatar = const Value.absent(),
    this.lastMessagePreview = const Value.absent(),
    this.lastMessageAt = const Value.absent(),
    this.unreadCount = const Value.absent(),
    this.isPinned = const Value.absent(),
    this.isLocked = const Value.absent(),
    this.isMuted = const Value.absent(),
    this.mutedUntil = const Value.absent(),
    this.pinnedMessageId = const Value.absent(),
    this.metadataJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ConversationsCompanion.insert({
    required String id,
    required String ownerUid,
    this.kind = const Value.absent(),
    required String title,
    this.avatar = const Value.absent(),
    this.lastMessagePreview = const Value.absent(),
    this.lastMessageAt = const Value.absent(),
    this.unreadCount = const Value.absent(),
    this.isPinned = const Value.absent(),
    this.isLocked = const Value.absent(),
    this.isMuted = const Value.absent(),
    this.mutedUntil = const Value.absent(),
    this.pinnedMessageId = const Value.absent(),
    this.metadataJson = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       ownerUid = Value(ownerUid),
       title = Value(title);
  static Insertable<Conversation> custom({
    Expression<String>? id,
    Expression<String>? ownerUid,
    Expression<String>? kind,
    Expression<String>? title,
    Expression<String>? avatar,
    Expression<String>? lastMessagePreview,
    Expression<DateTime>? lastMessageAt,
    Expression<int>? unreadCount,
    Expression<bool>? isPinned,
    Expression<bool>? isLocked,
    Expression<bool>? isMuted,
    Expression<DateTime>? mutedUntil,
    Expression<String>? pinnedMessageId,
    Expression<String>? metadataJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (ownerUid != null) 'owner_uid': ownerUid,
      if (kind != null) 'kind': kind,
      if (title != null) 'title': title,
      if (avatar != null) 'avatar': avatar,
      if (lastMessagePreview != null)
        'last_message_preview': lastMessagePreview,
      if (lastMessageAt != null) 'last_message_at': lastMessageAt,
      if (unreadCount != null) 'unread_count': unreadCount,
      if (isPinned != null) 'is_pinned': isPinned,
      if (isLocked != null) 'is_locked': isLocked,
      if (isMuted != null) 'is_muted': isMuted,
      if (mutedUntil != null) 'muted_until': mutedUntil,
      if (pinnedMessageId != null) 'pinned_message_id': pinnedMessageId,
      if (metadataJson != null) 'metadata_json': metadataJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ConversationsCompanion copyWith({
    Value<String>? id,
    Value<String>? ownerUid,
    Value<String>? kind,
    Value<String>? title,
    Value<String>? avatar,
    Value<String>? lastMessagePreview,
    Value<DateTime?>? lastMessageAt,
    Value<int>? unreadCount,
    Value<bool>? isPinned,
    Value<bool>? isLocked,
    Value<bool>? isMuted,
    Value<DateTime?>? mutedUntil,
    Value<String?>? pinnedMessageId,
    Value<String>? metadataJson,
    Value<int>? rowid,
  }) {
    return ConversationsCompanion(
      id: id ?? this.id,
      ownerUid: ownerUid ?? this.ownerUid,
      kind: kind ?? this.kind,
      title: title ?? this.title,
      avatar: avatar ?? this.avatar,
      lastMessagePreview: lastMessagePreview ?? this.lastMessagePreview,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      unreadCount: unreadCount ?? this.unreadCount,
      isPinned: isPinned ?? this.isPinned,
      isLocked: isLocked ?? this.isLocked,
      isMuted: isMuted ?? this.isMuted,
      mutedUntil: mutedUntil ?? this.mutedUntil,
      pinnedMessageId: pinnedMessageId ?? this.pinnedMessageId,
      metadataJson: metadataJson ?? this.metadataJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (ownerUid.present) {
      map['owner_uid'] = Variable<String>(ownerUid.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (avatar.present) {
      map['avatar'] = Variable<String>(avatar.value);
    }
    if (lastMessagePreview.present) {
      map['last_message_preview'] = Variable<String>(lastMessagePreview.value);
    }
    if (lastMessageAt.present) {
      map['last_message_at'] = Variable<DateTime>(lastMessageAt.value);
    }
    if (unreadCount.present) {
      map['unread_count'] = Variable<int>(unreadCount.value);
    }
    if (isPinned.present) {
      map['is_pinned'] = Variable<bool>(isPinned.value);
    }
    if (isLocked.present) {
      map['is_locked'] = Variable<bool>(isLocked.value);
    }
    if (isMuted.present) {
      map['is_muted'] = Variable<bool>(isMuted.value);
    }
    if (mutedUntil.present) {
      map['muted_until'] = Variable<DateTime>(mutedUntil.value);
    }
    if (pinnedMessageId.present) {
      map['pinned_message_id'] = Variable<String>(pinnedMessageId.value);
    }
    if (metadataJson.present) {
      map['metadata_json'] = Variable<String>(metadataJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ConversationsCompanion(')
          ..write('id: $id, ')
          ..write('ownerUid: $ownerUid, ')
          ..write('kind: $kind, ')
          ..write('title: $title, ')
          ..write('avatar: $avatar, ')
          ..write('lastMessagePreview: $lastMessagePreview, ')
          ..write('lastMessageAt: $lastMessageAt, ')
          ..write('unreadCount: $unreadCount, ')
          ..write('isPinned: $isPinned, ')
          ..write('isLocked: $isLocked, ')
          ..write('isMuted: $isMuted, ')
          ..write('mutedUntil: $mutedUntil, ')
          ..write('pinnedMessageId: $pinnedMessageId, ')
          ..write('metadataJson: $metadataJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MessagesTable extends Messages with TableInfo<$MessagesTable, Message> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MessagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ownerUidMeta = const VerificationMeta(
    'ownerUid',
  );
  @override
  late final GeneratedColumn<String> ownerUid = GeneratedColumn<String>(
    'owner_uid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _conversationIdMeta = const VerificationMeta(
    'conversationId',
  );
  @override
  late final GeneratedColumn<String> conversationId = GeneratedColumn<String>(
    'conversation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _senderUidMeta = const VerificationMeta(
    'senderUid',
  );
  @override
  late final GeneratedColumn<String> senderUid = GeneratedColumn<String>(
    'sender_uid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _senderNameMeta = const VerificationMeta(
    'senderName',
  );
  @override
  late final GeneratedColumn<String> senderName = GeneratedColumn<String>(
    'sender_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('text'),
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _localFilePathMeta = const VerificationMeta(
    'localFilePath',
  );
  @override
  late final GeneratedColumn<String> localFilePath = GeneratedColumn<String>(
    'local_file_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fileNameMeta = const VerificationMeta(
    'fileName',
  );
  @override
  late final GeneratedColumn<String> fileName = GeneratedColumn<String>(
    'file_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fileSizeBytesMeta = const VerificationMeta(
    'fileSizeBytes',
  );
  @override
  late final GeneratedColumn<int> fileSizeBytes = GeneratedColumn<int>(
    'file_size_bytes',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _metadataJsonMeta = const VerificationMeta(
    'metadataJson',
  );
  @override
  late final GeneratedColumn<String> metadataJson = GeneratedColumn<String>(
    'metadata_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  static const VerificationMeta _replyToIdMeta = const VerificationMeta(
    'replyToId',
  );
  @override
  late final GeneratedColumn<String> replyToId = GeneratedColumn<String>(
    'reply_to_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _mentionsJsonMeta = const VerificationMeta(
    'mentionsJson',
  );
  @override
  late final GeneratedColumn<String> mentionsJson = GeneratedColumn<String>(
    'mentions_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _isStarredMeta = const VerificationMeta(
    'isStarred',
  );
  @override
  late final GeneratedColumn<bool> isStarred = GeneratedColumn<bool>(
    'is_starred',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_starred" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isPinnedMeta = const VerificationMeta(
    'isPinned',
  );
  @override
  late final GeneratedColumn<bool> isPinned = GeneratedColumn<bool>(
    'is_pinned',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_pinned" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _maxViewsMeta = const VerificationMeta(
    'maxViews',
  );
  @override
  late final GeneratedColumn<int> maxViews = GeneratedColumn<int>(
    'max_views',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _viewCountMeta = const VerificationMeta(
    'viewCount',
  );
  @override
  late final GeneratedColumn<int> viewCount = GeneratedColumn<int>(
    'view_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _deliveryStatusMeta = const VerificationMeta(
    'deliveryStatus',
  );
  @override
  late final GeneratedColumn<String> deliveryStatus = GeneratedColumn<String>(
    'delivery_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('sent'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    ownerUid,
    conversationId,
    senderUid,
    senderName,
    type,
    body,
    localFilePath,
    fileName,
    fileSizeBytes,
    durationMs,
    metadataJson,
    replyToId,
    mentionsJson,
    isStarred,
    isPinned,
    maxViews,
    viewCount,
    deliveryStatus,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'messages';
  @override
  VerificationContext validateIntegrity(
    Insertable<Message> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('owner_uid')) {
      context.handle(
        _ownerUidMeta,
        ownerUid.isAcceptableOrUnknown(data['owner_uid']!, _ownerUidMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerUidMeta);
    }
    if (data.containsKey('conversation_id')) {
      context.handle(
        _conversationIdMeta,
        conversationId.isAcceptableOrUnknown(
          data['conversation_id']!,
          _conversationIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_conversationIdMeta);
    }
    if (data.containsKey('sender_uid')) {
      context.handle(
        _senderUidMeta,
        senderUid.isAcceptableOrUnknown(data['sender_uid']!, _senderUidMeta),
      );
    } else if (isInserting) {
      context.missing(_senderUidMeta);
    }
    if (data.containsKey('sender_name')) {
      context.handle(
        _senderNameMeta,
        senderName.isAcceptableOrUnknown(data['sender_name']!, _senderNameMeta),
      );
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    if (data.containsKey('local_file_path')) {
      context.handle(
        _localFilePathMeta,
        localFilePath.isAcceptableOrUnknown(
          data['local_file_path']!,
          _localFilePathMeta,
        ),
      );
    }
    if (data.containsKey('file_name')) {
      context.handle(
        _fileNameMeta,
        fileName.isAcceptableOrUnknown(data['file_name']!, _fileNameMeta),
      );
    }
    if (data.containsKey('file_size_bytes')) {
      context.handle(
        _fileSizeBytesMeta,
        fileSizeBytes.isAcceptableOrUnknown(
          data['file_size_bytes']!,
          _fileSizeBytesMeta,
        ),
      );
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('metadata_json')) {
      context.handle(
        _metadataJsonMeta,
        metadataJson.isAcceptableOrUnknown(
          data['metadata_json']!,
          _metadataJsonMeta,
        ),
      );
    }
    if (data.containsKey('reply_to_id')) {
      context.handle(
        _replyToIdMeta,
        replyToId.isAcceptableOrUnknown(data['reply_to_id']!, _replyToIdMeta),
      );
    }
    if (data.containsKey('mentions_json')) {
      context.handle(
        _mentionsJsonMeta,
        mentionsJson.isAcceptableOrUnknown(
          data['mentions_json']!,
          _mentionsJsonMeta,
        ),
      );
    }
    if (data.containsKey('is_starred')) {
      context.handle(
        _isStarredMeta,
        isStarred.isAcceptableOrUnknown(data['is_starred']!, _isStarredMeta),
      );
    }
    if (data.containsKey('is_pinned')) {
      context.handle(
        _isPinnedMeta,
        isPinned.isAcceptableOrUnknown(data['is_pinned']!, _isPinnedMeta),
      );
    }
    if (data.containsKey('max_views')) {
      context.handle(
        _maxViewsMeta,
        maxViews.isAcceptableOrUnknown(data['max_views']!, _maxViewsMeta),
      );
    }
    if (data.containsKey('view_count')) {
      context.handle(
        _viewCountMeta,
        viewCount.isAcceptableOrUnknown(data['view_count']!, _viewCountMeta),
      );
    }
    if (data.containsKey('delivery_status')) {
      context.handle(
        _deliveryStatusMeta,
        deliveryStatus.isAcceptableOrUnknown(
          data['delivery_status']!,
          _deliveryStatusMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerUid, id};
  @override
  Message map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Message(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      ownerUid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_uid'],
      )!,
      conversationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_id'],
      )!,
      senderUid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sender_uid'],
      )!,
      senderName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sender_name'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      localFilePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_file_path'],
      ),
      fileName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_name'],
      ),
      fileSizeBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}file_size_bytes'],
      ),
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      ),
      metadataJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}metadata_json'],
      )!,
      replyToId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reply_to_id'],
      ),
      mentionsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mentions_json'],
      )!,
      isStarred: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_starred'],
      )!,
      isPinned: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_pinned'],
      )!,
      maxViews: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}max_views'],
      )!,
      viewCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}view_count'],
      )!,
      deliveryStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}delivery_status'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $MessagesTable createAlias(String alias) {
    return $MessagesTable(attachedDatabase, alias);
  }
}

class Message extends DataClass implements Insertable<Message> {
  final String id;
  final String ownerUid;
  final String conversationId;
  final String senderUid;
  final String senderName;
  final String type;
  final String body;
  final String? localFilePath;
  final String? fileName;
  final int? fileSizeBytes;
  final int? durationMs;
  final String metadataJson;
  final String? replyToId;
  final String mentionsJson;
  final bool isStarred;
  final bool isPinned;
  final int maxViews;
  final int viewCount;
  final String deliveryStatus;
  final DateTime createdAt;
  const Message({
    required this.id,
    required this.ownerUid,
    required this.conversationId,
    required this.senderUid,
    required this.senderName,
    required this.type,
    required this.body,
    this.localFilePath,
    this.fileName,
    this.fileSizeBytes,
    this.durationMs,
    required this.metadataJson,
    this.replyToId,
    required this.mentionsJson,
    required this.isStarred,
    required this.isPinned,
    required this.maxViews,
    required this.viewCount,
    required this.deliveryStatus,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['owner_uid'] = Variable<String>(ownerUid);
    map['conversation_id'] = Variable<String>(conversationId);
    map['sender_uid'] = Variable<String>(senderUid);
    map['sender_name'] = Variable<String>(senderName);
    map['type'] = Variable<String>(type);
    map['body'] = Variable<String>(body);
    if (!nullToAbsent || localFilePath != null) {
      map['local_file_path'] = Variable<String>(localFilePath);
    }
    if (!nullToAbsent || fileName != null) {
      map['file_name'] = Variable<String>(fileName);
    }
    if (!nullToAbsent || fileSizeBytes != null) {
      map['file_size_bytes'] = Variable<int>(fileSizeBytes);
    }
    if (!nullToAbsent || durationMs != null) {
      map['duration_ms'] = Variable<int>(durationMs);
    }
    map['metadata_json'] = Variable<String>(metadataJson);
    if (!nullToAbsent || replyToId != null) {
      map['reply_to_id'] = Variable<String>(replyToId);
    }
    map['mentions_json'] = Variable<String>(mentionsJson);
    map['is_starred'] = Variable<bool>(isStarred);
    map['is_pinned'] = Variable<bool>(isPinned);
    map['max_views'] = Variable<int>(maxViews);
    map['view_count'] = Variable<int>(viewCount);
    map['delivery_status'] = Variable<String>(deliveryStatus);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  MessagesCompanion toCompanion(bool nullToAbsent) {
    return MessagesCompanion(
      id: Value(id),
      ownerUid: Value(ownerUid),
      conversationId: Value(conversationId),
      senderUid: Value(senderUid),
      senderName: Value(senderName),
      type: Value(type),
      body: Value(body),
      localFilePath: localFilePath == null && nullToAbsent
          ? const Value.absent()
          : Value(localFilePath),
      fileName: fileName == null && nullToAbsent
          ? const Value.absent()
          : Value(fileName),
      fileSizeBytes: fileSizeBytes == null && nullToAbsent
          ? const Value.absent()
          : Value(fileSizeBytes),
      durationMs: durationMs == null && nullToAbsent
          ? const Value.absent()
          : Value(durationMs),
      metadataJson: Value(metadataJson),
      replyToId: replyToId == null && nullToAbsent
          ? const Value.absent()
          : Value(replyToId),
      mentionsJson: Value(mentionsJson),
      isStarred: Value(isStarred),
      isPinned: Value(isPinned),
      maxViews: Value(maxViews),
      viewCount: Value(viewCount),
      deliveryStatus: Value(deliveryStatus),
      createdAt: Value(createdAt),
    );
  }

  factory Message.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Message(
      id: serializer.fromJson<String>(json['id']),
      ownerUid: serializer.fromJson<String>(json['ownerUid']),
      conversationId: serializer.fromJson<String>(json['conversationId']),
      senderUid: serializer.fromJson<String>(json['senderUid']),
      senderName: serializer.fromJson<String>(json['senderName']),
      type: serializer.fromJson<String>(json['type']),
      body: serializer.fromJson<String>(json['body']),
      localFilePath: serializer.fromJson<String?>(json['localFilePath']),
      fileName: serializer.fromJson<String?>(json['fileName']),
      fileSizeBytes: serializer.fromJson<int?>(json['fileSizeBytes']),
      durationMs: serializer.fromJson<int?>(json['durationMs']),
      metadataJson: serializer.fromJson<String>(json['metadataJson']),
      replyToId: serializer.fromJson<String?>(json['replyToId']),
      mentionsJson: serializer.fromJson<String>(json['mentionsJson']),
      isStarred: serializer.fromJson<bool>(json['isStarred']),
      isPinned: serializer.fromJson<bool>(json['isPinned']),
      maxViews: serializer.fromJson<int>(json['maxViews']),
      viewCount: serializer.fromJson<int>(json['viewCount']),
      deliveryStatus: serializer.fromJson<String>(json['deliveryStatus']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'ownerUid': serializer.toJson<String>(ownerUid),
      'conversationId': serializer.toJson<String>(conversationId),
      'senderUid': serializer.toJson<String>(senderUid),
      'senderName': serializer.toJson<String>(senderName),
      'type': serializer.toJson<String>(type),
      'body': serializer.toJson<String>(body),
      'localFilePath': serializer.toJson<String?>(localFilePath),
      'fileName': serializer.toJson<String?>(fileName),
      'fileSizeBytes': serializer.toJson<int?>(fileSizeBytes),
      'durationMs': serializer.toJson<int?>(durationMs),
      'metadataJson': serializer.toJson<String>(metadataJson),
      'replyToId': serializer.toJson<String?>(replyToId),
      'mentionsJson': serializer.toJson<String>(mentionsJson),
      'isStarred': serializer.toJson<bool>(isStarred),
      'isPinned': serializer.toJson<bool>(isPinned),
      'maxViews': serializer.toJson<int>(maxViews),
      'viewCount': serializer.toJson<int>(viewCount),
      'deliveryStatus': serializer.toJson<String>(deliveryStatus),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  Message copyWith({
    String? id,
    String? ownerUid,
    String? conversationId,
    String? senderUid,
    String? senderName,
    String? type,
    String? body,
    Value<String?> localFilePath = const Value.absent(),
    Value<String?> fileName = const Value.absent(),
    Value<int?> fileSizeBytes = const Value.absent(),
    Value<int?> durationMs = const Value.absent(),
    String? metadataJson,
    Value<String?> replyToId = const Value.absent(),
    String? mentionsJson,
    bool? isStarred,
    bool? isPinned,
    int? maxViews,
    int? viewCount,
    String? deliveryStatus,
    DateTime? createdAt,
  }) => Message(
    id: id ?? this.id,
    ownerUid: ownerUid ?? this.ownerUid,
    conversationId: conversationId ?? this.conversationId,
    senderUid: senderUid ?? this.senderUid,
    senderName: senderName ?? this.senderName,
    type: type ?? this.type,
    body: body ?? this.body,
    localFilePath: localFilePath.present
        ? localFilePath.value
        : this.localFilePath,
    fileName: fileName.present ? fileName.value : this.fileName,
    fileSizeBytes: fileSizeBytes.present
        ? fileSizeBytes.value
        : this.fileSizeBytes,
    durationMs: durationMs.present ? durationMs.value : this.durationMs,
    metadataJson: metadataJson ?? this.metadataJson,
    replyToId: replyToId.present ? replyToId.value : this.replyToId,
    mentionsJson: mentionsJson ?? this.mentionsJson,
    isStarred: isStarred ?? this.isStarred,
    isPinned: isPinned ?? this.isPinned,
    maxViews: maxViews ?? this.maxViews,
    viewCount: viewCount ?? this.viewCount,
    deliveryStatus: deliveryStatus ?? this.deliveryStatus,
    createdAt: createdAt ?? this.createdAt,
  );
  Message copyWithCompanion(MessagesCompanion data) {
    return Message(
      id: data.id.present ? data.id.value : this.id,
      ownerUid: data.ownerUid.present ? data.ownerUid.value : this.ownerUid,
      conversationId: data.conversationId.present
          ? data.conversationId.value
          : this.conversationId,
      senderUid: data.senderUid.present ? data.senderUid.value : this.senderUid,
      senderName: data.senderName.present
          ? data.senderName.value
          : this.senderName,
      type: data.type.present ? data.type.value : this.type,
      body: data.body.present ? data.body.value : this.body,
      localFilePath: data.localFilePath.present
          ? data.localFilePath.value
          : this.localFilePath,
      fileName: data.fileName.present ? data.fileName.value : this.fileName,
      fileSizeBytes: data.fileSizeBytes.present
          ? data.fileSizeBytes.value
          : this.fileSizeBytes,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      metadataJson: data.metadataJson.present
          ? data.metadataJson.value
          : this.metadataJson,
      replyToId: data.replyToId.present ? data.replyToId.value : this.replyToId,
      mentionsJson: data.mentionsJson.present
          ? data.mentionsJson.value
          : this.mentionsJson,
      isStarred: data.isStarred.present ? data.isStarred.value : this.isStarred,
      isPinned: data.isPinned.present ? data.isPinned.value : this.isPinned,
      maxViews: data.maxViews.present ? data.maxViews.value : this.maxViews,
      viewCount: data.viewCount.present ? data.viewCount.value : this.viewCount,
      deliveryStatus: data.deliveryStatus.present
          ? data.deliveryStatus.value
          : this.deliveryStatus,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Message(')
          ..write('id: $id, ')
          ..write('ownerUid: $ownerUid, ')
          ..write('conversationId: $conversationId, ')
          ..write('senderUid: $senderUid, ')
          ..write('senderName: $senderName, ')
          ..write('type: $type, ')
          ..write('body: $body, ')
          ..write('localFilePath: $localFilePath, ')
          ..write('fileName: $fileName, ')
          ..write('fileSizeBytes: $fileSizeBytes, ')
          ..write('durationMs: $durationMs, ')
          ..write('metadataJson: $metadataJson, ')
          ..write('replyToId: $replyToId, ')
          ..write('mentionsJson: $mentionsJson, ')
          ..write('isStarred: $isStarred, ')
          ..write('isPinned: $isPinned, ')
          ..write('maxViews: $maxViews, ')
          ..write('viewCount: $viewCount, ')
          ..write('deliveryStatus: $deliveryStatus, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    ownerUid,
    conversationId,
    senderUid,
    senderName,
    type,
    body,
    localFilePath,
    fileName,
    fileSizeBytes,
    durationMs,
    metadataJson,
    replyToId,
    mentionsJson,
    isStarred,
    isPinned,
    maxViews,
    viewCount,
    deliveryStatus,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Message &&
          other.id == this.id &&
          other.ownerUid == this.ownerUid &&
          other.conversationId == this.conversationId &&
          other.senderUid == this.senderUid &&
          other.senderName == this.senderName &&
          other.type == this.type &&
          other.body == this.body &&
          other.localFilePath == this.localFilePath &&
          other.fileName == this.fileName &&
          other.fileSizeBytes == this.fileSizeBytes &&
          other.durationMs == this.durationMs &&
          other.metadataJson == this.metadataJson &&
          other.replyToId == this.replyToId &&
          other.mentionsJson == this.mentionsJson &&
          other.isStarred == this.isStarred &&
          other.isPinned == this.isPinned &&
          other.maxViews == this.maxViews &&
          other.viewCount == this.viewCount &&
          other.deliveryStatus == this.deliveryStatus &&
          other.createdAt == this.createdAt);
}

class MessagesCompanion extends UpdateCompanion<Message> {
  final Value<String> id;
  final Value<String> ownerUid;
  final Value<String> conversationId;
  final Value<String> senderUid;
  final Value<String> senderName;
  final Value<String> type;
  final Value<String> body;
  final Value<String?> localFilePath;
  final Value<String?> fileName;
  final Value<int?> fileSizeBytes;
  final Value<int?> durationMs;
  final Value<String> metadataJson;
  final Value<String?> replyToId;
  final Value<String> mentionsJson;
  final Value<bool> isStarred;
  final Value<bool> isPinned;
  final Value<int> maxViews;
  final Value<int> viewCount;
  final Value<String> deliveryStatus;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const MessagesCompanion({
    this.id = const Value.absent(),
    this.ownerUid = const Value.absent(),
    this.conversationId = const Value.absent(),
    this.senderUid = const Value.absent(),
    this.senderName = const Value.absent(),
    this.type = const Value.absent(),
    this.body = const Value.absent(),
    this.localFilePath = const Value.absent(),
    this.fileName = const Value.absent(),
    this.fileSizeBytes = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.metadataJson = const Value.absent(),
    this.replyToId = const Value.absent(),
    this.mentionsJson = const Value.absent(),
    this.isStarred = const Value.absent(),
    this.isPinned = const Value.absent(),
    this.maxViews = const Value.absent(),
    this.viewCount = const Value.absent(),
    this.deliveryStatus = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MessagesCompanion.insert({
    required String id,
    required String ownerUid,
    required String conversationId,
    required String senderUid,
    this.senderName = const Value.absent(),
    this.type = const Value.absent(),
    required String body,
    this.localFilePath = const Value.absent(),
    this.fileName = const Value.absent(),
    this.fileSizeBytes = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.metadataJson = const Value.absent(),
    this.replyToId = const Value.absent(),
    this.mentionsJson = const Value.absent(),
    this.isStarred = const Value.absent(),
    this.isPinned = const Value.absent(),
    this.maxViews = const Value.absent(),
    this.viewCount = const Value.absent(),
    this.deliveryStatus = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       ownerUid = Value(ownerUid),
       conversationId = Value(conversationId),
       senderUid = Value(senderUid),
       body = Value(body),
       createdAt = Value(createdAt);
  static Insertable<Message> custom({
    Expression<String>? id,
    Expression<String>? ownerUid,
    Expression<String>? conversationId,
    Expression<String>? senderUid,
    Expression<String>? senderName,
    Expression<String>? type,
    Expression<String>? body,
    Expression<String>? localFilePath,
    Expression<String>? fileName,
    Expression<int>? fileSizeBytes,
    Expression<int>? durationMs,
    Expression<String>? metadataJson,
    Expression<String>? replyToId,
    Expression<String>? mentionsJson,
    Expression<bool>? isStarred,
    Expression<bool>? isPinned,
    Expression<int>? maxViews,
    Expression<int>? viewCount,
    Expression<String>? deliveryStatus,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (ownerUid != null) 'owner_uid': ownerUid,
      if (conversationId != null) 'conversation_id': conversationId,
      if (senderUid != null) 'sender_uid': senderUid,
      if (senderName != null) 'sender_name': senderName,
      if (type != null) 'type': type,
      if (body != null) 'body': body,
      if (localFilePath != null) 'local_file_path': localFilePath,
      if (fileName != null) 'file_name': fileName,
      if (fileSizeBytes != null) 'file_size_bytes': fileSizeBytes,
      if (durationMs != null) 'duration_ms': durationMs,
      if (metadataJson != null) 'metadata_json': metadataJson,
      if (replyToId != null) 'reply_to_id': replyToId,
      if (mentionsJson != null) 'mentions_json': mentionsJson,
      if (isStarred != null) 'is_starred': isStarred,
      if (isPinned != null) 'is_pinned': isPinned,
      if (maxViews != null) 'max_views': maxViews,
      if (viewCount != null) 'view_count': viewCount,
      if (deliveryStatus != null) 'delivery_status': deliveryStatus,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MessagesCompanion copyWith({
    Value<String>? id,
    Value<String>? ownerUid,
    Value<String>? conversationId,
    Value<String>? senderUid,
    Value<String>? senderName,
    Value<String>? type,
    Value<String>? body,
    Value<String?>? localFilePath,
    Value<String?>? fileName,
    Value<int?>? fileSizeBytes,
    Value<int?>? durationMs,
    Value<String>? metadataJson,
    Value<String?>? replyToId,
    Value<String>? mentionsJson,
    Value<bool>? isStarred,
    Value<bool>? isPinned,
    Value<int>? maxViews,
    Value<int>? viewCount,
    Value<String>? deliveryStatus,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return MessagesCompanion(
      id: id ?? this.id,
      ownerUid: ownerUid ?? this.ownerUid,
      conversationId: conversationId ?? this.conversationId,
      senderUid: senderUid ?? this.senderUid,
      senderName: senderName ?? this.senderName,
      type: type ?? this.type,
      body: body ?? this.body,
      localFilePath: localFilePath ?? this.localFilePath,
      fileName: fileName ?? this.fileName,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      durationMs: durationMs ?? this.durationMs,
      metadataJson: metadataJson ?? this.metadataJson,
      replyToId: replyToId ?? this.replyToId,
      mentionsJson: mentionsJson ?? this.mentionsJson,
      isStarred: isStarred ?? this.isStarred,
      isPinned: isPinned ?? this.isPinned,
      maxViews: maxViews ?? this.maxViews,
      viewCount: viewCount ?? this.viewCount,
      deliveryStatus: deliveryStatus ?? this.deliveryStatus,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (ownerUid.present) {
      map['owner_uid'] = Variable<String>(ownerUid.value);
    }
    if (conversationId.present) {
      map['conversation_id'] = Variable<String>(conversationId.value);
    }
    if (senderUid.present) {
      map['sender_uid'] = Variable<String>(senderUid.value);
    }
    if (senderName.present) {
      map['sender_name'] = Variable<String>(senderName.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (localFilePath.present) {
      map['local_file_path'] = Variable<String>(localFilePath.value);
    }
    if (fileName.present) {
      map['file_name'] = Variable<String>(fileName.value);
    }
    if (fileSizeBytes.present) {
      map['file_size_bytes'] = Variable<int>(fileSizeBytes.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (metadataJson.present) {
      map['metadata_json'] = Variable<String>(metadataJson.value);
    }
    if (replyToId.present) {
      map['reply_to_id'] = Variable<String>(replyToId.value);
    }
    if (mentionsJson.present) {
      map['mentions_json'] = Variable<String>(mentionsJson.value);
    }
    if (isStarred.present) {
      map['is_starred'] = Variable<bool>(isStarred.value);
    }
    if (isPinned.present) {
      map['is_pinned'] = Variable<bool>(isPinned.value);
    }
    if (maxViews.present) {
      map['max_views'] = Variable<int>(maxViews.value);
    }
    if (viewCount.present) {
      map['view_count'] = Variable<int>(viewCount.value);
    }
    if (deliveryStatus.present) {
      map['delivery_status'] = Variable<String>(deliveryStatus.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MessagesCompanion(')
          ..write('id: $id, ')
          ..write('ownerUid: $ownerUid, ')
          ..write('conversationId: $conversationId, ')
          ..write('senderUid: $senderUid, ')
          ..write('senderName: $senderName, ')
          ..write('type: $type, ')
          ..write('body: $body, ')
          ..write('localFilePath: $localFilePath, ')
          ..write('fileName: $fileName, ')
          ..write('fileSizeBytes: $fileSizeBytes, ')
          ..write('durationMs: $durationMs, ')
          ..write('metadataJson: $metadataJson, ')
          ..write('replyToId: $replyToId, ')
          ..write('mentionsJson: $mentionsJson, ')
          ..write('isStarred: $isStarred, ')
          ..write('isPinned: $isPinned, ')
          ..write('maxViews: $maxViews, ')
          ..write('viewCount: $viewCount, ')
          ..write('deliveryStatus: $deliveryStatus, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ScheduledMessagesTable extends ScheduledMessages
    with TableInfo<$ScheduledMessagesTable, ScheduledMessage> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ScheduledMessagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ownerUidMeta = const VerificationMeta(
    'ownerUid',
  );
  @override
  late final GeneratedColumn<String> ownerUid = GeneratedColumn<String>(
    'owner_uid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _conversationIdMeta = const VerificationMeta(
    'conversationId',
  );
  @override
  late final GeneratedColumn<String> conversationId = GeneratedColumn<String>(
    'conversation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _recipientUidMeta = const VerificationMeta(
    'recipientUid',
  );
  @override
  late final GeneratedColumn<String> recipientUid = GeneratedColumn<String>(
    'recipient_uid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('text'),
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _localFilePathMeta = const VerificationMeta(
    'localFilePath',
  );
  @override
  late final GeneratedColumn<String> localFilePath = GeneratedColumn<String>(
    'local_file_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _scheduledForMeta = const VerificationMeta(
    'scheduledFor',
  );
  @override
  late final GeneratedColumn<DateTime> scheduledFor = GeneratedColumn<DateTime>(
    'scheduled_for',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('queued'),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    ownerUid,
    conversationId,
    recipientUid,
    type,
    body,
    localFilePath,
    scheduledFor,
    status,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'scheduled_messages';
  @override
  VerificationContext validateIntegrity(
    Insertable<ScheduledMessage> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('owner_uid')) {
      context.handle(
        _ownerUidMeta,
        ownerUid.isAcceptableOrUnknown(data['owner_uid']!, _ownerUidMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerUidMeta);
    }
    if (data.containsKey('conversation_id')) {
      context.handle(
        _conversationIdMeta,
        conversationId.isAcceptableOrUnknown(
          data['conversation_id']!,
          _conversationIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_conversationIdMeta);
    }
    if (data.containsKey('recipient_uid')) {
      context.handle(
        _recipientUidMeta,
        recipientUid.isAcceptableOrUnknown(
          data['recipient_uid']!,
          _recipientUidMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_recipientUidMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    if (data.containsKey('local_file_path')) {
      context.handle(
        _localFilePathMeta,
        localFilePath.isAcceptableOrUnknown(
          data['local_file_path']!,
          _localFilePathMeta,
        ),
      );
    }
    if (data.containsKey('scheduled_for')) {
      context.handle(
        _scheduledForMeta,
        scheduledFor.isAcceptableOrUnknown(
          data['scheduled_for']!,
          _scheduledForMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_scheduledForMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ScheduledMessage map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ScheduledMessage(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      ownerUid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_uid'],
      )!,
      conversationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_id'],
      )!,
      recipientUid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}recipient_uid'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      localFilePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_file_path'],
      ),
      scheduledFor: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}scheduled_for'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
    );
  }

  @override
  $ScheduledMessagesTable createAlias(String alias) {
    return $ScheduledMessagesTable(attachedDatabase, alias);
  }
}

class ScheduledMessage extends DataClass
    implements Insertable<ScheduledMessage> {
  final String id;
  final String ownerUid;
  final String conversationId;
  final String recipientUid;
  final String type;
  final String body;
  final String? localFilePath;
  final DateTime scheduledFor;
  final String status;
  const ScheduledMessage({
    required this.id,
    required this.ownerUid,
    required this.conversationId,
    required this.recipientUid,
    required this.type,
    required this.body,
    this.localFilePath,
    required this.scheduledFor,
    required this.status,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['owner_uid'] = Variable<String>(ownerUid);
    map['conversation_id'] = Variable<String>(conversationId);
    map['recipient_uid'] = Variable<String>(recipientUid);
    map['type'] = Variable<String>(type);
    map['body'] = Variable<String>(body);
    if (!nullToAbsent || localFilePath != null) {
      map['local_file_path'] = Variable<String>(localFilePath);
    }
    map['scheduled_for'] = Variable<DateTime>(scheduledFor);
    map['status'] = Variable<String>(status);
    return map;
  }

  ScheduledMessagesCompanion toCompanion(bool nullToAbsent) {
    return ScheduledMessagesCompanion(
      id: Value(id),
      ownerUid: Value(ownerUid),
      conversationId: Value(conversationId),
      recipientUid: Value(recipientUid),
      type: Value(type),
      body: Value(body),
      localFilePath: localFilePath == null && nullToAbsent
          ? const Value.absent()
          : Value(localFilePath),
      scheduledFor: Value(scheduledFor),
      status: Value(status),
    );
  }

  factory ScheduledMessage.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ScheduledMessage(
      id: serializer.fromJson<String>(json['id']),
      ownerUid: serializer.fromJson<String>(json['ownerUid']),
      conversationId: serializer.fromJson<String>(json['conversationId']),
      recipientUid: serializer.fromJson<String>(json['recipientUid']),
      type: serializer.fromJson<String>(json['type']),
      body: serializer.fromJson<String>(json['body']),
      localFilePath: serializer.fromJson<String?>(json['localFilePath']),
      scheduledFor: serializer.fromJson<DateTime>(json['scheduledFor']),
      status: serializer.fromJson<String>(json['status']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'ownerUid': serializer.toJson<String>(ownerUid),
      'conversationId': serializer.toJson<String>(conversationId),
      'recipientUid': serializer.toJson<String>(recipientUid),
      'type': serializer.toJson<String>(type),
      'body': serializer.toJson<String>(body),
      'localFilePath': serializer.toJson<String?>(localFilePath),
      'scheduledFor': serializer.toJson<DateTime>(scheduledFor),
      'status': serializer.toJson<String>(status),
    };
  }

  ScheduledMessage copyWith({
    String? id,
    String? ownerUid,
    String? conversationId,
    String? recipientUid,
    String? type,
    String? body,
    Value<String?> localFilePath = const Value.absent(),
    DateTime? scheduledFor,
    String? status,
  }) => ScheduledMessage(
    id: id ?? this.id,
    ownerUid: ownerUid ?? this.ownerUid,
    conversationId: conversationId ?? this.conversationId,
    recipientUid: recipientUid ?? this.recipientUid,
    type: type ?? this.type,
    body: body ?? this.body,
    localFilePath: localFilePath.present
        ? localFilePath.value
        : this.localFilePath,
    scheduledFor: scheduledFor ?? this.scheduledFor,
    status: status ?? this.status,
  );
  ScheduledMessage copyWithCompanion(ScheduledMessagesCompanion data) {
    return ScheduledMessage(
      id: data.id.present ? data.id.value : this.id,
      ownerUid: data.ownerUid.present ? data.ownerUid.value : this.ownerUid,
      conversationId: data.conversationId.present
          ? data.conversationId.value
          : this.conversationId,
      recipientUid: data.recipientUid.present
          ? data.recipientUid.value
          : this.recipientUid,
      type: data.type.present ? data.type.value : this.type,
      body: data.body.present ? data.body.value : this.body,
      localFilePath: data.localFilePath.present
          ? data.localFilePath.value
          : this.localFilePath,
      scheduledFor: data.scheduledFor.present
          ? data.scheduledFor.value
          : this.scheduledFor,
      status: data.status.present ? data.status.value : this.status,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ScheduledMessage(')
          ..write('id: $id, ')
          ..write('ownerUid: $ownerUid, ')
          ..write('conversationId: $conversationId, ')
          ..write('recipientUid: $recipientUid, ')
          ..write('type: $type, ')
          ..write('body: $body, ')
          ..write('localFilePath: $localFilePath, ')
          ..write('scheduledFor: $scheduledFor, ')
          ..write('status: $status')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    ownerUid,
    conversationId,
    recipientUid,
    type,
    body,
    localFilePath,
    scheduledFor,
    status,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ScheduledMessage &&
          other.id == this.id &&
          other.ownerUid == this.ownerUid &&
          other.conversationId == this.conversationId &&
          other.recipientUid == this.recipientUid &&
          other.type == this.type &&
          other.body == this.body &&
          other.localFilePath == this.localFilePath &&
          other.scheduledFor == this.scheduledFor &&
          other.status == this.status);
}

class ScheduledMessagesCompanion extends UpdateCompanion<ScheduledMessage> {
  final Value<String> id;
  final Value<String> ownerUid;
  final Value<String> conversationId;
  final Value<String> recipientUid;
  final Value<String> type;
  final Value<String> body;
  final Value<String?> localFilePath;
  final Value<DateTime> scheduledFor;
  final Value<String> status;
  final Value<int> rowid;
  const ScheduledMessagesCompanion({
    this.id = const Value.absent(),
    this.ownerUid = const Value.absent(),
    this.conversationId = const Value.absent(),
    this.recipientUid = const Value.absent(),
    this.type = const Value.absent(),
    this.body = const Value.absent(),
    this.localFilePath = const Value.absent(),
    this.scheduledFor = const Value.absent(),
    this.status = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ScheduledMessagesCompanion.insert({
    required String id,
    required String ownerUid,
    required String conversationId,
    required String recipientUid,
    this.type = const Value.absent(),
    required String body,
    this.localFilePath = const Value.absent(),
    required DateTime scheduledFor,
    this.status = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       ownerUid = Value(ownerUid),
       conversationId = Value(conversationId),
       recipientUid = Value(recipientUid),
       body = Value(body),
       scheduledFor = Value(scheduledFor);
  static Insertable<ScheduledMessage> custom({
    Expression<String>? id,
    Expression<String>? ownerUid,
    Expression<String>? conversationId,
    Expression<String>? recipientUid,
    Expression<String>? type,
    Expression<String>? body,
    Expression<String>? localFilePath,
    Expression<DateTime>? scheduledFor,
    Expression<String>? status,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (ownerUid != null) 'owner_uid': ownerUid,
      if (conversationId != null) 'conversation_id': conversationId,
      if (recipientUid != null) 'recipient_uid': recipientUid,
      if (type != null) 'type': type,
      if (body != null) 'body': body,
      if (localFilePath != null) 'local_file_path': localFilePath,
      if (scheduledFor != null) 'scheduled_for': scheduledFor,
      if (status != null) 'status': status,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ScheduledMessagesCompanion copyWith({
    Value<String>? id,
    Value<String>? ownerUid,
    Value<String>? conversationId,
    Value<String>? recipientUid,
    Value<String>? type,
    Value<String>? body,
    Value<String?>? localFilePath,
    Value<DateTime>? scheduledFor,
    Value<String>? status,
    Value<int>? rowid,
  }) {
    return ScheduledMessagesCompanion(
      id: id ?? this.id,
      ownerUid: ownerUid ?? this.ownerUid,
      conversationId: conversationId ?? this.conversationId,
      recipientUid: recipientUid ?? this.recipientUid,
      type: type ?? this.type,
      body: body ?? this.body,
      localFilePath: localFilePath ?? this.localFilePath,
      scheduledFor: scheduledFor ?? this.scheduledFor,
      status: status ?? this.status,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (ownerUid.present) {
      map['owner_uid'] = Variable<String>(ownerUid.value);
    }
    if (conversationId.present) {
      map['conversation_id'] = Variable<String>(conversationId.value);
    }
    if (recipientUid.present) {
      map['recipient_uid'] = Variable<String>(recipientUid.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (localFilePath.present) {
      map['local_file_path'] = Variable<String>(localFilePath.value);
    }
    if (scheduledFor.present) {
      map['scheduled_for'] = Variable<DateTime>(scheduledFor.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ScheduledMessagesCompanion(')
          ..write('id: $id, ')
          ..write('ownerUid: $ownerUid, ')
          ..write('conversationId: $conversationId, ')
          ..write('recipientUid: $recipientUid, ')
          ..write('type: $type, ')
          ..write('body: $body, ')
          ..write('localFilePath: $localFilePath, ')
          ..write('scheduledFor: $scheduledFor, ')
          ..write('status: $status, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalStoriesTable extends LocalStories
    with TableInfo<$LocalStoriesTable, LocalStory> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalStoriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorUidMeta = const VerificationMeta(
    'authorUid',
  );
  @override
  late final GeneratedColumn<String> authorUid = GeneratedColumn<String>(
    'author_uid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorNameMeta = const VerificationMeta(
    'authorName',
  );
  @override
  late final GeneratedColumn<String> authorName = GeneratedColumn<String>(
    'author_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorAvatarMeta = const VerificationMeta(
    'authorAvatar',
  );
  @override
  late final GeneratedColumn<String> authorAvatar = GeneratedColumn<String>(
    'author_avatar',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mediaTypeMeta = const VerificationMeta(
    'mediaType',
  );
  @override
  late final GeneratedColumn<String> mediaType = GeneratedColumn<String>(
    'media_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _textContentMeta = const VerificationMeta(
    'textContent',
  );
  @override
  late final GeneratedColumn<String> textContent = GeneratedColumn<String>(
    'text_content',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _bgColorHexMeta = const VerificationMeta(
    'bgColorHex',
  );
  @override
  late final GeneratedColumn<String> bgColorHex = GeneratedColumn<String>(
    'bg_color_hex',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('#5B4BDB'),
  );
  static const VerificationMeta _localMediaPathMeta = const VerificationMeta(
    'localMediaPath',
  );
  @override
  late final GeneratedColumn<String> localMediaPath = GeneratedColumn<String>(
    'local_media_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _audienceMeta = const VerificationMeta(
    'audience',
  );
  @override
  late final GeneratedColumn<String> audience = GeneratedColumn<String>(
    'audience',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('all'),
  );
  static const VerificationMeta _likedByMeMeta = const VerificationMeta(
    'likedByMe',
  );
  @override
  late final GeneratedColumn<bool> likedByMe = GeneratedColumn<bool>(
    'liked_by_me',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("liked_by_me" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _expiresAtMeta = const VerificationMeta(
    'expiresAt',
  );
  @override
  late final GeneratedColumn<DateTime> expiresAt = GeneratedColumn<DateTime>(
    'expires_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    authorUid,
    authorName,
    authorAvatar,
    mediaType,
    textContent,
    bgColorHex,
    localMediaPath,
    audience,
    likedByMe,
    createdAt,
    expiresAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_stories';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalStory> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('author_uid')) {
      context.handle(
        _authorUidMeta,
        authorUid.isAcceptableOrUnknown(data['author_uid']!, _authorUidMeta),
      );
    } else if (isInserting) {
      context.missing(_authorUidMeta);
    }
    if (data.containsKey('author_name')) {
      context.handle(
        _authorNameMeta,
        authorName.isAcceptableOrUnknown(data['author_name']!, _authorNameMeta),
      );
    } else if (isInserting) {
      context.missing(_authorNameMeta);
    }
    if (data.containsKey('author_avatar')) {
      context.handle(
        _authorAvatarMeta,
        authorAvatar.isAcceptableOrUnknown(
          data['author_avatar']!,
          _authorAvatarMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_authorAvatarMeta);
    }
    if (data.containsKey('media_type')) {
      context.handle(
        _mediaTypeMeta,
        mediaType.isAcceptableOrUnknown(data['media_type']!, _mediaTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_mediaTypeMeta);
    }
    if (data.containsKey('text_content')) {
      context.handle(
        _textContentMeta,
        textContent.isAcceptableOrUnknown(
          data['text_content']!,
          _textContentMeta,
        ),
      );
    }
    if (data.containsKey('bg_color_hex')) {
      context.handle(
        _bgColorHexMeta,
        bgColorHex.isAcceptableOrUnknown(
          data['bg_color_hex']!,
          _bgColorHexMeta,
        ),
      );
    }
    if (data.containsKey('local_media_path')) {
      context.handle(
        _localMediaPathMeta,
        localMediaPath.isAcceptableOrUnknown(
          data['local_media_path']!,
          _localMediaPathMeta,
        ),
      );
    }
    if (data.containsKey('audience')) {
      context.handle(
        _audienceMeta,
        audience.isAcceptableOrUnknown(data['audience']!, _audienceMeta),
      );
    }
    if (data.containsKey('liked_by_me')) {
      context.handle(
        _likedByMeMeta,
        likedByMe.isAcceptableOrUnknown(data['liked_by_me']!, _likedByMeMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('expires_at')) {
      context.handle(
        _expiresAtMeta,
        expiresAt.isAcceptableOrUnknown(data['expires_at']!, _expiresAtMeta),
      );
    } else if (isInserting) {
      context.missing(_expiresAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalStory map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalStory(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      authorUid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_uid'],
      )!,
      authorName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_name'],
      )!,
      authorAvatar: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_avatar'],
      )!,
      mediaType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}media_type'],
      )!,
      textContent: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}text_content'],
      )!,
      bgColorHex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bg_color_hex'],
      )!,
      localMediaPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_media_path'],
      ),
      audience: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}audience'],
      )!,
      likedByMe: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}liked_by_me'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      expiresAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}expires_at'],
      )!,
    );
  }

  @override
  $LocalStoriesTable createAlias(String alias) {
    return $LocalStoriesTable(attachedDatabase, alias);
  }
}

class LocalStory extends DataClass implements Insertable<LocalStory> {
  final String id;
  final String authorUid;
  final String authorName;
  final String authorAvatar;
  final String mediaType;
  final String textContent;
  final String bgColorHex;
  final String? localMediaPath;
  final String audience;
  final bool likedByMe;
  final DateTime createdAt;
  final DateTime expiresAt;
  const LocalStory({
    required this.id,
    required this.authorUid,
    required this.authorName,
    required this.authorAvatar,
    required this.mediaType,
    required this.textContent,
    required this.bgColorHex,
    this.localMediaPath,
    required this.audience,
    required this.likedByMe,
    required this.createdAt,
    required this.expiresAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['author_uid'] = Variable<String>(authorUid);
    map['author_name'] = Variable<String>(authorName);
    map['author_avatar'] = Variable<String>(authorAvatar);
    map['media_type'] = Variable<String>(mediaType);
    map['text_content'] = Variable<String>(textContent);
    map['bg_color_hex'] = Variable<String>(bgColorHex);
    if (!nullToAbsent || localMediaPath != null) {
      map['local_media_path'] = Variable<String>(localMediaPath);
    }
    map['audience'] = Variable<String>(audience);
    map['liked_by_me'] = Variable<bool>(likedByMe);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['expires_at'] = Variable<DateTime>(expiresAt);
    return map;
  }

  LocalStoriesCompanion toCompanion(bool nullToAbsent) {
    return LocalStoriesCompanion(
      id: Value(id),
      authorUid: Value(authorUid),
      authorName: Value(authorName),
      authorAvatar: Value(authorAvatar),
      mediaType: Value(mediaType),
      textContent: Value(textContent),
      bgColorHex: Value(bgColorHex),
      localMediaPath: localMediaPath == null && nullToAbsent
          ? const Value.absent()
          : Value(localMediaPath),
      audience: Value(audience),
      likedByMe: Value(likedByMe),
      createdAt: Value(createdAt),
      expiresAt: Value(expiresAt),
    );
  }

  factory LocalStory.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalStory(
      id: serializer.fromJson<String>(json['id']),
      authorUid: serializer.fromJson<String>(json['authorUid']),
      authorName: serializer.fromJson<String>(json['authorName']),
      authorAvatar: serializer.fromJson<String>(json['authorAvatar']),
      mediaType: serializer.fromJson<String>(json['mediaType']),
      textContent: serializer.fromJson<String>(json['textContent']),
      bgColorHex: serializer.fromJson<String>(json['bgColorHex']),
      localMediaPath: serializer.fromJson<String?>(json['localMediaPath']),
      audience: serializer.fromJson<String>(json['audience']),
      likedByMe: serializer.fromJson<bool>(json['likedByMe']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      expiresAt: serializer.fromJson<DateTime>(json['expiresAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'authorUid': serializer.toJson<String>(authorUid),
      'authorName': serializer.toJson<String>(authorName),
      'authorAvatar': serializer.toJson<String>(authorAvatar),
      'mediaType': serializer.toJson<String>(mediaType),
      'textContent': serializer.toJson<String>(textContent),
      'bgColorHex': serializer.toJson<String>(bgColorHex),
      'localMediaPath': serializer.toJson<String?>(localMediaPath),
      'audience': serializer.toJson<String>(audience),
      'likedByMe': serializer.toJson<bool>(likedByMe),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'expiresAt': serializer.toJson<DateTime>(expiresAt),
    };
  }

  LocalStory copyWith({
    String? id,
    String? authorUid,
    String? authorName,
    String? authorAvatar,
    String? mediaType,
    String? textContent,
    String? bgColorHex,
    Value<String?> localMediaPath = const Value.absent(),
    String? audience,
    bool? likedByMe,
    DateTime? createdAt,
    DateTime? expiresAt,
  }) => LocalStory(
    id: id ?? this.id,
    authorUid: authorUid ?? this.authorUid,
    authorName: authorName ?? this.authorName,
    authorAvatar: authorAvatar ?? this.authorAvatar,
    mediaType: mediaType ?? this.mediaType,
    textContent: textContent ?? this.textContent,
    bgColorHex: bgColorHex ?? this.bgColorHex,
    localMediaPath: localMediaPath.present
        ? localMediaPath.value
        : this.localMediaPath,
    audience: audience ?? this.audience,
    likedByMe: likedByMe ?? this.likedByMe,
    createdAt: createdAt ?? this.createdAt,
    expiresAt: expiresAt ?? this.expiresAt,
  );
  LocalStory copyWithCompanion(LocalStoriesCompanion data) {
    return LocalStory(
      id: data.id.present ? data.id.value : this.id,
      authorUid: data.authorUid.present ? data.authorUid.value : this.authorUid,
      authorName: data.authorName.present
          ? data.authorName.value
          : this.authorName,
      authorAvatar: data.authorAvatar.present
          ? data.authorAvatar.value
          : this.authorAvatar,
      mediaType: data.mediaType.present ? data.mediaType.value : this.mediaType,
      textContent: data.textContent.present
          ? data.textContent.value
          : this.textContent,
      bgColorHex: data.bgColorHex.present
          ? data.bgColorHex.value
          : this.bgColorHex,
      localMediaPath: data.localMediaPath.present
          ? data.localMediaPath.value
          : this.localMediaPath,
      audience: data.audience.present ? data.audience.value : this.audience,
      likedByMe: data.likedByMe.present ? data.likedByMe.value : this.likedByMe,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      expiresAt: data.expiresAt.present ? data.expiresAt.value : this.expiresAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalStory(')
          ..write('id: $id, ')
          ..write('authorUid: $authorUid, ')
          ..write('authorName: $authorName, ')
          ..write('authorAvatar: $authorAvatar, ')
          ..write('mediaType: $mediaType, ')
          ..write('textContent: $textContent, ')
          ..write('bgColorHex: $bgColorHex, ')
          ..write('localMediaPath: $localMediaPath, ')
          ..write('audience: $audience, ')
          ..write('likedByMe: $likedByMe, ')
          ..write('createdAt: $createdAt, ')
          ..write('expiresAt: $expiresAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    authorUid,
    authorName,
    authorAvatar,
    mediaType,
    textContent,
    bgColorHex,
    localMediaPath,
    audience,
    likedByMe,
    createdAt,
    expiresAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalStory &&
          other.id == this.id &&
          other.authorUid == this.authorUid &&
          other.authorName == this.authorName &&
          other.authorAvatar == this.authorAvatar &&
          other.mediaType == this.mediaType &&
          other.textContent == this.textContent &&
          other.bgColorHex == this.bgColorHex &&
          other.localMediaPath == this.localMediaPath &&
          other.audience == this.audience &&
          other.likedByMe == this.likedByMe &&
          other.createdAt == this.createdAt &&
          other.expiresAt == this.expiresAt);
}

class LocalStoriesCompanion extends UpdateCompanion<LocalStory> {
  final Value<String> id;
  final Value<String> authorUid;
  final Value<String> authorName;
  final Value<String> authorAvatar;
  final Value<String> mediaType;
  final Value<String> textContent;
  final Value<String> bgColorHex;
  final Value<String?> localMediaPath;
  final Value<String> audience;
  final Value<bool> likedByMe;
  final Value<DateTime> createdAt;
  final Value<DateTime> expiresAt;
  final Value<int> rowid;
  const LocalStoriesCompanion({
    this.id = const Value.absent(),
    this.authorUid = const Value.absent(),
    this.authorName = const Value.absent(),
    this.authorAvatar = const Value.absent(),
    this.mediaType = const Value.absent(),
    this.textContent = const Value.absent(),
    this.bgColorHex = const Value.absent(),
    this.localMediaPath = const Value.absent(),
    this.audience = const Value.absent(),
    this.likedByMe = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.expiresAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalStoriesCompanion.insert({
    required String id,
    required String authorUid,
    required String authorName,
    required String authorAvatar,
    required String mediaType,
    this.textContent = const Value.absent(),
    this.bgColorHex = const Value.absent(),
    this.localMediaPath = const Value.absent(),
    this.audience = const Value.absent(),
    this.likedByMe = const Value.absent(),
    required DateTime createdAt,
    required DateTime expiresAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       authorUid = Value(authorUid),
       authorName = Value(authorName),
       authorAvatar = Value(authorAvatar),
       mediaType = Value(mediaType),
       createdAt = Value(createdAt),
       expiresAt = Value(expiresAt);
  static Insertable<LocalStory> custom({
    Expression<String>? id,
    Expression<String>? authorUid,
    Expression<String>? authorName,
    Expression<String>? authorAvatar,
    Expression<String>? mediaType,
    Expression<String>? textContent,
    Expression<String>? bgColorHex,
    Expression<String>? localMediaPath,
    Expression<String>? audience,
    Expression<bool>? likedByMe,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? expiresAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (authorUid != null) 'author_uid': authorUid,
      if (authorName != null) 'author_name': authorName,
      if (authorAvatar != null) 'author_avatar': authorAvatar,
      if (mediaType != null) 'media_type': mediaType,
      if (textContent != null) 'text_content': textContent,
      if (bgColorHex != null) 'bg_color_hex': bgColorHex,
      if (localMediaPath != null) 'local_media_path': localMediaPath,
      if (audience != null) 'audience': audience,
      if (likedByMe != null) 'liked_by_me': likedByMe,
      if (createdAt != null) 'created_at': createdAt,
      if (expiresAt != null) 'expires_at': expiresAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalStoriesCompanion copyWith({
    Value<String>? id,
    Value<String>? authorUid,
    Value<String>? authorName,
    Value<String>? authorAvatar,
    Value<String>? mediaType,
    Value<String>? textContent,
    Value<String>? bgColorHex,
    Value<String?>? localMediaPath,
    Value<String>? audience,
    Value<bool>? likedByMe,
    Value<DateTime>? createdAt,
    Value<DateTime>? expiresAt,
    Value<int>? rowid,
  }) {
    return LocalStoriesCompanion(
      id: id ?? this.id,
      authorUid: authorUid ?? this.authorUid,
      authorName: authorName ?? this.authorName,
      authorAvatar: authorAvatar ?? this.authorAvatar,
      mediaType: mediaType ?? this.mediaType,
      textContent: textContent ?? this.textContent,
      bgColorHex: bgColorHex ?? this.bgColorHex,
      localMediaPath: localMediaPath ?? this.localMediaPath,
      audience: audience ?? this.audience,
      likedByMe: likedByMe ?? this.likedByMe,
      createdAt: createdAt ?? this.createdAt,
      expiresAt: expiresAt ?? this.expiresAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (authorUid.present) {
      map['author_uid'] = Variable<String>(authorUid.value);
    }
    if (authorName.present) {
      map['author_name'] = Variable<String>(authorName.value);
    }
    if (authorAvatar.present) {
      map['author_avatar'] = Variable<String>(authorAvatar.value);
    }
    if (mediaType.present) {
      map['media_type'] = Variable<String>(mediaType.value);
    }
    if (textContent.present) {
      map['text_content'] = Variable<String>(textContent.value);
    }
    if (bgColorHex.present) {
      map['bg_color_hex'] = Variable<String>(bgColorHex.value);
    }
    if (localMediaPath.present) {
      map['local_media_path'] = Variable<String>(localMediaPath.value);
    }
    if (audience.present) {
      map['audience'] = Variable<String>(audience.value);
    }
    if (likedByMe.present) {
      map['liked_by_me'] = Variable<bool>(likedByMe.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (expiresAt.present) {
      map['expires_at'] = Variable<DateTime>(expiresAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalStoriesCompanion(')
          ..write('id: $id, ')
          ..write('authorUid: $authorUid, ')
          ..write('authorName: $authorName, ')
          ..write('authorAvatar: $authorAvatar, ')
          ..write('mediaType: $mediaType, ')
          ..write('textContent: $textContent, ')
          ..write('bgColorHex: $bgColorHex, ')
          ..write('localMediaPath: $localMediaPath, ')
          ..write('audience: $audience, ')
          ..write('likedByMe: $likedByMe, ')
          ..write('createdAt: $createdAt, ')
          ..write('expiresAt: $expiresAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalNotesTable extends LocalNotes
    with TableInfo<$LocalNotesTable, LocalNote> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalNotesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _authorUidMeta = const VerificationMeta(
    'authorUid',
  );
  @override
  late final GeneratedColumn<String> authorUid = GeneratedColumn<String>(
    'author_uid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorNameMeta = const VerificationMeta(
    'authorName',
  );
  @override
  late final GeneratedColumn<String> authorName = GeneratedColumn<String>(
    'author_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorAvatarMeta = const VerificationMeta(
    'authorAvatar',
  );
  @override
  late final GeneratedColumn<String> authorAvatar = GeneratedColumn<String>(
    'author_avatar',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _contentMeta = const VerificationMeta(
    'content',
  );
  @override
  late final GeneratedColumn<String> content = GeneratedColumn<String>(
    'content',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _moodEmojiMeta = const VerificationMeta(
    'moodEmoji',
  );
  @override
  late final GeneratedColumn<String> moodEmoji = GeneratedColumn<String>(
    'mood_emoji',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('✨'),
  );
  static const VerificationMeta _musicTitleMeta = const VerificationMeta(
    'musicTitle',
  );
  @override
  late final GeneratedColumn<String> musicTitle = GeneratedColumn<String>(
    'music_title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _musicUrlMeta = const VerificationMeta(
    'musicUrl',
  );
  @override
  late final GeneratedColumn<String> musicUrl = GeneratedColumn<String>(
    'music_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _cardColorHexMeta = const VerificationMeta(
    'cardColorHex',
  );
  @override
  late final GeneratedColumn<String> cardColorHex = GeneratedColumn<String>(
    'card_color_hex',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('#5B4BDB'),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    authorUid,
    authorName,
    authorAvatar,
    content,
    moodEmoji,
    musicTitle,
    musicUrl,
    cardColorHex,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_notes';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalNote> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('author_uid')) {
      context.handle(
        _authorUidMeta,
        authorUid.isAcceptableOrUnknown(data['author_uid']!, _authorUidMeta),
      );
    } else if (isInserting) {
      context.missing(_authorUidMeta);
    }
    if (data.containsKey('author_name')) {
      context.handle(
        _authorNameMeta,
        authorName.isAcceptableOrUnknown(data['author_name']!, _authorNameMeta),
      );
    } else if (isInserting) {
      context.missing(_authorNameMeta);
    }
    if (data.containsKey('author_avatar')) {
      context.handle(
        _authorAvatarMeta,
        authorAvatar.isAcceptableOrUnknown(
          data['author_avatar']!,
          _authorAvatarMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_authorAvatarMeta);
    }
    if (data.containsKey('content')) {
      context.handle(
        _contentMeta,
        content.isAcceptableOrUnknown(data['content']!, _contentMeta),
      );
    } else if (isInserting) {
      context.missing(_contentMeta);
    }
    if (data.containsKey('mood_emoji')) {
      context.handle(
        _moodEmojiMeta,
        moodEmoji.isAcceptableOrUnknown(data['mood_emoji']!, _moodEmojiMeta),
      );
    }
    if (data.containsKey('music_title')) {
      context.handle(
        _musicTitleMeta,
        musicTitle.isAcceptableOrUnknown(data['music_title']!, _musicTitleMeta),
      );
    }
    if (data.containsKey('music_url')) {
      context.handle(
        _musicUrlMeta,
        musicUrl.isAcceptableOrUnknown(data['music_url']!, _musicUrlMeta),
      );
    }
    if (data.containsKey('card_color_hex')) {
      context.handle(
        _cardColorHexMeta,
        cardColorHex.isAcceptableOrUnknown(
          data['card_color_hex']!,
          _cardColorHexMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {authorUid};
  @override
  LocalNote map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalNote(
      authorUid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_uid'],
      )!,
      authorName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_name'],
      )!,
      authorAvatar: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_avatar'],
      )!,
      content: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content'],
      )!,
      moodEmoji: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mood_emoji'],
      )!,
      musicTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}music_title'],
      )!,
      musicUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}music_url'],
      )!,
      cardColorHex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}card_color_hex'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $LocalNotesTable createAlias(String alias) {
    return $LocalNotesTable(attachedDatabase, alias);
  }
}

class LocalNote extends DataClass implements Insertable<LocalNote> {
  final String authorUid;
  final String authorName;
  final String authorAvatar;
  final String content;
  final String moodEmoji;
  final String musicTitle;
  final String musicUrl;
  final String cardColorHex;
  final DateTime updatedAt;
  const LocalNote({
    required this.authorUid,
    required this.authorName,
    required this.authorAvatar,
    required this.content,
    required this.moodEmoji,
    required this.musicTitle,
    required this.musicUrl,
    required this.cardColorHex,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['author_uid'] = Variable<String>(authorUid);
    map['author_name'] = Variable<String>(authorName);
    map['author_avatar'] = Variable<String>(authorAvatar);
    map['content'] = Variable<String>(content);
    map['mood_emoji'] = Variable<String>(moodEmoji);
    map['music_title'] = Variable<String>(musicTitle);
    map['music_url'] = Variable<String>(musicUrl);
    map['card_color_hex'] = Variable<String>(cardColorHex);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  LocalNotesCompanion toCompanion(bool nullToAbsent) {
    return LocalNotesCompanion(
      authorUid: Value(authorUid),
      authorName: Value(authorName),
      authorAvatar: Value(authorAvatar),
      content: Value(content),
      moodEmoji: Value(moodEmoji),
      musicTitle: Value(musicTitle),
      musicUrl: Value(musicUrl),
      cardColorHex: Value(cardColorHex),
      updatedAt: Value(updatedAt),
    );
  }

  factory LocalNote.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalNote(
      authorUid: serializer.fromJson<String>(json['authorUid']),
      authorName: serializer.fromJson<String>(json['authorName']),
      authorAvatar: serializer.fromJson<String>(json['authorAvatar']),
      content: serializer.fromJson<String>(json['content']),
      moodEmoji: serializer.fromJson<String>(json['moodEmoji']),
      musicTitle: serializer.fromJson<String>(json['musicTitle']),
      musicUrl: serializer.fromJson<String>(json['musicUrl']),
      cardColorHex: serializer.fromJson<String>(json['cardColorHex']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'authorUid': serializer.toJson<String>(authorUid),
      'authorName': serializer.toJson<String>(authorName),
      'authorAvatar': serializer.toJson<String>(authorAvatar),
      'content': serializer.toJson<String>(content),
      'moodEmoji': serializer.toJson<String>(moodEmoji),
      'musicTitle': serializer.toJson<String>(musicTitle),
      'musicUrl': serializer.toJson<String>(musicUrl),
      'cardColorHex': serializer.toJson<String>(cardColorHex),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  LocalNote copyWith({
    String? authorUid,
    String? authorName,
    String? authorAvatar,
    String? content,
    String? moodEmoji,
    String? musicTitle,
    String? musicUrl,
    String? cardColorHex,
    DateTime? updatedAt,
  }) => LocalNote(
    authorUid: authorUid ?? this.authorUid,
    authorName: authorName ?? this.authorName,
    authorAvatar: authorAvatar ?? this.authorAvatar,
    content: content ?? this.content,
    moodEmoji: moodEmoji ?? this.moodEmoji,
    musicTitle: musicTitle ?? this.musicTitle,
    musicUrl: musicUrl ?? this.musicUrl,
    cardColorHex: cardColorHex ?? this.cardColorHex,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  LocalNote copyWithCompanion(LocalNotesCompanion data) {
    return LocalNote(
      authorUid: data.authorUid.present ? data.authorUid.value : this.authorUid,
      authorName: data.authorName.present
          ? data.authorName.value
          : this.authorName,
      authorAvatar: data.authorAvatar.present
          ? data.authorAvatar.value
          : this.authorAvatar,
      content: data.content.present ? data.content.value : this.content,
      moodEmoji: data.moodEmoji.present ? data.moodEmoji.value : this.moodEmoji,
      musicTitle: data.musicTitle.present
          ? data.musicTitle.value
          : this.musicTitle,
      musicUrl: data.musicUrl.present ? data.musicUrl.value : this.musicUrl,
      cardColorHex: data.cardColorHex.present
          ? data.cardColorHex.value
          : this.cardColorHex,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalNote(')
          ..write('authorUid: $authorUid, ')
          ..write('authorName: $authorName, ')
          ..write('authorAvatar: $authorAvatar, ')
          ..write('content: $content, ')
          ..write('moodEmoji: $moodEmoji, ')
          ..write('musicTitle: $musicTitle, ')
          ..write('musicUrl: $musicUrl, ')
          ..write('cardColorHex: $cardColorHex, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    authorUid,
    authorName,
    authorAvatar,
    content,
    moodEmoji,
    musicTitle,
    musicUrl,
    cardColorHex,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalNote &&
          other.authorUid == this.authorUid &&
          other.authorName == this.authorName &&
          other.authorAvatar == this.authorAvatar &&
          other.content == this.content &&
          other.moodEmoji == this.moodEmoji &&
          other.musicTitle == this.musicTitle &&
          other.musicUrl == this.musicUrl &&
          other.cardColorHex == this.cardColorHex &&
          other.updatedAt == this.updatedAt);
}

class LocalNotesCompanion extends UpdateCompanion<LocalNote> {
  final Value<String> authorUid;
  final Value<String> authorName;
  final Value<String> authorAvatar;
  final Value<String> content;
  final Value<String> moodEmoji;
  final Value<String> musicTitle;
  final Value<String> musicUrl;
  final Value<String> cardColorHex;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const LocalNotesCompanion({
    this.authorUid = const Value.absent(),
    this.authorName = const Value.absent(),
    this.authorAvatar = const Value.absent(),
    this.content = const Value.absent(),
    this.moodEmoji = const Value.absent(),
    this.musicTitle = const Value.absent(),
    this.musicUrl = const Value.absent(),
    this.cardColorHex = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalNotesCompanion.insert({
    required String authorUid,
    required String authorName,
    required String authorAvatar,
    required String content,
    this.moodEmoji = const Value.absent(),
    this.musicTitle = const Value.absent(),
    this.musicUrl = const Value.absent(),
    this.cardColorHex = const Value.absent(),
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : authorUid = Value(authorUid),
       authorName = Value(authorName),
       authorAvatar = Value(authorAvatar),
       content = Value(content),
       updatedAt = Value(updatedAt);
  static Insertable<LocalNote> custom({
    Expression<String>? authorUid,
    Expression<String>? authorName,
    Expression<String>? authorAvatar,
    Expression<String>? content,
    Expression<String>? moodEmoji,
    Expression<String>? musicTitle,
    Expression<String>? musicUrl,
    Expression<String>? cardColorHex,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (authorUid != null) 'author_uid': authorUid,
      if (authorName != null) 'author_name': authorName,
      if (authorAvatar != null) 'author_avatar': authorAvatar,
      if (content != null) 'content': content,
      if (moodEmoji != null) 'mood_emoji': moodEmoji,
      if (musicTitle != null) 'music_title': musicTitle,
      if (musicUrl != null) 'music_url': musicUrl,
      if (cardColorHex != null) 'card_color_hex': cardColorHex,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalNotesCompanion copyWith({
    Value<String>? authorUid,
    Value<String>? authorName,
    Value<String>? authorAvatar,
    Value<String>? content,
    Value<String>? moodEmoji,
    Value<String>? musicTitle,
    Value<String>? musicUrl,
    Value<String>? cardColorHex,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return LocalNotesCompanion(
      authorUid: authorUid ?? this.authorUid,
      authorName: authorName ?? this.authorName,
      authorAvatar: authorAvatar ?? this.authorAvatar,
      content: content ?? this.content,
      moodEmoji: moodEmoji ?? this.moodEmoji,
      musicTitle: musicTitle ?? this.musicTitle,
      musicUrl: musicUrl ?? this.musicUrl,
      cardColorHex: cardColorHex ?? this.cardColorHex,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (authorUid.present) {
      map['author_uid'] = Variable<String>(authorUid.value);
    }
    if (authorName.present) {
      map['author_name'] = Variable<String>(authorName.value);
    }
    if (authorAvatar.present) {
      map['author_avatar'] = Variable<String>(authorAvatar.value);
    }
    if (content.present) {
      map['content'] = Variable<String>(content.value);
    }
    if (moodEmoji.present) {
      map['mood_emoji'] = Variable<String>(moodEmoji.value);
    }
    if (musicTitle.present) {
      map['music_title'] = Variable<String>(musicTitle.value);
    }
    if (musicUrl.present) {
      map['music_url'] = Variable<String>(musicUrl.value);
    }
    if (cardColorHex.present) {
      map['card_color_hex'] = Variable<String>(cardColorHex.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalNotesCompanion(')
          ..write('authorUid: $authorUid, ')
          ..write('authorName: $authorName, ')
          ..write('authorAvatar: $authorAvatar, ')
          ..write('content: $content, ')
          ..write('moodEmoji: $moodEmoji, ')
          ..write('musicTitle: $musicTitle, ')
          ..write('musicUrl: $musicUrl, ')
          ..write('cardColorHex: $cardColorHex, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CustomStickersTable extends CustomStickers
    with TableInfo<$CustomStickersTable, CustomSticker> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CustomStickersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ownerUidMeta = const VerificationMeta(
    'ownerUid',
  );
  @override
  late final GeneratedColumn<String> ownerUid = GeneratedColumn<String>(
    'owner_uid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _filePathMeta = const VerificationMeta(
    'filePath',
  );
  @override
  late final GeneratedColumn<String> filePath = GeneratedColumn<String>(
    'file_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _emojiTagMeta = const VerificationMeta(
    'emojiTag',
  );
  @override
  late final GeneratedColumn<String> emojiTag = GeneratedColumn<String>(
    'emoji_tag',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('😀'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    ownerUid,
    filePath,
    emojiTag,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'custom_stickers';
  @override
  VerificationContext validateIntegrity(
    Insertable<CustomSticker> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('owner_uid')) {
      context.handle(
        _ownerUidMeta,
        ownerUid.isAcceptableOrUnknown(data['owner_uid']!, _ownerUidMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerUidMeta);
    }
    if (data.containsKey('file_path')) {
      context.handle(
        _filePathMeta,
        filePath.isAcceptableOrUnknown(data['file_path']!, _filePathMeta),
      );
    } else if (isInserting) {
      context.missing(_filePathMeta);
    }
    if (data.containsKey('emoji_tag')) {
      context.handle(
        _emojiTagMeta,
        emojiTag.isAcceptableOrUnknown(data['emoji_tag']!, _emojiTagMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CustomSticker map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CustomSticker(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      ownerUid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_uid'],
      )!,
      filePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_path'],
      )!,
      emojiTag: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}emoji_tag'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $CustomStickersTable createAlias(String alias) {
    return $CustomStickersTable(attachedDatabase, alias);
  }
}

class CustomSticker extends DataClass implements Insertable<CustomSticker> {
  final String id;
  final String ownerUid;
  final String filePath;
  final String emojiTag;
  final DateTime createdAt;
  const CustomSticker({
    required this.id,
    required this.ownerUid,
    required this.filePath,
    required this.emojiTag,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['owner_uid'] = Variable<String>(ownerUid);
    map['file_path'] = Variable<String>(filePath);
    map['emoji_tag'] = Variable<String>(emojiTag);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  CustomStickersCompanion toCompanion(bool nullToAbsent) {
    return CustomStickersCompanion(
      id: Value(id),
      ownerUid: Value(ownerUid),
      filePath: Value(filePath),
      emojiTag: Value(emojiTag),
      createdAt: Value(createdAt),
    );
  }

  factory CustomSticker.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CustomSticker(
      id: serializer.fromJson<String>(json['id']),
      ownerUid: serializer.fromJson<String>(json['ownerUid']),
      filePath: serializer.fromJson<String>(json['filePath']),
      emojiTag: serializer.fromJson<String>(json['emojiTag']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'ownerUid': serializer.toJson<String>(ownerUid),
      'filePath': serializer.toJson<String>(filePath),
      'emojiTag': serializer.toJson<String>(emojiTag),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  CustomSticker copyWith({
    String? id,
    String? ownerUid,
    String? filePath,
    String? emojiTag,
    DateTime? createdAt,
  }) => CustomSticker(
    id: id ?? this.id,
    ownerUid: ownerUid ?? this.ownerUid,
    filePath: filePath ?? this.filePath,
    emojiTag: emojiTag ?? this.emojiTag,
    createdAt: createdAt ?? this.createdAt,
  );
  CustomSticker copyWithCompanion(CustomStickersCompanion data) {
    return CustomSticker(
      id: data.id.present ? data.id.value : this.id,
      ownerUid: data.ownerUid.present ? data.ownerUid.value : this.ownerUid,
      filePath: data.filePath.present ? data.filePath.value : this.filePath,
      emojiTag: data.emojiTag.present ? data.emojiTag.value : this.emojiTag,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CustomSticker(')
          ..write('id: $id, ')
          ..write('ownerUid: $ownerUid, ')
          ..write('filePath: $filePath, ')
          ..write('emojiTag: $emojiTag, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, ownerUid, filePath, emojiTag, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CustomSticker &&
          other.id == this.id &&
          other.ownerUid == this.ownerUid &&
          other.filePath == this.filePath &&
          other.emojiTag == this.emojiTag &&
          other.createdAt == this.createdAt);
}

class CustomStickersCompanion extends UpdateCompanion<CustomSticker> {
  final Value<String> id;
  final Value<String> ownerUid;
  final Value<String> filePath;
  final Value<String> emojiTag;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const CustomStickersCompanion({
    this.id = const Value.absent(),
    this.ownerUid = const Value.absent(),
    this.filePath = const Value.absent(),
    this.emojiTag = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CustomStickersCompanion.insert({
    required String id,
    required String ownerUid,
    required String filePath,
    this.emojiTag = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       ownerUid = Value(ownerUid),
       filePath = Value(filePath);
  static Insertable<CustomSticker> custom({
    Expression<String>? id,
    Expression<String>? ownerUid,
    Expression<String>? filePath,
    Expression<String>? emojiTag,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (ownerUid != null) 'owner_uid': ownerUid,
      if (filePath != null) 'file_path': filePath,
      if (emojiTag != null) 'emoji_tag': emojiTag,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CustomStickersCompanion copyWith({
    Value<String>? id,
    Value<String>? ownerUid,
    Value<String>? filePath,
    Value<String>? emojiTag,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return CustomStickersCompanion(
      id: id ?? this.id,
      ownerUid: ownerUid ?? this.ownerUid,
      filePath: filePath ?? this.filePath,
      emojiTag: emojiTag ?? this.emojiTag,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (ownerUid.present) {
      map['owner_uid'] = Variable<String>(ownerUid.value);
    }
    if (filePath.present) {
      map['file_path'] = Variable<String>(filePath.value);
    }
    if (emojiTag.present) {
      map['emoji_tag'] = Variable<String>(emojiTag.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CustomStickersCompanion(')
          ..write('id: $id, ')
          ..write('ownerUid: $ownerUid, ')
          ..write('filePath: $filePath, ')
          ..write('emojiTag: $emojiTag, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AppSettingsTable extends AppSettings
    with TableInfo<$AppSettingsTable, AppSetting> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AppSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'app_settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<AppSetting> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  AppSetting map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AppSetting(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $AppSettingsTable createAlias(String alias) {
    return $AppSettingsTable(attachedDatabase, alias);
  }
}

class AppSetting extends DataClass implements Insertable<AppSetting> {
  final String key;
  final String value;
  const AppSetting({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  AppSettingsCompanion toCompanion(bool nullToAbsent) {
    return AppSettingsCompanion(key: Value(key), value: Value(value));
  }

  factory AppSetting.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AppSetting(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  AppSetting copyWith({String? key, String? value}) =>
      AppSetting(key: key ?? this.key, value: value ?? this.value);
  AppSetting copyWithCompanion(AppSettingsCompanion data) {
    return AppSetting(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AppSetting(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AppSetting &&
          other.key == this.key &&
          other.value == this.value);
}

class AppSettingsCompanion extends UpdateCompanion<AppSetting> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const AppSettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AppSettingsCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<AppSetting> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AppSettingsCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return AppSettingsCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AppSettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $LocalAccountsTable localAccounts = $LocalAccountsTable(this);
  late final $ContactsTable contacts = $ContactsTable(this);
  late final $ConversationsTable conversations = $ConversationsTable(this);
  late final $MessagesTable messages = $MessagesTable(this);
  late final $ScheduledMessagesTable scheduledMessages =
      $ScheduledMessagesTable(this);
  late final $LocalStoriesTable localStories = $LocalStoriesTable(this);
  late final $LocalNotesTable localNotes = $LocalNotesTable(this);
  late final $CustomStickersTable customStickers = $CustomStickersTable(this);
  late final $AppSettingsTable appSettings = $AppSettingsTable(this);
  late final AccountsDao accountsDao = AccountsDao(this as AppDatabase);
  late final ContactsDao contactsDao = ContactsDao(this as AppDatabase);
  late final ChatsDao chatsDao = ChatsDao(this as AppDatabase);
  late final MessagesDao messagesDao = MessagesDao(this as AppDatabase);
  late final SocialDao socialDao = SocialDao(this as AppDatabase);
  late final SettingsDao settingsDao = SettingsDao(this as AppDatabase);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    localAccounts,
    contacts,
    conversations,
    messages,
    scheduledMessages,
    localStories,
    localNotes,
    customStickers,
    appSettings,
  ];
}

typedef $$LocalAccountsTableCreateCompanionBuilder =
    LocalAccountsCompanion Function({
      required String uid,
      required String email,
      required String username,
      required String displayName,
      Value<String> avatar,
      required String publicKey,
      Value<bool> isActive,
      Value<DateTime> lastUsedAt,
      Value<int> rowid,
    });
typedef $$LocalAccountsTableUpdateCompanionBuilder =
    LocalAccountsCompanion Function({
      Value<String> uid,
      Value<String> email,
      Value<String> username,
      Value<String> displayName,
      Value<String> avatar,
      Value<String> publicKey,
      Value<bool> isActive,
      Value<DateTime> lastUsedAt,
      Value<int> rowid,
    });

class $$LocalAccountsTableFilterComposer
    extends Composer<_$AppDatabase, $LocalAccountsTable> {
  $$LocalAccountsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get uid => $composableBuilder(
    column: $table.uid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get email => $composableBuilder(
    column: $table.email,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get username => $composableBuilder(
    column: $table.username,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get avatar => $composableBuilder(
    column: $table.avatar,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get publicKey => $composableBuilder(
    column: $table.publicKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isActive => $composableBuilder(
    column: $table.isActive,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastUsedAt => $composableBuilder(
    column: $table.lastUsedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalAccountsTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalAccountsTable> {
  $$LocalAccountsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get uid => $composableBuilder(
    column: $table.uid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get email => $composableBuilder(
    column: $table.email,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get username => $composableBuilder(
    column: $table.username,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get avatar => $composableBuilder(
    column: $table.avatar,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get publicKey => $composableBuilder(
    column: $table.publicKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isActive => $composableBuilder(
    column: $table.isActive,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastUsedAt => $composableBuilder(
    column: $table.lastUsedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalAccountsTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalAccountsTable> {
  $$LocalAccountsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get uid =>
      $composableBuilder(column: $table.uid, builder: (column) => column);

  GeneratedColumn<String> get email =>
      $composableBuilder(column: $table.email, builder: (column) => column);

  GeneratedColumn<String> get username =>
      $composableBuilder(column: $table.username, builder: (column) => column);

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get avatar =>
      $composableBuilder(column: $table.avatar, builder: (column) => column);

  GeneratedColumn<String> get publicKey =>
      $composableBuilder(column: $table.publicKey, builder: (column) => column);

  GeneratedColumn<bool> get isActive =>
      $composableBuilder(column: $table.isActive, builder: (column) => column);

  GeneratedColumn<DateTime> get lastUsedAt => $composableBuilder(
    column: $table.lastUsedAt,
    builder: (column) => column,
  );
}

class $$LocalAccountsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalAccountsTable,
          LocalAccount,
          $$LocalAccountsTableFilterComposer,
          $$LocalAccountsTableOrderingComposer,
          $$LocalAccountsTableAnnotationComposer,
          $$LocalAccountsTableCreateCompanionBuilder,
          $$LocalAccountsTableUpdateCompanionBuilder,
          (
            LocalAccount,
            BaseReferences<_$AppDatabase, $LocalAccountsTable, LocalAccount>,
          ),
          LocalAccount,
          PrefetchHooks Function()
        > {
  $$LocalAccountsTableTableManager(_$AppDatabase db, $LocalAccountsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalAccountsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalAccountsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalAccountsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> uid = const Value.absent(),
                Value<String> email = const Value.absent(),
                Value<String> username = const Value.absent(),
                Value<String> displayName = const Value.absent(),
                Value<String> avatar = const Value.absent(),
                Value<String> publicKey = const Value.absent(),
                Value<bool> isActive = const Value.absent(),
                Value<DateTime> lastUsedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalAccountsCompanion(
                uid: uid,
                email: email,
                username: username,
                displayName: displayName,
                avatar: avatar,
                publicKey: publicKey,
                isActive: isActive,
                lastUsedAt: lastUsedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String uid,
                required String email,
                required String username,
                required String displayName,
                Value<String> avatar = const Value.absent(),
                required String publicKey,
                Value<bool> isActive = const Value.absent(),
                Value<DateTime> lastUsedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalAccountsCompanion.insert(
                uid: uid,
                email: email,
                username: username,
                displayName: displayName,
                avatar: avatar,
                publicKey: publicKey,
                isActive: isActive,
                lastUsedAt: lastUsedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalAccountsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalAccountsTable,
      LocalAccount,
      $$LocalAccountsTableFilterComposer,
      $$LocalAccountsTableOrderingComposer,
      $$LocalAccountsTableAnnotationComposer,
      $$LocalAccountsTableCreateCompanionBuilder,
      $$LocalAccountsTableUpdateCompanionBuilder,
      (
        LocalAccount,
        BaseReferences<_$AppDatabase, $LocalAccountsTable, LocalAccount>,
      ),
      LocalAccount,
      PrefetchHooks Function()
    >;
typedef $$ContactsTableCreateCompanionBuilder =
    ContactsCompanion Function({
      required String ownerUid,
      required String peerUid,
      required String username,
      required String displayName,
      Value<String?> privateNickname,
      Value<String> avatar,
      Value<String> mood,
      Value<String> bio,
      required String identityKey,
      Value<String> profileJson,
      Value<bool> isCloseFriend,
      Value<bool> isBlocked,
      Value<int> streakCount,
      Value<String?> lastStreakDay,
      Value<DateTime> cachedAt,
      Value<int> rowid,
    });
typedef $$ContactsTableUpdateCompanionBuilder =
    ContactsCompanion Function({
      Value<String> ownerUid,
      Value<String> peerUid,
      Value<String> username,
      Value<String> displayName,
      Value<String?> privateNickname,
      Value<String> avatar,
      Value<String> mood,
      Value<String> bio,
      Value<String> identityKey,
      Value<String> profileJson,
      Value<bool> isCloseFriend,
      Value<bool> isBlocked,
      Value<int> streakCount,
      Value<String?> lastStreakDay,
      Value<DateTime> cachedAt,
      Value<int> rowid,
    });

class $$ContactsTableFilterComposer
    extends Composer<_$AppDatabase, $ContactsTable> {
  $$ContactsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerUid => $composableBuilder(
    column: $table.ownerUid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get peerUid => $composableBuilder(
    column: $table.peerUid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get username => $composableBuilder(
    column: $table.username,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get privateNickname => $composableBuilder(
    column: $table.privateNickname,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get avatar => $composableBuilder(
    column: $table.avatar,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mood => $composableBuilder(
    column: $table.mood,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bio => $composableBuilder(
    column: $table.bio,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get identityKey => $composableBuilder(
    column: $table.identityKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get profileJson => $composableBuilder(
    column: $table.profileJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isCloseFriend => $composableBuilder(
    column: $table.isCloseFriend,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isBlocked => $composableBuilder(
    column: $table.isBlocked,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get streakCount => $composableBuilder(
    column: $table.streakCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastStreakDay => $composableBuilder(
    column: $table.lastStreakDay,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get cachedAt => $composableBuilder(
    column: $table.cachedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ContactsTableOrderingComposer
    extends Composer<_$AppDatabase, $ContactsTable> {
  $$ContactsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerUid => $composableBuilder(
    column: $table.ownerUid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get peerUid => $composableBuilder(
    column: $table.peerUid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get username => $composableBuilder(
    column: $table.username,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get privateNickname => $composableBuilder(
    column: $table.privateNickname,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get avatar => $composableBuilder(
    column: $table.avatar,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mood => $composableBuilder(
    column: $table.mood,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bio => $composableBuilder(
    column: $table.bio,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get identityKey => $composableBuilder(
    column: $table.identityKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get profileJson => $composableBuilder(
    column: $table.profileJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isCloseFriend => $composableBuilder(
    column: $table.isCloseFriend,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isBlocked => $composableBuilder(
    column: $table.isBlocked,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get streakCount => $composableBuilder(
    column: $table.streakCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastStreakDay => $composableBuilder(
    column: $table.lastStreakDay,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get cachedAt => $composableBuilder(
    column: $table.cachedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ContactsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ContactsTable> {
  $$ContactsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerUid =>
      $composableBuilder(column: $table.ownerUid, builder: (column) => column);

  GeneratedColumn<String> get peerUid =>
      $composableBuilder(column: $table.peerUid, builder: (column) => column);

  GeneratedColumn<String> get username =>
      $composableBuilder(column: $table.username, builder: (column) => column);

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get privateNickname => $composableBuilder(
    column: $table.privateNickname,
    builder: (column) => column,
  );

  GeneratedColumn<String> get avatar =>
      $composableBuilder(column: $table.avatar, builder: (column) => column);

  GeneratedColumn<String> get mood =>
      $composableBuilder(column: $table.mood, builder: (column) => column);

  GeneratedColumn<String> get bio =>
      $composableBuilder(column: $table.bio, builder: (column) => column);

  GeneratedColumn<String> get identityKey => $composableBuilder(
    column: $table.identityKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get profileJson => $composableBuilder(
    column: $table.profileJson,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isCloseFriend => $composableBuilder(
    column: $table.isCloseFriend,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isBlocked =>
      $composableBuilder(column: $table.isBlocked, builder: (column) => column);

  GeneratedColumn<int> get streakCount => $composableBuilder(
    column: $table.streakCount,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastStreakDay => $composableBuilder(
    column: $table.lastStreakDay,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get cachedAt =>
      $composableBuilder(column: $table.cachedAt, builder: (column) => column);
}

class $$ContactsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ContactsTable,
          Contact,
          $$ContactsTableFilterComposer,
          $$ContactsTableOrderingComposer,
          $$ContactsTableAnnotationComposer,
          $$ContactsTableCreateCompanionBuilder,
          $$ContactsTableUpdateCompanionBuilder,
          (Contact, BaseReferences<_$AppDatabase, $ContactsTable, Contact>),
          Contact,
          PrefetchHooks Function()
        > {
  $$ContactsTableTableManager(_$AppDatabase db, $ContactsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ContactsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ContactsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ContactsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerUid = const Value.absent(),
                Value<String> peerUid = const Value.absent(),
                Value<String> username = const Value.absent(),
                Value<String> displayName = const Value.absent(),
                Value<String?> privateNickname = const Value.absent(),
                Value<String> avatar = const Value.absent(),
                Value<String> mood = const Value.absent(),
                Value<String> bio = const Value.absent(),
                Value<String> identityKey = const Value.absent(),
                Value<String> profileJson = const Value.absent(),
                Value<bool> isCloseFriend = const Value.absent(),
                Value<bool> isBlocked = const Value.absent(),
                Value<int> streakCount = const Value.absent(),
                Value<String?> lastStreakDay = const Value.absent(),
                Value<DateTime> cachedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ContactsCompanion(
                ownerUid: ownerUid,
                peerUid: peerUid,
                username: username,
                displayName: displayName,
                privateNickname: privateNickname,
                avatar: avatar,
                mood: mood,
                bio: bio,
                identityKey: identityKey,
                profileJson: profileJson,
                isCloseFriend: isCloseFriend,
                isBlocked: isBlocked,
                streakCount: streakCount,
                lastStreakDay: lastStreakDay,
                cachedAt: cachedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerUid,
                required String peerUid,
                required String username,
                required String displayName,
                Value<String?> privateNickname = const Value.absent(),
                Value<String> avatar = const Value.absent(),
                Value<String> mood = const Value.absent(),
                Value<String> bio = const Value.absent(),
                required String identityKey,
                Value<String> profileJson = const Value.absent(),
                Value<bool> isCloseFriend = const Value.absent(),
                Value<bool> isBlocked = const Value.absent(),
                Value<int> streakCount = const Value.absent(),
                Value<String?> lastStreakDay = const Value.absent(),
                Value<DateTime> cachedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ContactsCompanion.insert(
                ownerUid: ownerUid,
                peerUid: peerUid,
                username: username,
                displayName: displayName,
                privateNickname: privateNickname,
                avatar: avatar,
                mood: mood,
                bio: bio,
                identityKey: identityKey,
                profileJson: profileJson,
                isCloseFriend: isCloseFriend,
                isBlocked: isBlocked,
                streakCount: streakCount,
                lastStreakDay: lastStreakDay,
                cachedAt: cachedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ContactsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ContactsTable,
      Contact,
      $$ContactsTableFilterComposer,
      $$ContactsTableOrderingComposer,
      $$ContactsTableAnnotationComposer,
      $$ContactsTableCreateCompanionBuilder,
      $$ContactsTableUpdateCompanionBuilder,
      (Contact, BaseReferences<_$AppDatabase, $ContactsTable, Contact>),
      Contact,
      PrefetchHooks Function()
    >;
typedef $$ConversationsTableCreateCompanionBuilder =
    ConversationsCompanion Function({
      required String id,
      required String ownerUid,
      Value<String> kind,
      required String title,
      Value<String> avatar,
      Value<String> lastMessagePreview,
      Value<DateTime?> lastMessageAt,
      Value<int> unreadCount,
      Value<bool> isPinned,
      Value<bool> isLocked,
      Value<bool> isMuted,
      Value<DateTime?> mutedUntil,
      Value<String?> pinnedMessageId,
      Value<String> metadataJson,
      Value<int> rowid,
    });
typedef $$ConversationsTableUpdateCompanionBuilder =
    ConversationsCompanion Function({
      Value<String> id,
      Value<String> ownerUid,
      Value<String> kind,
      Value<String> title,
      Value<String> avatar,
      Value<String> lastMessagePreview,
      Value<DateTime?> lastMessageAt,
      Value<int> unreadCount,
      Value<bool> isPinned,
      Value<bool> isLocked,
      Value<bool> isMuted,
      Value<DateTime?> mutedUntil,
      Value<String?> pinnedMessageId,
      Value<String> metadataJson,
      Value<int> rowid,
    });

class $$ConversationsTableFilterComposer
    extends Composer<_$AppDatabase, $ConversationsTable> {
  $$ConversationsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerUid => $composableBuilder(
    column: $table.ownerUid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get avatar => $composableBuilder(
    column: $table.avatar,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastMessagePreview => $composableBuilder(
    column: $table.lastMessagePreview,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastMessageAt => $composableBuilder(
    column: $table.lastMessageAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get unreadCount => $composableBuilder(
    column: $table.unreadCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isPinned => $composableBuilder(
    column: $table.isPinned,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isLocked => $composableBuilder(
    column: $table.isLocked,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isMuted => $composableBuilder(
    column: $table.isMuted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get mutedUntil => $composableBuilder(
    column: $table.mutedUntil,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pinnedMessageId => $composableBuilder(
    column: $table.pinnedMessageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ConversationsTableOrderingComposer
    extends Composer<_$AppDatabase, $ConversationsTable> {
  $$ConversationsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerUid => $composableBuilder(
    column: $table.ownerUid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get avatar => $composableBuilder(
    column: $table.avatar,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastMessagePreview => $composableBuilder(
    column: $table.lastMessagePreview,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastMessageAt => $composableBuilder(
    column: $table.lastMessageAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get unreadCount => $composableBuilder(
    column: $table.unreadCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isPinned => $composableBuilder(
    column: $table.isPinned,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isLocked => $composableBuilder(
    column: $table.isLocked,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isMuted => $composableBuilder(
    column: $table.isMuted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get mutedUntil => $composableBuilder(
    column: $table.mutedUntil,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pinnedMessageId => $composableBuilder(
    column: $table.pinnedMessageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ConversationsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ConversationsTable> {
  $$ConversationsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get ownerUid =>
      $composableBuilder(column: $table.ownerUid, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get avatar =>
      $composableBuilder(column: $table.avatar, builder: (column) => column);

  GeneratedColumn<String> get lastMessagePreview => $composableBuilder(
    column: $table.lastMessagePreview,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastMessageAt => $composableBuilder(
    column: $table.lastMessageAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get unreadCount => $composableBuilder(
    column: $table.unreadCount,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isPinned =>
      $composableBuilder(column: $table.isPinned, builder: (column) => column);

  GeneratedColumn<bool> get isLocked =>
      $composableBuilder(column: $table.isLocked, builder: (column) => column);

  GeneratedColumn<bool> get isMuted =>
      $composableBuilder(column: $table.isMuted, builder: (column) => column);

  GeneratedColumn<DateTime> get mutedUntil => $composableBuilder(
    column: $table.mutedUntil,
    builder: (column) => column,
  );

  GeneratedColumn<String> get pinnedMessageId => $composableBuilder(
    column: $table.pinnedMessageId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => column,
  );
}

class $$ConversationsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ConversationsTable,
          Conversation,
          $$ConversationsTableFilterComposer,
          $$ConversationsTableOrderingComposer,
          $$ConversationsTableAnnotationComposer,
          $$ConversationsTableCreateCompanionBuilder,
          $$ConversationsTableUpdateCompanionBuilder,
          (
            Conversation,
            BaseReferences<_$AppDatabase, $ConversationsTable, Conversation>,
          ),
          Conversation,
          PrefetchHooks Function()
        > {
  $$ConversationsTableTableManager(_$AppDatabase db, $ConversationsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ConversationsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ConversationsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ConversationsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> ownerUid = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> avatar = const Value.absent(),
                Value<String> lastMessagePreview = const Value.absent(),
                Value<DateTime?> lastMessageAt = const Value.absent(),
                Value<int> unreadCount = const Value.absent(),
                Value<bool> isPinned = const Value.absent(),
                Value<bool> isLocked = const Value.absent(),
                Value<bool> isMuted = const Value.absent(),
                Value<DateTime?> mutedUntil = const Value.absent(),
                Value<String?> pinnedMessageId = const Value.absent(),
                Value<String> metadataJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ConversationsCompanion(
                id: id,
                ownerUid: ownerUid,
                kind: kind,
                title: title,
                avatar: avatar,
                lastMessagePreview: lastMessagePreview,
                lastMessageAt: lastMessageAt,
                unreadCount: unreadCount,
                isPinned: isPinned,
                isLocked: isLocked,
                isMuted: isMuted,
                mutedUntil: mutedUntil,
                pinnedMessageId: pinnedMessageId,
                metadataJson: metadataJson,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String ownerUid,
                Value<String> kind = const Value.absent(),
                required String title,
                Value<String> avatar = const Value.absent(),
                Value<String> lastMessagePreview = const Value.absent(),
                Value<DateTime?> lastMessageAt = const Value.absent(),
                Value<int> unreadCount = const Value.absent(),
                Value<bool> isPinned = const Value.absent(),
                Value<bool> isLocked = const Value.absent(),
                Value<bool> isMuted = const Value.absent(),
                Value<DateTime?> mutedUntil = const Value.absent(),
                Value<String?> pinnedMessageId = const Value.absent(),
                Value<String> metadataJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ConversationsCompanion.insert(
                id: id,
                ownerUid: ownerUid,
                kind: kind,
                title: title,
                avatar: avatar,
                lastMessagePreview: lastMessagePreview,
                lastMessageAt: lastMessageAt,
                unreadCount: unreadCount,
                isPinned: isPinned,
                isLocked: isLocked,
                isMuted: isMuted,
                mutedUntil: mutedUntil,
                pinnedMessageId: pinnedMessageId,
                metadataJson: metadataJson,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ConversationsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ConversationsTable,
      Conversation,
      $$ConversationsTableFilterComposer,
      $$ConversationsTableOrderingComposer,
      $$ConversationsTableAnnotationComposer,
      $$ConversationsTableCreateCompanionBuilder,
      $$ConversationsTableUpdateCompanionBuilder,
      (
        Conversation,
        BaseReferences<_$AppDatabase, $ConversationsTable, Conversation>,
      ),
      Conversation,
      PrefetchHooks Function()
    >;
typedef $$MessagesTableCreateCompanionBuilder =
    MessagesCompanion Function({
      required String id,
      required String ownerUid,
      required String conversationId,
      required String senderUid,
      Value<String> senderName,
      Value<String> type,
      required String body,
      Value<String?> localFilePath,
      Value<String?> fileName,
      Value<int?> fileSizeBytes,
      Value<int?> durationMs,
      Value<String> metadataJson,
      Value<String?> replyToId,
      Value<String> mentionsJson,
      Value<bool> isStarred,
      Value<bool> isPinned,
      Value<int> maxViews,
      Value<int> viewCount,
      Value<String> deliveryStatus,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$MessagesTableUpdateCompanionBuilder =
    MessagesCompanion Function({
      Value<String> id,
      Value<String> ownerUid,
      Value<String> conversationId,
      Value<String> senderUid,
      Value<String> senderName,
      Value<String> type,
      Value<String> body,
      Value<String?> localFilePath,
      Value<String?> fileName,
      Value<int?> fileSizeBytes,
      Value<int?> durationMs,
      Value<String> metadataJson,
      Value<String?> replyToId,
      Value<String> mentionsJson,
      Value<bool> isStarred,
      Value<bool> isPinned,
      Value<int> maxViews,
      Value<int> viewCount,
      Value<String> deliveryStatus,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$MessagesTableFilterComposer
    extends Composer<_$AppDatabase, $MessagesTable> {
  $$MessagesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerUid => $composableBuilder(
    column: $table.ownerUid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get senderUid => $composableBuilder(
    column: $table.senderUid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get senderName => $composableBuilder(
    column: $table.senderName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localFilePath => $composableBuilder(
    column: $table.localFilePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fileSizeBytes => $composableBuilder(
    column: $table.fileSizeBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get replyToId => $composableBuilder(
    column: $table.replyToId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mentionsJson => $composableBuilder(
    column: $table.mentionsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isStarred => $composableBuilder(
    column: $table.isStarred,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isPinned => $composableBuilder(
    column: $table.isPinned,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get maxViews => $composableBuilder(
    column: $table.maxViews,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get viewCount => $composableBuilder(
    column: $table.viewCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deliveryStatus => $composableBuilder(
    column: $table.deliveryStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MessagesTableOrderingComposer
    extends Composer<_$AppDatabase, $MessagesTable> {
  $$MessagesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerUid => $composableBuilder(
    column: $table.ownerUid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get senderUid => $composableBuilder(
    column: $table.senderUid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get senderName => $composableBuilder(
    column: $table.senderName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localFilePath => $composableBuilder(
    column: $table.localFilePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fileSizeBytes => $composableBuilder(
    column: $table.fileSizeBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get replyToId => $composableBuilder(
    column: $table.replyToId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mentionsJson => $composableBuilder(
    column: $table.mentionsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isStarred => $composableBuilder(
    column: $table.isStarred,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isPinned => $composableBuilder(
    column: $table.isPinned,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get maxViews => $composableBuilder(
    column: $table.maxViews,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get viewCount => $composableBuilder(
    column: $table.viewCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deliveryStatus => $composableBuilder(
    column: $table.deliveryStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MessagesTableAnnotationComposer
    extends Composer<_$AppDatabase, $MessagesTable> {
  $$MessagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get ownerUid =>
      $composableBuilder(column: $table.ownerUid, builder: (column) => column);

  GeneratedColumn<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get senderUid =>
      $composableBuilder(column: $table.senderUid, builder: (column) => column);

  GeneratedColumn<String> get senderName => $composableBuilder(
    column: $table.senderName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<String> get localFilePath => $composableBuilder(
    column: $table.localFilePath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fileName =>
      $composableBuilder(column: $table.fileName, builder: (column) => column);

  GeneratedColumn<int> get fileSizeBytes => $composableBuilder(
    column: $table.fileSizeBytes,
    builder: (column) => column,
  );

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get replyToId =>
      $composableBuilder(column: $table.replyToId, builder: (column) => column);

  GeneratedColumn<String> get mentionsJson => $composableBuilder(
    column: $table.mentionsJson,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isStarred =>
      $composableBuilder(column: $table.isStarred, builder: (column) => column);

  GeneratedColumn<bool> get isPinned =>
      $composableBuilder(column: $table.isPinned, builder: (column) => column);

  GeneratedColumn<int> get maxViews =>
      $composableBuilder(column: $table.maxViews, builder: (column) => column);

  GeneratedColumn<int> get viewCount =>
      $composableBuilder(column: $table.viewCount, builder: (column) => column);

  GeneratedColumn<String> get deliveryStatus => $composableBuilder(
    column: $table.deliveryStatus,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$MessagesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $MessagesTable,
          Message,
          $$MessagesTableFilterComposer,
          $$MessagesTableOrderingComposer,
          $$MessagesTableAnnotationComposer,
          $$MessagesTableCreateCompanionBuilder,
          $$MessagesTableUpdateCompanionBuilder,
          (Message, BaseReferences<_$AppDatabase, $MessagesTable, Message>),
          Message,
          PrefetchHooks Function()
        > {
  $$MessagesTableTableManager(_$AppDatabase db, $MessagesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MessagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MessagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MessagesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> ownerUid = const Value.absent(),
                Value<String> conversationId = const Value.absent(),
                Value<String> senderUid = const Value.absent(),
                Value<String> senderName = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<String?> localFilePath = const Value.absent(),
                Value<String?> fileName = const Value.absent(),
                Value<int?> fileSizeBytes = const Value.absent(),
                Value<int?> durationMs = const Value.absent(),
                Value<String> metadataJson = const Value.absent(),
                Value<String?> replyToId = const Value.absent(),
                Value<String> mentionsJson = const Value.absent(),
                Value<bool> isStarred = const Value.absent(),
                Value<bool> isPinned = const Value.absent(),
                Value<int> maxViews = const Value.absent(),
                Value<int> viewCount = const Value.absent(),
                Value<String> deliveryStatus = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MessagesCompanion(
                id: id,
                ownerUid: ownerUid,
                conversationId: conversationId,
                senderUid: senderUid,
                senderName: senderName,
                type: type,
                body: body,
                localFilePath: localFilePath,
                fileName: fileName,
                fileSizeBytes: fileSizeBytes,
                durationMs: durationMs,
                metadataJson: metadataJson,
                replyToId: replyToId,
                mentionsJson: mentionsJson,
                isStarred: isStarred,
                isPinned: isPinned,
                maxViews: maxViews,
                viewCount: viewCount,
                deliveryStatus: deliveryStatus,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String ownerUid,
                required String conversationId,
                required String senderUid,
                Value<String> senderName = const Value.absent(),
                Value<String> type = const Value.absent(),
                required String body,
                Value<String?> localFilePath = const Value.absent(),
                Value<String?> fileName = const Value.absent(),
                Value<int?> fileSizeBytes = const Value.absent(),
                Value<int?> durationMs = const Value.absent(),
                Value<String> metadataJson = const Value.absent(),
                Value<String?> replyToId = const Value.absent(),
                Value<String> mentionsJson = const Value.absent(),
                Value<bool> isStarred = const Value.absent(),
                Value<bool> isPinned = const Value.absent(),
                Value<int> maxViews = const Value.absent(),
                Value<int> viewCount = const Value.absent(),
                Value<String> deliveryStatus = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => MessagesCompanion.insert(
                id: id,
                ownerUid: ownerUid,
                conversationId: conversationId,
                senderUid: senderUid,
                senderName: senderName,
                type: type,
                body: body,
                localFilePath: localFilePath,
                fileName: fileName,
                fileSizeBytes: fileSizeBytes,
                durationMs: durationMs,
                metadataJson: metadataJson,
                replyToId: replyToId,
                mentionsJson: mentionsJson,
                isStarred: isStarred,
                isPinned: isPinned,
                maxViews: maxViews,
                viewCount: viewCount,
                deliveryStatus: deliveryStatus,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MessagesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $MessagesTable,
      Message,
      $$MessagesTableFilterComposer,
      $$MessagesTableOrderingComposer,
      $$MessagesTableAnnotationComposer,
      $$MessagesTableCreateCompanionBuilder,
      $$MessagesTableUpdateCompanionBuilder,
      (Message, BaseReferences<_$AppDatabase, $MessagesTable, Message>),
      Message,
      PrefetchHooks Function()
    >;
typedef $$ScheduledMessagesTableCreateCompanionBuilder =
    ScheduledMessagesCompanion Function({
      required String id,
      required String ownerUid,
      required String conversationId,
      required String recipientUid,
      Value<String> type,
      required String body,
      Value<String?> localFilePath,
      required DateTime scheduledFor,
      Value<String> status,
      Value<int> rowid,
    });
typedef $$ScheduledMessagesTableUpdateCompanionBuilder =
    ScheduledMessagesCompanion Function({
      Value<String> id,
      Value<String> ownerUid,
      Value<String> conversationId,
      Value<String> recipientUid,
      Value<String> type,
      Value<String> body,
      Value<String?> localFilePath,
      Value<DateTime> scheduledFor,
      Value<String> status,
      Value<int> rowid,
    });

class $$ScheduledMessagesTableFilterComposer
    extends Composer<_$AppDatabase, $ScheduledMessagesTable> {
  $$ScheduledMessagesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerUid => $composableBuilder(
    column: $table.ownerUid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get recipientUid => $composableBuilder(
    column: $table.recipientUid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localFilePath => $composableBuilder(
    column: $table.localFilePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get scheduledFor => $composableBuilder(
    column: $table.scheduledFor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ScheduledMessagesTableOrderingComposer
    extends Composer<_$AppDatabase, $ScheduledMessagesTable> {
  $$ScheduledMessagesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerUid => $composableBuilder(
    column: $table.ownerUid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get recipientUid => $composableBuilder(
    column: $table.recipientUid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localFilePath => $composableBuilder(
    column: $table.localFilePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get scheduledFor => $composableBuilder(
    column: $table.scheduledFor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ScheduledMessagesTableAnnotationComposer
    extends Composer<_$AppDatabase, $ScheduledMessagesTable> {
  $$ScheduledMessagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get ownerUid =>
      $composableBuilder(column: $table.ownerUid, builder: (column) => column);

  GeneratedColumn<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get recipientUid => $composableBuilder(
    column: $table.recipientUid,
    builder: (column) => column,
  );

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<String> get localFilePath => $composableBuilder(
    column: $table.localFilePath,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get scheduledFor => $composableBuilder(
    column: $table.scheduledFor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);
}

class $$ScheduledMessagesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ScheduledMessagesTable,
          ScheduledMessage,
          $$ScheduledMessagesTableFilterComposer,
          $$ScheduledMessagesTableOrderingComposer,
          $$ScheduledMessagesTableAnnotationComposer,
          $$ScheduledMessagesTableCreateCompanionBuilder,
          $$ScheduledMessagesTableUpdateCompanionBuilder,
          (
            ScheduledMessage,
            BaseReferences<
              _$AppDatabase,
              $ScheduledMessagesTable,
              ScheduledMessage
            >,
          ),
          ScheduledMessage,
          PrefetchHooks Function()
        > {
  $$ScheduledMessagesTableTableManager(
    _$AppDatabase db,
    $ScheduledMessagesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ScheduledMessagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ScheduledMessagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ScheduledMessagesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> ownerUid = const Value.absent(),
                Value<String> conversationId = const Value.absent(),
                Value<String> recipientUid = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<String?> localFilePath = const Value.absent(),
                Value<DateTime> scheduledFor = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScheduledMessagesCompanion(
                id: id,
                ownerUid: ownerUid,
                conversationId: conversationId,
                recipientUid: recipientUid,
                type: type,
                body: body,
                localFilePath: localFilePath,
                scheduledFor: scheduledFor,
                status: status,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String ownerUid,
                required String conversationId,
                required String recipientUid,
                Value<String> type = const Value.absent(),
                required String body,
                Value<String?> localFilePath = const Value.absent(),
                required DateTime scheduledFor,
                Value<String> status = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ScheduledMessagesCompanion.insert(
                id: id,
                ownerUid: ownerUid,
                conversationId: conversationId,
                recipientUid: recipientUid,
                type: type,
                body: body,
                localFilePath: localFilePath,
                scheduledFor: scheduledFor,
                status: status,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ScheduledMessagesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ScheduledMessagesTable,
      ScheduledMessage,
      $$ScheduledMessagesTableFilterComposer,
      $$ScheduledMessagesTableOrderingComposer,
      $$ScheduledMessagesTableAnnotationComposer,
      $$ScheduledMessagesTableCreateCompanionBuilder,
      $$ScheduledMessagesTableUpdateCompanionBuilder,
      (
        ScheduledMessage,
        BaseReferences<
          _$AppDatabase,
          $ScheduledMessagesTable,
          ScheduledMessage
        >,
      ),
      ScheduledMessage,
      PrefetchHooks Function()
    >;
typedef $$LocalStoriesTableCreateCompanionBuilder =
    LocalStoriesCompanion Function({
      required String id,
      required String authorUid,
      required String authorName,
      required String authorAvatar,
      required String mediaType,
      Value<String> textContent,
      Value<String> bgColorHex,
      Value<String?> localMediaPath,
      Value<String> audience,
      Value<bool> likedByMe,
      required DateTime createdAt,
      required DateTime expiresAt,
      Value<int> rowid,
    });
typedef $$LocalStoriesTableUpdateCompanionBuilder =
    LocalStoriesCompanion Function({
      Value<String> id,
      Value<String> authorUid,
      Value<String> authorName,
      Value<String> authorAvatar,
      Value<String> mediaType,
      Value<String> textContent,
      Value<String> bgColorHex,
      Value<String?> localMediaPath,
      Value<String> audience,
      Value<bool> likedByMe,
      Value<DateTime> createdAt,
      Value<DateTime> expiresAt,
      Value<int> rowid,
    });

class $$LocalStoriesTableFilterComposer
    extends Composer<_$AppDatabase, $LocalStoriesTable> {
  $$LocalStoriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorUid => $composableBuilder(
    column: $table.authorUid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorAvatar => $composableBuilder(
    column: $table.authorAvatar,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mediaType => $composableBuilder(
    column: $table.mediaType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get textContent => $composableBuilder(
    column: $table.textContent,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bgColorHex => $composableBuilder(
    column: $table.bgColorHex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localMediaPath => $composableBuilder(
    column: $table.localMediaPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get audience => $composableBuilder(
    column: $table.audience,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get likedByMe => $composableBuilder(
    column: $table.likedByMe,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get expiresAt => $composableBuilder(
    column: $table.expiresAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalStoriesTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalStoriesTable> {
  $$LocalStoriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorUid => $composableBuilder(
    column: $table.authorUid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorAvatar => $composableBuilder(
    column: $table.authorAvatar,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mediaType => $composableBuilder(
    column: $table.mediaType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get textContent => $composableBuilder(
    column: $table.textContent,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bgColorHex => $composableBuilder(
    column: $table.bgColorHex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localMediaPath => $composableBuilder(
    column: $table.localMediaPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get audience => $composableBuilder(
    column: $table.audience,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get likedByMe => $composableBuilder(
    column: $table.likedByMe,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get expiresAt => $composableBuilder(
    column: $table.expiresAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalStoriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalStoriesTable> {
  $$LocalStoriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get authorUid =>
      $composableBuilder(column: $table.authorUid, builder: (column) => column);

  GeneratedColumn<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get authorAvatar => $composableBuilder(
    column: $table.authorAvatar,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mediaType =>
      $composableBuilder(column: $table.mediaType, builder: (column) => column);

  GeneratedColumn<String> get textContent => $composableBuilder(
    column: $table.textContent,
    builder: (column) => column,
  );

  GeneratedColumn<String> get bgColorHex => $composableBuilder(
    column: $table.bgColorHex,
    builder: (column) => column,
  );

  GeneratedColumn<String> get localMediaPath => $composableBuilder(
    column: $table.localMediaPath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get audience =>
      $composableBuilder(column: $table.audience, builder: (column) => column);

  GeneratedColumn<bool> get likedByMe =>
      $composableBuilder(column: $table.likedByMe, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get expiresAt =>
      $composableBuilder(column: $table.expiresAt, builder: (column) => column);
}

class $$LocalStoriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalStoriesTable,
          LocalStory,
          $$LocalStoriesTableFilterComposer,
          $$LocalStoriesTableOrderingComposer,
          $$LocalStoriesTableAnnotationComposer,
          $$LocalStoriesTableCreateCompanionBuilder,
          $$LocalStoriesTableUpdateCompanionBuilder,
          (
            LocalStory,
            BaseReferences<_$AppDatabase, $LocalStoriesTable, LocalStory>,
          ),
          LocalStory,
          PrefetchHooks Function()
        > {
  $$LocalStoriesTableTableManager(_$AppDatabase db, $LocalStoriesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalStoriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalStoriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalStoriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> authorUid = const Value.absent(),
                Value<String> authorName = const Value.absent(),
                Value<String> authorAvatar = const Value.absent(),
                Value<String> mediaType = const Value.absent(),
                Value<String> textContent = const Value.absent(),
                Value<String> bgColorHex = const Value.absent(),
                Value<String?> localMediaPath = const Value.absent(),
                Value<String> audience = const Value.absent(),
                Value<bool> likedByMe = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> expiresAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalStoriesCompanion(
                id: id,
                authorUid: authorUid,
                authorName: authorName,
                authorAvatar: authorAvatar,
                mediaType: mediaType,
                textContent: textContent,
                bgColorHex: bgColorHex,
                localMediaPath: localMediaPath,
                audience: audience,
                likedByMe: likedByMe,
                createdAt: createdAt,
                expiresAt: expiresAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String authorUid,
                required String authorName,
                required String authorAvatar,
                required String mediaType,
                Value<String> textContent = const Value.absent(),
                Value<String> bgColorHex = const Value.absent(),
                Value<String?> localMediaPath = const Value.absent(),
                Value<String> audience = const Value.absent(),
                Value<bool> likedByMe = const Value.absent(),
                required DateTime createdAt,
                required DateTime expiresAt,
                Value<int> rowid = const Value.absent(),
              }) => LocalStoriesCompanion.insert(
                id: id,
                authorUid: authorUid,
                authorName: authorName,
                authorAvatar: authorAvatar,
                mediaType: mediaType,
                textContent: textContent,
                bgColorHex: bgColorHex,
                localMediaPath: localMediaPath,
                audience: audience,
                likedByMe: likedByMe,
                createdAt: createdAt,
                expiresAt: expiresAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalStoriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalStoriesTable,
      LocalStory,
      $$LocalStoriesTableFilterComposer,
      $$LocalStoriesTableOrderingComposer,
      $$LocalStoriesTableAnnotationComposer,
      $$LocalStoriesTableCreateCompanionBuilder,
      $$LocalStoriesTableUpdateCompanionBuilder,
      (
        LocalStory,
        BaseReferences<_$AppDatabase, $LocalStoriesTable, LocalStory>,
      ),
      LocalStory,
      PrefetchHooks Function()
    >;
typedef $$LocalNotesTableCreateCompanionBuilder =
    LocalNotesCompanion Function({
      required String authorUid,
      required String authorName,
      required String authorAvatar,
      required String content,
      Value<String> moodEmoji,
      Value<String> musicTitle,
      Value<String> musicUrl,
      Value<String> cardColorHex,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$LocalNotesTableUpdateCompanionBuilder =
    LocalNotesCompanion Function({
      Value<String> authorUid,
      Value<String> authorName,
      Value<String> authorAvatar,
      Value<String> content,
      Value<String> moodEmoji,
      Value<String> musicTitle,
      Value<String> musicUrl,
      Value<String> cardColorHex,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$LocalNotesTableFilterComposer
    extends Composer<_$AppDatabase, $LocalNotesTable> {
  $$LocalNotesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get authorUid => $composableBuilder(
    column: $table.authorUid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorAvatar => $composableBuilder(
    column: $table.authorAvatar,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get moodEmoji => $composableBuilder(
    column: $table.moodEmoji,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get musicTitle => $composableBuilder(
    column: $table.musicTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get musicUrl => $composableBuilder(
    column: $table.musicUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get cardColorHex => $composableBuilder(
    column: $table.cardColorHex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalNotesTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalNotesTable> {
  $$LocalNotesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get authorUid => $composableBuilder(
    column: $table.authorUid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorAvatar => $composableBuilder(
    column: $table.authorAvatar,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get moodEmoji => $composableBuilder(
    column: $table.moodEmoji,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get musicTitle => $composableBuilder(
    column: $table.musicTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get musicUrl => $composableBuilder(
    column: $table.musicUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get cardColorHex => $composableBuilder(
    column: $table.cardColorHex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalNotesTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalNotesTable> {
  $$LocalNotesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get authorUid =>
      $composableBuilder(column: $table.authorUid, builder: (column) => column);

  GeneratedColumn<String> get authorName => $composableBuilder(
    column: $table.authorName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get authorAvatar => $composableBuilder(
    column: $table.authorAvatar,
    builder: (column) => column,
  );

  GeneratedColumn<String> get content =>
      $composableBuilder(column: $table.content, builder: (column) => column);

  GeneratedColumn<String> get moodEmoji =>
      $composableBuilder(column: $table.moodEmoji, builder: (column) => column);

  GeneratedColumn<String> get musicTitle => $composableBuilder(
    column: $table.musicTitle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get musicUrl =>
      $composableBuilder(column: $table.musicUrl, builder: (column) => column);

  GeneratedColumn<String> get cardColorHex => $composableBuilder(
    column: $table.cardColorHex,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$LocalNotesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalNotesTable,
          LocalNote,
          $$LocalNotesTableFilterComposer,
          $$LocalNotesTableOrderingComposer,
          $$LocalNotesTableAnnotationComposer,
          $$LocalNotesTableCreateCompanionBuilder,
          $$LocalNotesTableUpdateCompanionBuilder,
          (
            LocalNote,
            BaseReferences<_$AppDatabase, $LocalNotesTable, LocalNote>,
          ),
          LocalNote,
          PrefetchHooks Function()
        > {
  $$LocalNotesTableTableManager(_$AppDatabase db, $LocalNotesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalNotesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalNotesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalNotesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> authorUid = const Value.absent(),
                Value<String> authorName = const Value.absent(),
                Value<String> authorAvatar = const Value.absent(),
                Value<String> content = const Value.absent(),
                Value<String> moodEmoji = const Value.absent(),
                Value<String> musicTitle = const Value.absent(),
                Value<String> musicUrl = const Value.absent(),
                Value<String> cardColorHex = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalNotesCompanion(
                authorUid: authorUid,
                authorName: authorName,
                authorAvatar: authorAvatar,
                content: content,
                moodEmoji: moodEmoji,
                musicTitle: musicTitle,
                musicUrl: musicUrl,
                cardColorHex: cardColorHex,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String authorUid,
                required String authorName,
                required String authorAvatar,
                required String content,
                Value<String> moodEmoji = const Value.absent(),
                Value<String> musicTitle = const Value.absent(),
                Value<String> musicUrl = const Value.absent(),
                Value<String> cardColorHex = const Value.absent(),
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => LocalNotesCompanion.insert(
                authorUid: authorUid,
                authorName: authorName,
                authorAvatar: authorAvatar,
                content: content,
                moodEmoji: moodEmoji,
                musicTitle: musicTitle,
                musicUrl: musicUrl,
                cardColorHex: cardColorHex,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalNotesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalNotesTable,
      LocalNote,
      $$LocalNotesTableFilterComposer,
      $$LocalNotesTableOrderingComposer,
      $$LocalNotesTableAnnotationComposer,
      $$LocalNotesTableCreateCompanionBuilder,
      $$LocalNotesTableUpdateCompanionBuilder,
      (LocalNote, BaseReferences<_$AppDatabase, $LocalNotesTable, LocalNote>),
      LocalNote,
      PrefetchHooks Function()
    >;
typedef $$CustomStickersTableCreateCompanionBuilder =
    CustomStickersCompanion Function({
      required String id,
      required String ownerUid,
      required String filePath,
      Value<String> emojiTag,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });
typedef $$CustomStickersTableUpdateCompanionBuilder =
    CustomStickersCompanion Function({
      Value<String> id,
      Value<String> ownerUid,
      Value<String> filePath,
      Value<String> emojiTag,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$CustomStickersTableFilterComposer
    extends Composer<_$AppDatabase, $CustomStickersTable> {
  $$CustomStickersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerUid => $composableBuilder(
    column: $table.ownerUid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get filePath => $composableBuilder(
    column: $table.filePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get emojiTag => $composableBuilder(
    column: $table.emojiTag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CustomStickersTableOrderingComposer
    extends Composer<_$AppDatabase, $CustomStickersTable> {
  $$CustomStickersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerUid => $composableBuilder(
    column: $table.ownerUid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get filePath => $composableBuilder(
    column: $table.filePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get emojiTag => $composableBuilder(
    column: $table.emojiTag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CustomStickersTableAnnotationComposer
    extends Composer<_$AppDatabase, $CustomStickersTable> {
  $$CustomStickersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get ownerUid =>
      $composableBuilder(column: $table.ownerUid, builder: (column) => column);

  GeneratedColumn<String> get filePath =>
      $composableBuilder(column: $table.filePath, builder: (column) => column);

  GeneratedColumn<String> get emojiTag =>
      $composableBuilder(column: $table.emojiTag, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$CustomStickersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CustomStickersTable,
          CustomSticker,
          $$CustomStickersTableFilterComposer,
          $$CustomStickersTableOrderingComposer,
          $$CustomStickersTableAnnotationComposer,
          $$CustomStickersTableCreateCompanionBuilder,
          $$CustomStickersTableUpdateCompanionBuilder,
          (
            CustomSticker,
            BaseReferences<_$AppDatabase, $CustomStickersTable, CustomSticker>,
          ),
          CustomSticker,
          PrefetchHooks Function()
        > {
  $$CustomStickersTableTableManager(
    _$AppDatabase db,
    $CustomStickersTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CustomStickersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CustomStickersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CustomStickersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> ownerUid = const Value.absent(),
                Value<String> filePath = const Value.absent(),
                Value<String> emojiTag = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CustomStickersCompanion(
                id: id,
                ownerUid: ownerUid,
                filePath: filePath,
                emojiTag: emojiTag,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String ownerUid,
                required String filePath,
                Value<String> emojiTag = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CustomStickersCompanion.insert(
                id: id,
                ownerUid: ownerUid,
                filePath: filePath,
                emojiTag: emojiTag,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CustomStickersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CustomStickersTable,
      CustomSticker,
      $$CustomStickersTableFilterComposer,
      $$CustomStickersTableOrderingComposer,
      $$CustomStickersTableAnnotationComposer,
      $$CustomStickersTableCreateCompanionBuilder,
      $$CustomStickersTableUpdateCompanionBuilder,
      (
        CustomSticker,
        BaseReferences<_$AppDatabase, $CustomStickersTable, CustomSticker>,
      ),
      CustomSticker,
      PrefetchHooks Function()
    >;
typedef $$AppSettingsTableCreateCompanionBuilder =
    AppSettingsCompanion Function({
      required String key,
      required String value,
      Value<int> rowid,
    });
typedef $$AppSettingsTableUpdateCompanionBuilder =
    AppSettingsCompanion Function({
      Value<String> key,
      Value<String> value,
      Value<int> rowid,
    });

class $$AppSettingsTableFilterComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AppSettingsTableOrderingComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AppSettingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$AppSettingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AppSettingsTable,
          AppSetting,
          $$AppSettingsTableFilterComposer,
          $$AppSettingsTableOrderingComposer,
          $$AppSettingsTableAnnotationComposer,
          $$AppSettingsTableCreateCompanionBuilder,
          $$AppSettingsTableUpdateCompanionBuilder,
          (
            AppSetting,
            BaseReferences<_$AppDatabase, $AppSettingsTable, AppSetting>,
          ),
          AppSetting,
          PrefetchHooks Function()
        > {
  $$AppSettingsTableTableManager(_$AppDatabase db, $AppSettingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AppSettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AppSettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AppSettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> value = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AppSettingsCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                Value<int> rowid = const Value.absent(),
              }) => AppSettingsCompanion.insert(
                key: key,
                value: value,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AppSettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AppSettingsTable,
      AppSetting,
      $$AppSettingsTableFilterComposer,
      $$AppSettingsTableOrderingComposer,
      $$AppSettingsTableAnnotationComposer,
      $$AppSettingsTableCreateCompanionBuilder,
      $$AppSettingsTableUpdateCompanionBuilder,
      (
        AppSetting,
        BaseReferences<_$AppDatabase, $AppSettingsTable, AppSetting>,
      ),
      AppSetting,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$LocalAccountsTableTableManager get localAccounts =>
      $$LocalAccountsTableTableManager(_db, _db.localAccounts);
  $$ContactsTableTableManager get contacts =>
      $$ContactsTableTableManager(_db, _db.contacts);
  $$ConversationsTableTableManager get conversations =>
      $$ConversationsTableTableManager(_db, _db.conversations);
  $$MessagesTableTableManager get messages =>
      $$MessagesTableTableManager(_db, _db.messages);
  $$ScheduledMessagesTableTableManager get scheduledMessages =>
      $$ScheduledMessagesTableTableManager(_db, _db.scheduledMessages);
  $$LocalStoriesTableTableManager get localStories =>
      $$LocalStoriesTableTableManager(_db, _db.localStories);
  $$LocalNotesTableTableManager get localNotes =>
      $$LocalNotesTableTableManager(_db, _db.localNotes);
  $$CustomStickersTableTableManager get customStickers =>
      $$CustomStickersTableTableManager(_db, _db.customStickers);
  $$AppSettingsTableTableManager get appSettings =>
      $$AppSettingsTableTableManager(_db, _db.appSettings);
}

mixin _$AccountsDaoMixin on DatabaseAccessor<AppDatabase> {
  $LocalAccountsTable get localAccounts => attachedDatabase.localAccounts;
  AccountsDaoManager get managers => AccountsDaoManager(this);
}

class AccountsDaoManager {
  final _$AccountsDaoMixin _db;
  AccountsDaoManager(this._db);
  $$LocalAccountsTableTableManager get localAccounts =>
      $$LocalAccountsTableTableManager(_db.attachedDatabase, _db.localAccounts);
}

mixin _$ContactsDaoMixin on DatabaseAccessor<AppDatabase> {
  $ContactsTable get contacts => attachedDatabase.contacts;
  ContactsDaoManager get managers => ContactsDaoManager(this);
}

class ContactsDaoManager {
  final _$ContactsDaoMixin _db;
  ContactsDaoManager(this._db);
  $$ContactsTableTableManager get contacts =>
      $$ContactsTableTableManager(_db.attachedDatabase, _db.contacts);
}

mixin _$ChatsDaoMixin on DatabaseAccessor<AppDatabase> {
  $ConversationsTable get conversations => attachedDatabase.conversations;
  $MessagesTable get messages => attachedDatabase.messages;
  $ScheduledMessagesTable get scheduledMessages =>
      attachedDatabase.scheduledMessages;
  ChatsDaoManager get managers => ChatsDaoManager(this);
}

class ChatsDaoManager {
  final _$ChatsDaoMixin _db;
  ChatsDaoManager(this._db);
  $$ConversationsTableTableManager get conversations =>
      $$ConversationsTableTableManager(_db.attachedDatabase, _db.conversations);
  $$MessagesTableTableManager get messages =>
      $$MessagesTableTableManager(_db.attachedDatabase, _db.messages);
  $$ScheduledMessagesTableTableManager get scheduledMessages =>
      $$ScheduledMessagesTableTableManager(
        _db.attachedDatabase,
        _db.scheduledMessages,
      );
}

mixin _$MessagesDaoMixin on DatabaseAccessor<AppDatabase> {
  $MessagesTable get messages => attachedDatabase.messages;
  $ScheduledMessagesTable get scheduledMessages =>
      attachedDatabase.scheduledMessages;
  MessagesDaoManager get managers => MessagesDaoManager(this);
}

class MessagesDaoManager {
  final _$MessagesDaoMixin _db;
  MessagesDaoManager(this._db);
  $$MessagesTableTableManager get messages =>
      $$MessagesTableTableManager(_db.attachedDatabase, _db.messages);
  $$ScheduledMessagesTableTableManager get scheduledMessages =>
      $$ScheduledMessagesTableTableManager(
        _db.attachedDatabase,
        _db.scheduledMessages,
      );
}

mixin _$SocialDaoMixin on DatabaseAccessor<AppDatabase> {
  $LocalStoriesTable get localStories => attachedDatabase.localStories;
  $LocalNotesTable get localNotes => attachedDatabase.localNotes;
  $CustomStickersTable get customStickers => attachedDatabase.customStickers;
  SocialDaoManager get managers => SocialDaoManager(this);
}

class SocialDaoManager {
  final _$SocialDaoMixin _db;
  SocialDaoManager(this._db);
  $$LocalStoriesTableTableManager get localStories =>
      $$LocalStoriesTableTableManager(_db.attachedDatabase, _db.localStories);
  $$LocalNotesTableTableManager get localNotes =>
      $$LocalNotesTableTableManager(_db.attachedDatabase, _db.localNotes);
  $$CustomStickersTableTableManager get customStickers =>
      $$CustomStickersTableTableManager(
        _db.attachedDatabase,
        _db.customStickers,
      );
}

mixin _$SettingsDaoMixin on DatabaseAccessor<AppDatabase> {
  $AppSettingsTable get appSettings => attachedDatabase.appSettings;
  SettingsDaoManager get managers => SettingsDaoManager(this);
}

class SettingsDaoManager {
  final _$SettingsDaoMixin _db;
  SettingsDaoManager(this._db);
  $$AppSettingsTableTableManager get appSettings =>
      $$AppSettingsTableTableManager(_db.attachedDatabase, _db.appSettings);
}
