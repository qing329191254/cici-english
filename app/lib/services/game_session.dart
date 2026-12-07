import 'package:flutter/foundation.dart';

import '../models/game_room.dart';
import '../models/online_user.dart';
import 'game_socket_service.dart';

typedef GameSessionHandler = void Function(Map<String, dynamic> message);

/// 联机房间的单一真相源：房间快照、进出局、再来一局、解散。
/// UI 只渲染 + 发意图；不要在各页面各自维护一套 status / socket 分支。
class GameSession extends ChangeNotifier {
  GameSession({
    required this.localUserId,
    required GameRoomSnapshot initialRoom,
  }) : room = initialRoom;

  final int localUserId;
  final _socket = GameSocketService.instance;
  final _gameHandlers = <GameSessionHandler>[];

  GameRoomSnapshot room;
  var inGame = false;
  var left = false;
  var pendingClose = false;
  var starting = false;

  /// 每次 room.start 递增；房间页用它决定是否 push 局内页，局内页用它做再来一局
  var roundSeq = 0;
  Map<String, dynamic>? lastBlastState;
  String? lastToast;
  String? closeTip;

  bool get isHost => room.hostId == localUserId;
  String get roomId => room.id;
  String get gameKey => room.gameKey;
  bool get isBlast => gameKey == 'blast';
  bool get isMatch => gameKey == 'match';

  List<RoomMember> members({
    int maxPlayers = 4,
    String? localAvatarUrl,
    String? localAvatarPath,
  }) {
    final slots = List<RoomMember?>.filled(maxPlayers, null);
    for (final m in room.members) {
      if (m.seatIndex < 0 || m.seatIndex >= maxPlayers) continue;
      slots[m.seatIndex] = m.toRoomMember(
        localUserId: localUserId,
        localAvatarUrl: localAvatarUrl,
        localAvatarPath: localAvatarPath,
      );
    }
    return slots.whereType<RoomMember>().toList(growable: false);
  }

  void attach() {
    _socket.addHandler(_onSocket);
  }

  void detach({bool sendLeave = true}) {
    _socket.removeHandler(_onSocket);
    _gameHandlers.clear();
    if (sendLeave && !left) {
      left = true;
      _socket.send({'type': 'room.leave', 'room_id': room.id});
    }
  }

  void addGameHandler(GameSessionHandler handler) => _gameHandlers.add(handler);

  void removeGameHandler(GameSessionHandler handler) =>
      _gameHandlers.remove(handler);

  String? takeToast() {
    final t = lastToast;
    lastToast = null;
    return t;
  }

  void _toast(String message) {
    lastToast = message;
    notifyListeners();
  }

  void _forwardToGame(Map<String, dynamic> msg) {
    for (final h in List<GameSessionHandler>.from(_gameHandlers)) {
      h(msg);
    }
  }

  void _onSocket(Map<String, dynamic> msg) {
    final type = msg['type'] as String? ?? '';
    switch (type) {
      case 'room.state':
        _applyRoom(msg['room']);
        return;
      case 'room.start':
        _onRoomStart(msg);
        return;
      case 'room.result':
        if ((msg['room_id'] as String?) != room.id) return;
        _applyRoom(msg['room']);
        _forwardToGame(msg);
        return;
      case 'room.invite_sent':
        _toast('邀请已发送');
        return;
      case 'room.declined':
        final name = (msg['nickname'] as String?)?.trim() ?? '对方';
        _toast('$name 拒绝了邀请');
        return;
      case 'room.kicked':
      case 'room.closed':
        if ((msg['room_id'] as String?) != room.id) return;
        left = true;
        closeTip = type == 'room.kicked' ? '你已被移出房间' : '房间已解散';
        if (inGame) {
          pendingClose = true;
          _forwardToGame(msg);
        }
        notifyListeners();
        return;
      case 'blast.state':
      case 'blast.shot_reject':
      case 'match.progress':
        if ((msg['room_id'] as String?) != room.id) return;
        _forwardToGame(msg);
        return;
      case 'error':
        final detail = (msg['detail'] as String?)?.trim();
        if (detail != null && detail.isNotEmpty) _toast(detail);
        return;
    }
  }

  void _applyRoom(dynamic raw) {
    if (raw is! Map<String, dynamic>) return;
    final next = GameRoomSnapshot.fromJson(raw);
    if (next.id != room.id && room.id.isNotEmpty) return;
    room = next;
    notifyListeners();
  }

  void _onRoomStart(Map<String, dynamic> msg) {
    final raw = msg['room'];
    if (raw is! Map<String, dynamic>) return;
    final next = GameRoomSnapshot.fromJson(raw);
    if (next.id != room.id) return;
    room = next;
    final blast = msg['blast'];
    lastBlastState = blast is Map<String, dynamic> ? blast : null;
    roundSeq++;
    starting = false;
    if (inGame) {
      // 局内再来一局：只转发给游戏页重启，不重复 push
      _forwardToGame(msg);
    }
    notifyListeners();
  }

  void requestStart() {
    if (!isHost) {
      _toast('等待房主开始');
      return;
    }
    if (starting) return;
    starting = true;
    notifyListeners();
    _socket.send({'type': 'room.start', 'room_id': room.id});
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (!starting) return;
      starting = false;
      notifyListeners();
    });
  }

  void requestRematch() {
    if (!isHost) {
      _toast('等待房主再来一局');
      return;
    }
    _socket.send({'type': 'room.start', 'room_id': room.id});
  }

  void invite(int targetUserId) {
    _socket.send({
      'type': 'room.invite',
      'room_id': room.id,
      'target_user_id': targetUserId,
    });
  }

  void kick(int targetUserId) {
    if (!isHost) return;
    _socket.send({
      'type': 'room.kick',
      'room_id': room.id,
      'target_user_id': targetUserId,
    });
  }

  void markEnteredGame() {
    inGame = true;
    notifyListeners();
  }

  void markLeftGame() {
    inGame = false;
    if (!left && isHost && room.status == 'finished') {
      _socket.send({'type': 'room.return_lobby', 'room_id': room.id});
    }
    notifyListeners();
  }

  void sendMatchFinish({required int elapsedMs, required int moves}) {
    _socket.send({
      'type': 'match.finish',
      'room_id': room.id,
      'elapsed_ms': elapsedMs,
      'moves': moves,
    });
  }

  void sendBlastShot(String wordId) {
    _socket.send({
      'type': 'blast.shot',
      'room_id': room.id,
      'word_id': wordId,
    });
  }
}
