import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/api_config.dart';
import 'auth_service.dart';

typedef GameSocketHandler = void Function(Map<String, dynamic> message);

class GameSocketService extends ChangeNotifier {
  GameSocketService._();
  static final GameSocketService instance = GameSocketService._();

  final AuthService _auth = AuthService();
  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _ping;
  final _handlers = <GameSocketHandler>[];
  var _connecting = false;
  var connected = false;
  /// 当前连接所用 token；切账号后必须与会话不一致时强制重连
  String? _authToken;

  void addHandler(GameSocketHandler handler) => _handlers.add(handler);

  void removeHandler(GameSocketHandler handler) => _handlers.remove(handler);

  Uri _wsUri(String token) {
    final httpUri = ApiConfig.uri('/ws/games');
    final scheme = httpUri.scheme == 'https' ? 'wss' : 'ws';
    return httpUri.replace(scheme: scheme, queryParameters: {'token': token});
  }

  /// 保证以「当前登录账号」连着游戏 WS。
  /// 同机切号时旧连接不会自动失效，必须对比 token，否则会以旧用户身份建房。
  Future<void> ensureConnected({bool force = false}) async {
    if (_connecting) return;
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      await disconnect();
      return;
    }
    if (!force && connected && _authToken == token) return;

    _connecting = true;
    try {
      await _open(token);
    } finally {
      _connecting = false;
    }
  }

  Future<void> _open(String token) async {
    await disconnect();
    final channel = WebSocketChannel.connect(_wsUri(token));
    _channel = channel;
    _authToken = token;
    connected = true;
    notifyListeners();
    _sub = channel.stream.listen(
      (raw) {
        try {
          final decoded = jsonDecode(raw as String);
          if (decoded is Map<String, dynamic>) {
            for (final h in List<GameSocketHandler>.from(_handlers)) {
              h(decoded);
            }
          }
        } catch (_) {}
      },
      onDone: () {
        connected = false;
        _authToken = null;
        notifyListeners();
      },
      onError: (_) {
        connected = false;
        _authToken = null;
        notifyListeners();
      },
    );
    _ping?.cancel();
    _ping = Timer.periodic(const Duration(seconds: 20), (_) {
      send({'type': 'ping'});
    });
  }

  Future<void> disconnect() async {
    _ping?.cancel();
    _ping = null;
    await _sub?.cancel();
    _sub = null;
    try {
      await _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    _authToken = null;
    connected = false;
  }

  void send(Map<String, dynamic> message) {
    final channel = _channel;
    if (channel == null || !connected) {
      // 弱网/回前台时先重连再补发，避免「点了没反应」
      ensureConnected().then((_) {
        final c = _channel;
        if (c == null || !connected) return;
        c.sink.add(jsonEncode(message));
      });
      return;
    }
    channel.sink.add(jsonEncode(message));
  }

  Future<Map<String, dynamic>?> request(
    Map<String, dynamic> message, {
    required bool Function(Map<String, dynamic> msg) match,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    await ensureConnected();
    final completer = Completer<Map<String, dynamic>?>();
    late GameSocketHandler handler;
    handler = (msg) {
      if (!match(msg)) return;
      if (!completer.isCompleted) completer.complete(msg);
    };
    addHandler(handler);
    send(message);
    try {
      return await completer.future.timeout(timeout, onTimeout: () => null);
    } finally {
      removeHandler(handler);
    }
  }
}
