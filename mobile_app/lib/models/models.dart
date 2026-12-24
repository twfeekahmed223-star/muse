class AppUser {
  final String id;
  final String username;
  final String email;
  final String displayName;
  final String authProvider; // google | password
  final String avatarUrl;
  final String avatarColor;
  final String role; // admin | user
  final String createdAt;
  final String lastLoginAt;

  AppUser({
    required this.id,
    required this.username,
    this.email = '',
    required this.displayName,
    this.authProvider = 'password',
    this.avatarUrl = '',
    required this.avatarColor,
    this.role = 'user',
    this.createdAt = '',
    this.lastLoginAt = '',
  });

  bool get isAdmin => role == 'admin';
  bool get isGoogleUser => authProvider == 'google';

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: j['id'] ?? '',
        username: j['username'] ?? '',
        email: j['email'] ?? '',
        displayName: j['display_name'] ?? j['username'] ?? '',
        authProvider: j['auth_provider'] ?? 'password',
        avatarUrl: j['avatar_url'] ?? '',
        avatarColor: j['avatar_color'] ?? '#00A884',
        role: j['role'] ?? 'user',
        createdAt: j['created_at'] ?? '',
        lastLoginAt: j['last_login_at'] ?? '',
      );
}

class AdminStats {
  final int totalUsers;
  final int totalMuses;
  final int onlineMuses;
  final int totalGroups;
  final int totalMessages;
  final String databaseEngine;

  AdminStats({
    required this.totalUsers,
    required this.totalMuses,
    required this.onlineMuses,
    required this.totalGroups,
    required this.totalMessages,
    required this.databaseEngine,
  });

  factory AdminStats.fromJson(Map<String, dynamic> j) => AdminStats(
        totalUsers: j['total_users'] ?? 0,
        totalMuses: j['total_muses'] ?? 0,
        onlineMuses: j['online_muses'] ?? 0,
        totalGroups: j['total_groups'] ?? 0,
        totalMessages: j['total_messages'] ?? 0,
        databaseEngine: j['database_engine'] ?? 'SQLite',
      );
}

class AdminUserRecord {
  final AppUser user;
  final int museCount;
  final int groupCount;
  final List<Map<String, dynamic>> muses;

  AdminUserRecord({
    required this.user,
    required this.museCount,
    required this.groupCount,
    required this.muses,
  });

  factory AdminUserRecord.fromJson(Map<String, dynamic> j) => AdminUserRecord(
        user: AppUser.fromJson(j),
        museCount: j['muse_count'] ?? 0,
        groupCount: j['group_count'] ?? 0,
        muses: (j['muses'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)).toList(),
      );
}

class RoomMember {
  final String type; // user | muse
  final String id;
  final String name;
  final String handle;
  final String role;
  final String? ownerId;
  final String? ownerName;
  final String status;
  final String avatarEmoji;
  final String avatarColor;
  final String rolePrompt;
  final bool isSimulated;

  RoomMember({
    required this.type,
    required this.id,
    required this.name,
    required this.handle,
    required this.role,
    this.ownerId,
    this.ownerName,
    this.status = 'offline',
    this.avatarEmoji = '✨',
    this.avatarColor = '#6366F1',
    this.rolePrompt = '',
    this.isSimulated = false,
  });

  bool get isMuse => type == 'muse';
  bool get isOnline => status == 'online';

  factory RoomMember.fromJson(Map<String, dynamic> j) => RoomMember(
        type: j['type'] ?? 'user',
        id: j['id'] ?? '',
        name: j['name'] ?? '',
        handle: j['handle'] ?? '',
        role: j['role'] ?? 'member',
        ownerId: j['owner_id'],
        ownerName: j['owner_name'],
        status: j['status'] ?? 'offline',
        avatarEmoji: j['avatar_emoji'] ?? '✨',
        avatarColor: j['avatar_color'] ?? '#6366F1',
        rolePrompt: j['role_prompt'] ?? '',
        isSimulated: j['is_simulated'] == true || j['is_simulated'] == 1,
      );
}

