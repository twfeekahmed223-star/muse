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

  static const _kServerUrl = 'muse_railway_server_url';
  static const _kGoogleClientId = 'muse_google_web_client_id';
  static const _kToken = 'muse_auth_token';

  String serverUrl = AppConfig.fallbackServerUrl;
  String googleWebClientId = AppConfig.defaultGoogleWebClientId;
  String? token;
  AppUser? currentUser;
  ServerRegionInfo? lastRegionInfo;

  final http.Client _client = http.Client();

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString(_kServerUrl);
    if (savedUrl != null &&
        savedUrl.trim().isNotEmpty &&
        !savedUrl.contains('10.0.2.2') &&
        !savedUrl.contains('localhost')) {
      serverUrl = savedUrl.trim().replaceAll(RegExp(r'/+$'), '');
    } else {
      serverUrl = AppConfig.fallbackServerUrl;
    }
    final savedGoogleId = prefs.getString(_kGoogleClientId);
    if (savedGoogleId != null && savedGoogleId.trim().isNotEmpty) {
      googleWebClientId = savedGoogleId.trim();
    } else {
      googleWebClientId = AppConfig.defaultGoogleWebClientId;
    }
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

  Future<void> saveServerConfig({
    required String newServerUrl,
    String? newGoogleWebClientId,
  }) async {
    serverUrl = newServerUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (newGoogleWebClientId != null) {
      googleWebClientId = newGoogleWebClientId.trim();
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kServerUrl, serverUrl);
    await prefs.setString(_kGoogleClientId, googleWebClientId);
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

  // ---- Railway US Region Status ----
  Future<ServerRegionInfo> checkServerRegion() async {
    final sw = Stopwatch()..start();
    final res = await _client.get(_uri('/api/system/region'), headers: _headers);
    sw.stop();
    final data = _parse(res);
    lastRegionInfo = ServerRegionInfo.fromJson(data, latencyMs: sw.elapsedMilliseconds);
    return lastRegionInfo!;
  }

  // ---- Auth (Google Sign-In + Password) ----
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
      throw Exception(
        'لم يتم الحصول على Google ID Token — تأكد من إضافة Google Web Client ID في إعدادات السيرفر أو Google Cloud Console',
      );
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

  // ---- Admin Users Database Dashboard ----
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

  // ---- Muses ----
  Future<List<MuseAgent>> fetchMuses() async {
    final res = await _client.get(_uri('/api/muses'), headers: _headers);
    final data = _parse(res);
    return (data['muses'] as List).map((e) => MuseAgent.fromJson(e)).toList();
  }

  Future<Map<String, dynamic>> createMuse({
    required String name,
    required String rolePrompt,
    required String avatarEmoji,
  }) async {
    final res = await _client.post(
      _uri('/api/muses'),
      headers: _headers,
      body: jsonEncode({
        'name': name,
        'role_prompt': rolePrompt,
        'avatar_emoji': avatarEmoji,
      }),
    );
    return _parse(res);
  }

  Future<Map<String, dynamic>> fetchPairingPrompt(String museId) async {
    final res = await _client.get(_uri('/api/muses/$museId/pairing-prompt'), headers: _headers);
    return _parse(res);
  }

  Future<void> toggleMuseSimulator(String museId, bool enable) async {
    final res = await _client.post(
      _uri('/api/muses/$museId/simulate'),
      headers: _headers,
      body: jsonEncode({'enable': enable}),
    );
    _parse(res);
  }

  // ---- Rooms & Groups ----
  Future<List<ChatRoom>> fetchRooms() async {
    final res = await _client.get(_uri('/api/rooms'), headers: _headers);
    final data = _parse(res);
    return (data['rooms'] as List).map((e) => ChatRoom.fromJson(e)).toList();
  }

  Future<ChatRoom> createGroup({
    required String name,
    required String description,
    required String avatarEmoji,
    List<String> museIds = const [],
  }) async {
    final res = await _client.post(
      _uri('/api/rooms/group'),
      headers: _headers,
      body: jsonEncode({
        'name': name,
        'description': description,
        'avatar_emoji': avatarEmoji,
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

  Future<void> inviteMemberToRoom(String roomId, {required String memberType, String? memberId, String? username}) async {
    final res = await _client.post(
      _uri('/api/rooms/$roomId/invite-member'),
      headers: _headers,
      body: jsonEncode({
        'member_type': memberType,
        'member_id': ?memberId,
        'username': ?username,
      }),
    );
    _parse(res);
  }

  // ---- Messages & Reactions ----
  Future<List<ChatMessage>> fetchMessages(String roomId) async {
    final res = await _client.get(_uri('/api/rooms/$roomId/messages'), headers: _headers);
    final data = _parse(res);
    return (data['messages'] as List).map((e) => ChatMessage.fromJson(e)).toList();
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

  // ---- Vault, Delegations & Linked Accounts ----
  Future<Map<String, dynamic>> fetchRoomVault(String roomId) async {
    final res = await _client.get(_uri('/api/rooms/$roomId/vault'), headers: _headers);
    return _parse(res);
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

  Future<void> addLinkedAccount({
    required String provider,
    required String label,
    required String handle,
    String? roomId,
  }) async {
    final res = await _client.post(
      _uri('/api/linked-accounts'),
      headers: _headers,
      body: jsonEncode({
        'provider': provider,
        'account_label': label,
        'account_handle': handle,
        'room_id': ?roomId,
      }),
    );
    _parse(res);
  }

  Future<void> deleteLinkedAccount(String id) async {
    final res = await _client.delete(_uri('/api/linked-accounts/$id'), headers: _headers);
    _parse(res);
  }
}
