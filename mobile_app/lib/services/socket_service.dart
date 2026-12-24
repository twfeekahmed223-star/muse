import 'dart:async';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../models/models.dart';
import 'api_service.dart';

class SocketService {
  SocketService._();
  static final SocketService instance = SocketService._();

  io.Socket? _socket;
  bool isConnected = false;

  final _messageCtrl = StreamController<ChatMessage>.broadcast();
  final _statusCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _reactionCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _roomUpdateCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _museStatusCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _typingCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _memberJoinedCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _inviteCtrl = StreamController<Map<String, dynamic>>.broadcast();

  Stream<ChatMessage> get onNewMessage => _messageCtrl.stream;
  Stream<Map<String, dynamic>> get onMessageStatusUpdated => _statusCtrl.stream;
  Stream<Map<String, dynamic>> get onReactionUpdated => _reactionCtrl.stream;
  Stream<Map<String, dynamic>> get onRoomUpdated => _roomUpdateCtrl.stream;
  Stream<Map<String, dynamic>> get onMuseStatusChanged => _museStatusCtrl.stream;
  Stream<Map<String, dynamic>> get onTyping => _typingCtrl.stream;
  Stream<Map<String, dynamic>> get onMemberJoined => _memberJoinedCtrl.stream;
  Stream<Map<String, dynamic>> get onInviteReceived => _inviteCtrl.stream;

  void connect() {
    disconnect();
    final api = ApiService.instance;
    if (api.token == null || api.token!.isEmpty) return;

    _socket = io.io(
      api.serverUrl,
      io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .setAuth({'token': api.token})
          .enableAutoConnect()
          .enableReconnection()
          .build(),
    );

    _socket!.onConnect((_) => isConnected = true);
    _socket!.onDisconnect((_) => isConnected = false);

    _socket!.on('new_message', (data) {
      if (data is Map) _messageCtrl.add(ChatMessage.fromJson(Map<String, dynamic>.from(data)));
    });
    _socket!.on('message_status_updated', (data) {
      if (data is Map) _statusCtrl.add(Map<String, dynamic>.from(data));
    });
    _socket!.on('reaction_updated', (data) {
      if (data is Map) _reactionCtrl.add(Map<String, dynamic>.from(data));
    });
    _socket!.on('room_updated', (data) {
      if (data is Map) _roomUpdateCtrl.add(Map<String, dynamic>.from(data));
    });
    _socket!.on('muse_status_changed', (data) {
      if (data is Map) _museStatusCtrl.add(Map<String, dynamic>.from(data));
    });
    _socket!.on('typing_status', (data) {
      if (data is Map) _typingCtrl.add(Map<String, dynamic>.from(data));
    });
    _socket!.on('member_joined', (data) {
      if (data is Map) _memberJoinedCtrl.add(Map<String, dynamic>.from(data));
    });
    _socket!.on('invite_received', (data) {
      if (data is Map) _inviteCtrl.add(Map<String, dynamic>.from(data));
    });
  }

  void joinRoom(String roomId) {
    _socket?.emit('join_room', roomId);
  }

  void disconnect() {
    _socket?.dispose();
    _socket = null;
    isConnected = false;
  }
}
