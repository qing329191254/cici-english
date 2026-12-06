import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/game_item.dart';
import 'auth_service.dart';

class GameCatalogService {
  GameCatalogService._();
  static final GameCatalogService instance = GameCatalogService._();

  final AuthService _auth = AuthService();
  var _loaded = false;
  var _loading = false;
  String? _loadError;
  List<GameItem> games = const [];

  bool get isLoaded => _loaded;
  bool get isLoading => _loading;
  String? get loadError => _loadError;

  Future<void> ensureLoaded({bool force = false}) async {
    if (_loaded && !force) return;
    if (_loading) return;
    _loading = true;
    _loadError = null;
    try {
      final session = await _auth.restoreSession();
      final token = session?.token;
      if (token == null || token.isEmpty) {
        _failLoad('请先登录后再加载游戏');
        return;
      }

      final response = await http
          .get(
            ApiConfig.uri('/games'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode == 401) {
        _failLoad('登录已过期，请重新登录');
        return;
      }
      if (response.statusCode == 429 ||
          response.statusCode == 502 ||
          response.statusCode == 503) {
        _failLoad('服务器繁忙，请稍后重试');
        return;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _failLoad('游戏目录加载失败，请稍后重试');
        return;
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        _failLoad('游戏目录格式异常');
        return;
      }

      final merged = <GameItem>[];
      for (final item in decoded) {
        if (item is! Map<String, dynamic>) continue;
        final key = (item['key'] as String?)?.trim() ?? '';
        if (key.isEmpty) continue;
        final local = _localByKey(key);
        if (local == null) continue; // 未知玩法：无客户端页面则忽略

        final title = (item['title'] as String?)?.trim();
        final coverUrl = (item['cover_url'] as String?)?.trim();
        merged.add(
          GameItem(
            id: local.id,
            title: (title != null && title.isNotEmpty) ? title : local.title,
            imageHeight: local.imageHeight,
            colors: local.colors,
            icon: local.icon,
            coverUrl:
                (coverUrl != null && coverUrl.isNotEmpty) ? coverUrl : null,
            localCoverAsset: local.localCoverAsset,
          ),
        );
      }

      // 远端成功但空列表：尊重下架（两款都下架）
      games = merged;
      _loaded = true;
      _loadError = null;
    } catch (_) {
      _failLoad('无法连接服务器，请检查网络');
    } finally {
      _loading = false;
    }
  }

  void _failLoad(String message) {
    if (_loaded) {
      // 已有成功数据时保留目录，只记录错误供重试提示
      _loadError = message;
      return;
    }
    _loaded = false;
    _loadError = message;
    games = const [];
  }

  static GameItem? _localByKey(String key) {
    for (final g in demoGames) {
      if (g.id == key) return g;
    }
    return null;
  }
}