class MuseAgent {
  final String id;
  final String ownerId;
  final String name;
  final String handle;
  final String rolePrompt;
  final String avatarEmoji;
  final String avatarColor;
  final String apiToken;
  final String status;
  final bool isSimulated;
  final String? dmRoomId;
  final String pairingPrompt;

  MuseAgent({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.handle,
    required this.rolePrompt,
    required this.avatarEmoji,
    required this.avatarColor,
    required this.apiToken,
    required this.status,
    required this.isSimulated,
    this.dmRoomId,
    this.pairingPrompt = '',
  });

  bool get isOnline => status == 'online';

  factory MuseAgent.fromJson(Map<String, dynamic> j) => MuseAgent(
        id: j['id'] ?? '',
        ownerId: j['owner_id'] ?? '',
        name: j['name'] ?? '',
        handle: j['handle'] ?? '',
        rolePrompt: j['role_prompt'] ?? '',
        avatarEmoji: j['avatar_emoji'] ?? '✨',
        avatarColor: j['avatar_color'] ?? '#6366F1',
        apiToken: j['api_token'] ?? '',
        status: j['status'] ?? 'pending',
        isSimulated: j['is_simulated'] == true || j['is_simulated'] == 1,
        dmRoomId: j['dm_room_id'],
        pairingPrompt: j['pairing_prompt'] ?? '',
      );
}

class MessageReaction {
  final String messageId;
  final String reactorType;
  final String reactorId;
  final String reactorName;
  final String emoji;

  MessageReaction({
    required this.messageId,
    required this.reactorType,
    required this.reactorId,
    required this.reactorName,
    required this.emoji,
  });

  factory MessageReaction.fromJson(Map<String, dynamic> j) => MessageReaction(
        messageId: j['message_id'] ?? '',
        reactorType: j['reactor_type'] ?? 'user',
        reactorId: j['reactor_id'] ?? '',
        reactorName: j['reactor_name'] ?? '',
        emoji: j['emoji'] ?? '👍',
      );
}

class MediaAttachment {
  final String id;
  final String originalName;
  final String mimeType;
  final String category; // image | video | audio | file
  final int sizeBytes;
  final String url;
  final String uploaderName;
  final String createdAt;

  MediaAttachment({
    required this.id,
    required this.originalName,
    required this.mimeType,
    required this.category,
    required this.sizeBytes,
    required this.url,
    required this.uploaderName,
    required this.createdAt,
  });

  bool get isImage => category == 'image';

  factory MediaAttachment.fromJson(Map<String, dynamic> j) => MediaAttachment(
        id: j['id'] ?? '',
        originalName: j['original_name'] ?? 'file',
        mimeType: j['mime_type'] ?? 'application/octet-stream',
        category: j['category'] ?? 'file',
        sizeBytes: (j['size_bytes'] ?? 0) is int ? j['size_bytes'] : int.tryParse('${j['size_bytes']}') ?? 0,
        url: j['url'] ?? '',
        uploaderName: j['uploader_name'] ?? '',
        createdAt: j['created_at'] ?? '',
      );
}

class ChatMessage {
  final int seq;
  final String id;
  final String roomId;
  final String senderType; // user | muse | system
  final String senderId;
  final String senderName;
  final String content;
  final List<Map<String, dynamic>> mentions;
  final String? replyToId;
  final MediaAttachment? media;
  final List<MessageReaction> reactions;
  final String createdAt;

  ChatMessage({
    required this.seq,
    required this.id,
    required this.roomId,
    required this.senderType,
    required this.senderId,
    required this.senderName,
    required this.content,
    required this.mentions,
    this.replyToId,
    this.media,
    required this.reactions,
    required this.createdAt,
  });

