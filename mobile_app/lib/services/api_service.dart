import 'dart:convert';
import 'dart:typed_data';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/models.dart';

class ApiService {
  ApiService._();
  static final ApiService instance = ApiService._();

  static const _kToken = 'muse_auth_token';

  // Production endpoints come strictly from AppConfig (never exposed to end users)
  String get serverUrl => AppConfig.defaultRailwayUrl.replaceAll(RegExp(r'/+$'), '');
  String get googleWebClientId => AppConfig.defaultGoogleWebClientId;

  String? token;
  AppUser? currentUser;

  final http.Client _client = http.Client();

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    token = prefs.getString(_kToken);

    if (token != null && token!.isNotEmpty) {
      try {
        currentUser = await fetchMe();
      } catch (_) {
        token = null;
        currentUser = null;
      }
    }
  }

  Future<void> saveAuth(String newToken, AppUser user) async {
    token = newToken;
    currentUser = user;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kToken, newToken);
  }

  Future<void> logout() async {
    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
    token = null;
    currentUser = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kToken);
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null && token!.isNotEmpty) 'Authorization': 'Bearer $token',
      };

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = Uri.parse('$serverUrl$path');
    return query == null ? base : base.replace(queryParameters: query);
  }

  Map<String, dynamic> _parse(http.Response res) {
    final decoded = res.body.isNotEmpty ? jsonDecode(utf8.decode(res.bodyBytes)) : {};
    if (res.statusCode >= 400) {
      final err = decoded is Map ? (decoded['error'] ?? 'HTTP ${res.statusCode}') : 'HTTP ${res.statusCode}';
      throw Exception(err.toString());
    }
    return decoded is Map<String, dynamic> ? decoded : {'data': decoded};
  }

  String resolveMediaUrl(String relativeOrFull) {
    if (relativeOrFull.startsWith('http://') || relativeOrFull.startsWith('https://')) {
      return relativeOrFull;
    }
    return '$serverUrl$relativeOrFull';
  }

  // ---- Auth ----
  Future<AppUser> signInWithGoogle() async {
    final gsi = GoogleSignIn(
      scopes: const ['email', 'profile'],
      serverClientId: googleWebClientId.isNotEmpty ? googleWebClientId : null,
    );
    final account = await gsi.signIn();
    if (account == null) {
      throw Exception('تم إلغاء تسجيل الدخول بحساب جوجل');
    }
    final auth = await account.authentication;
    final idToken = auth.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw Exception('تعذر التحقق من حساب جوجل الآن — حاول مرة أخرى');
    }

    final res = await _client.post(
      _uri('/api/auth/google'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'id_token': idToken}),
    );
    final data = _parse(res);
    final user = AppUser.fromJson(data['user']);
    await saveAuth(data['token'], user);
    return user;
  }

  Future<AppUser> register(String username, String displayName, String password, {String email = ''}) async {
    final res = await _client.post(
      _uri('/api/auth/register'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'username': username,
        'email': email,
        'display_name': displayName,
        'password': password,
      }),
    );
    final data = _parse(res);
    final user = AppUser.fromJson(data['user']);
    await saveAuth(data['token'], user);
    return user;
  }

  Future<AppUser> login(String usernameOrEmail, String password) async {
    final res = await _client.post(
      _uri('/api/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'username': usernameOrEmail, 'password': password}),
    );
    final data = _parse(res);
    final user = AppUser.fromJson(data['user']);
    await saveAuth(data['token'], user);
    return user;
  }

  Future<AppUser> fetchMe() async {
    final res = await _client.get(_uri('/api/auth/me'), headers: _headers);
    final data = _parse(res);
    return AppUser.fromJson(data['user']);
  }

  Future<AppUser> updateMyProfile({String? displayName, String? avatarKey}) async {
    final res = await _client.patch(
      _uri('/api/auth/me'),
      headers: _headers,
      body: jsonEncode({
        'display_name': ?displayName,
        'avatar_key': ?avatarKey,
      }),
    );
    final data = _parse(res);
    currentUser = AppUser.fromJson(data['user']);
    return currentUser!;
  }

  Future<AppUser> uploadMyAvatar(String filename, Uint8List bytes) async {
    final req = http.MultipartRequest('POST', _uri('/api/auth/me/avatar'));
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    req.files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    final streamed = await _client.send(req);
    final res = await http.Response.fromStream(streamed);
    final data = _parse(res);
    currentUser = AppUser.fromJson(data['user']);
    return currentUser!;
  }

  // ---- Admin Users Dashboard ----
  Future<({AdminStats stats, List<AdminUserRecord> users})> fetchAdminOverview({String q = ''}) async {
    final res = await _client.get(
      _uri('/api/admin/overview', q.trim().isNotEmpty ? {'q': q.trim()} : null),
      headers: _headers,
    );
    final data = _parse(res);
    return (
      stats: AdminStats.fromJson(data['stats'] ?? {}),
      users: (data['users'] as List? ?? []).map((e) => AdminUserRecord.fromJson(e)).toList(),
    );
  }

  Future<void> setAdminUserRole(String userId, String role) async {
    final res = await _client.patch(
      _uri('/api/admin/users/$userId/role'),
      headers: _headers,
      body: jsonEncode({'role': role}),
    );
    _parse(res);
  }

  Future<void> deleteAdminUser(String userId) async {
    final res = await _client.delete(_uri('/api/admin/users/$userId'), headers: _headers);
    _parse(res);
  }

  // ---- Notifications & Pending Invites ----
  Future<List<PendingInvite>> fetchPendingInvites() async {
    final res = await _client.get(_uri('/api/notifications/invites'), headers: _headers);
    final data = _parse(res);
    return (data['invites'] as List? ?? []).map((e) => PendingInvite.fromJson(e)).toList();
  }

  Future<void> respondToInvite(String inviteId, bool accept) async {
    final res = await _client.post(
      _uri('/api/notifications/invites/$inviteId/respond'),
      headers: _headers,
      body: jsonEncode({'accept': accept}),
    );
    _parse(res);
  }

  // ---- Muses ----
  Future<List<MuseAgent>> fetchMuses() async {
    final res = await _client.get(_uri('/api/muses'), headers: _headers);
    final data = _parse(res);
    return (data['muses'] as List).map((e) => MuseAgent.fromJson(e)).toList();
  }

  Future<Map<String, dynamic>> createMuse({
    required String name,
    required String rolePrompt,
    required String avatarKey,
    String aiApiKey = '',
    String webhookUrl = '',
  }) async {
    final res = await _client.post(
      _uri('/api/muses'),
      headers: _headers,
      body: jsonEncode({
        'name': name,
        'role_prompt': rolePrompt,
        'avatar_key': avatarKey,
        if (aiApiKey.trim().isNotEmpty) 'ai_api_key': aiApiKey.trim(),
        if (webhookUrl.trim().isNotEmpty) 'webhook_url': webhookUrl.trim(),
      }),
    );
    return _parse(res);
  }

  Future<void> updateMuseConfig(String museId, {String? webhookUrl, String? aiApiKey}) async {
    final res = await _client.patch(
      _uri('/api/muses/$museId'),
      headers: _headers,
      body: jsonEncode({
        'webhook_url': ?webhookUrl,
        'ai_api_key': ?aiApiKey,
      }),
    );
    _parse(res);
  }

  Future<Map<String, dynamic>> testMuseWebhook(String museId, String webhookUrl) async {
    final res = await _client.post(
      _uri('/api/muses/$museId/test-webhook'),
      headers: _headers,
      body: jsonEncode({'webhook_url': webhookUrl.trim()}),
    );
    return _parse(res);
  }

  Future<Map<String, dynamic>> fetchPairingPrompt(String museId) async {
    final res = await _client.get(_uri('/api/muses/$museId/pairing-prompt'), headers: _headers);
    return _parse(res);
  }

  Future<String> rotateMuseToken(String museId) async {
    final res = await _client.post(_uri('/api/muses/$museId/rotate-token'), headers: _headers);
    final data = _parse(res);
    return data['secret_token'] ?? '';
  }

  Future<void> disconnectMuse(String museId) async {
    final res = await _client.post(_uri('/api/muses/$museId/disconnect'), headers: _headers);
    _parse(res);
  }

  Future<void> deleteMuse(String museId) async {
    final res = await _client.delete(_uri('/api/muses/$museId'), headers: _headers);
    _parse(res);
  }

  Future<void> toggleMuseSimulator(String museId, bool enable) async {
    final res = await _client.post(
      _uri('/api/muses/$museId/simulate'),
      headers: _headers,
      body: jsonEncode({'enable': enable}),
    );
    _parse(res);
  }

  // ---- Rooms, Roles & Resettable Invite Links ----
  Future<List<ChatRoom>> fetchRooms() async {
    final res = await _client.get(_uri('/api/rooms'), headers: _headers);
    final data = _parse(res);
    return (data['rooms'] as List).map((e) => ChatRoom.fromJson(e)).toList();
  }

  Future<ChatRoom> createGroup({
    required String name,
    required String description,
    required String avatarKey,
    List<String> museIds = const [],
  }) async {
    final res = await _client.post(
      _uri('/api/rooms/group'),
      headers: _headers,
      body: jsonEncode({
        'name': name,
        'description': description,
        'avatar_key': avatarKey,
        'muse_ids': museIds,
      }),
    );
    final data = _parse(res);
    return ChatRoom.fromJson(data['room']);
  }

  Future<ChatRoom> joinGroupByCode(String codeOrLink) async {
    final res = await _client.post(
      _uri('/api/rooms/join'),
      headers: _headers,
      body: jsonEncode({'invite_code': codeOrLink}),
    );
    final data = _parse(res);
    return ChatRoom.fromJson(data['room']);
  }

  Future<Map<String, dynamic>> resetGroupInviteLink(String roomId) async {
    final res = await _client.post(_uri('/api/rooms/$roomId/reset-invite'), headers: _headers);
    return _parse(res);
  }

  Future<Map<String, dynamic>> inviteMemberToRoom(
    String roomId, {
    required String memberType,
    String? memberId,
    String? username,
  }) async {
    final res = await _client.post(
      _uri('/api/rooms/$roomId/invite-member'),
      headers: _headers,
      body: jsonEncode({
        'member_type': memberType,
        'member_id': ?memberId,
        'username': ?username,
      }),
    );
    return _parse(res);
  }

  Future<void> setRoomMemberRole(String roomId, String userId, String role) async {
    final res = await _client.patch(
      _uri('/api/rooms/$roomId/members/$userId/role'),
      headers: _headers,
      body: jsonEncode({'role': role}),
    );
    _parse(res);
  }

  Future<void> removeRoomMember(String roomId, String memberType, String memberId) async {
    final res = await _client.delete(
      _uri('/api/rooms/$roomId/members/$memberType/$memberId'),
      headers: _headers,
    );
    _parse(res);
  }

  // ---- Messages & Reactions ----
  Future<List<ChatMessage>> fetchMessages(String roomId) async {
    final res = await _client.get(_uri('/api/rooms/$roomId/messages'), headers: _headers);
    final data = _parse(res);
    return (data['messages'] as List).map((e) => ChatMessage.fromJson(e)).toList();
  }

  Future<void> markRoomRead(String roomId) async {
    try {
      await _client.post(_uri('/api/rooms/$roomId/read'), headers: _headers);
    } catch (_) {}
  }

  Future<ChatMessage> sendMessage(
    String roomId,
    String content, {
    List<Map<String, dynamic>> mentions = const [],
    String? replyToId,
  }) async {
    final res = await _client.post(
      _uri('/api/rooms/$roomId/messages'),
      headers: _headers,
      body: jsonEncode({
        'content': content,
        'mentions': mentions,
        'reply_to_id': ?replyToId,
      }),
    );
    final data = _parse(res);
    return ChatMessage.fromJson(data['message']);
  }

  Future<void> toggleReaction(String messageId, String emoji) async {
    final res = await _client.post(
      _uri('/api/messages/$messageId/react'),
      headers: _headers,
      body: jsonEncode({'emoji': emoji}),
    );
    _parse(res);
  }

  Future<ChatMessage> uploadFileToRoom({
    required String roomId,
    required String filename,
    required Uint8List bytes,
    String? caption,
  }) async {
    final req = http.MultipartRequest('POST', _uri('/api/rooms/$roomId/upload'));
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    if (caption != null && caption.trim().isNotEmpty) {
      req.fields['caption'] = caption.trim();
    }
    req.files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    final streamed = await _client.send(req);
    final res = await http.Response.fromStream(streamed);
    final data = _parse(res);
    return ChatMessage.fromJson(data['message']);
  }

  // ---- Vault & Delegations ----
  Future<Map<String, dynamic>> fetchRoomVault(String roomId) async {
    final res = await _client.get(_uri('/api/rooms/$roomId/vault'), headers: _headers);
    return _parse(res);
  }

  Future<void> updateRoomAvatarKey(String roomId, String avatarKey) async {
    final res = await _client.patch(
      _uri('/api/rooms/$roomId'),
      headers: _headers,
      body: jsonEncode({'avatar_key': avatarKey}),
    );
    _parse(res);
  }

  Future<void> uploadRoomAvatar(String roomId, String filename, Uint8List bytes) async {
    final req = http.MultipartRequest('POST', _uri('/api/rooms/$roomId/avatar'));
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    req.files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    final streamed = await _client.send(req);
    final res = await http.Response.fromStream(streamed);
    _parse(res);
  }

  Future<void> setDelegation({
    required String roomId,
    required String museId,
    required String delegateType,
    required String delegateId,
    required bool canCommand,
  }) async {
    final res = await _client.post(
      _uri('/api/rooms/$roomId/delegations'),
      headers: _headers,
      body: jsonEncode({
        'muse_id': museId,
        'delegate_type': delegateType,
        'delegate_id': delegateId,
        'can_command': canCommand,
      }),
    );
    _parse(res);
  }
}