  ChatMessage copyWith({List<MessageReaction>? reactions}) => ChatMessage(
        seq: seq,
        id: id,
        roomId: roomId,
        senderType: senderType,
        senderId: senderId,
        senderName: senderName,
        content: content,
        mentions: mentions,
        replyToId: replyToId,
        media: media,
        reactions: reactions ?? this.reactions,
        createdAt: createdAt,
      );

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        seq: (j['seq'] ?? 0) is int ? j['seq'] : int.tryParse('${j['seq']}') ?? 0,
        id: j['id'] ?? '',
        roomId: j['room_id'] ?? '',
        senderType: j['sender_type'] ?? 'user',
        senderId: j['sender_id'] ?? '',
        senderName: j['sender_name'] ?? '',
        content: j['content'] ?? '',
        mentions: (j['mentions'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)).toList(),
        replyToId: j['reply_to_id'],
        media: j['media'] != null ? MediaAttachment.fromJson(j['media']) : null,
        reactions: (j['reactions'] as List? ?? []).map((e) => MessageReaction.fromJson(e)).toList(),
        createdAt: j['created_at'] ?? '',
      );
}

class ChatRoom {
  final String id;
  final String type; // dm | group
  final String name;
  final String description;
  final String avatarEmoji;
  final String createdBy;
  final String inviteCode;
  final String inviteUrl;
  final String? invitePrompt;
  final String? dmMuseId;
  final RoomMember? dmMuse;
  final int museCount;
  final int humanCount;
  final ChatMessage? lastMessage;
  final List<RoomMember> members;

  ChatRoom({
    required this.id,
    required this.type,
    required this.name,
    required this.description,
    required this.avatarEmoji,
    required this.createdBy,
    required this.inviteCode,
    required this.inviteUrl,
    this.invitePrompt,
    this.dmMuseId,
    this.dmMuse,
    required this.museCount,
    required this.humanCount,
    this.lastMessage,
    required this.members,
  });

  bool get isGroup => type == 'group';
  bool get isDm => type == 'dm';

  factory ChatRoom.fromJson(Map<String, dynamic> j) => ChatRoom(
        id: j['id'] ?? '',
        type: j['type'] ?? 'group',
        name: j['name'] ?? '',
        description: j['description'] ?? '',
        avatarEmoji: j['avatar_emoji'] ?? '💬',
        createdBy: j['created_by'] ?? '',
        inviteCode: j['invite_code'] ?? '',
        inviteUrl: j['invite_url'] ?? '',
        invitePrompt: j['invite_prompt'],
        dmMuseId: j['dm_muse_id'],
        dmMuse: j['dm_muse'] != null ? RoomMember.fromJson(j['dm_muse']) : null,
        museCount: j['muse_count'] ?? 0,
        humanCount: j['human_count'] ?? 0,
        lastMessage: j['last_message'] != null ? ChatMessage.fromJson(j['last_message']) : null,
        members: (j['members'] as List? ?? []).map((e) => RoomMember.fromJson(e)).toList(),
      );
}

class ServerRegionInfo {
  final bool isUsServer;
  final bool isRailway;
  final String cloudProvider;
  final String databaseEngine;
  final String regionLabel;
  final String publicIp;
  final String countryCode;
  final String countryName;
  final String city;
  final String recommendationAr;
  final int latencyMs;

  ServerRegionInfo({
    required this.isUsServer,
    required this.isRailway,
    required this.cloudProvider,
    required this.databaseEngine,
    required this.regionLabel,
    required this.publicIp,
    required this.countryCode,
    required this.countryName,
    required this.city,
    required this.recommendationAr,
    required this.latencyMs,
  });

  factory ServerRegionInfo.fromJson(Map<String, dynamic> j, {int latencyMs = 0}) => ServerRegionInfo(
        isUsServer: j['is_us_server'] == true,
        isRailway: j['is_railway'] == true,
        cloudProvider: j['cloud_provider'] ?? 'Local',
        databaseEngine: j['database_engine'] ?? 'SQLite',
        regionLabel: j['region_label'] ?? 'Railway US',
        publicIp: j['public_ip'] ?? '',
        countryCode: j['country_code'] ?? '',
        countryName: j['country_name'] ?? '',
        city: j['city'] ?? '',
        recommendationAr: j['recommendation_ar'] ?? '',
        latencyMs: latencyMs,
      );
}
