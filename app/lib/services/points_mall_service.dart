import 'dart:convert';

import 'package:flutter/material.dart';

import '../config/api_config.dart';
import '../models/user_session.dart';
import '../utils/signed_url_cache.dart';
import 'api_http.dart';
import 'auth_service.dart';

enum MallGiftKind { virtual, offline }

enum MallOrderStatus { pending, verified }

class MallGift {
  const MallGift({
    required this.id,
    required this.slug,
    required this.title,
    required this.cost,
    required this.icon,
    required this.kind,
    required this.description,
    this.stock = 0,
    this.iconUrl,
  });

  /// 服务端 gift id（字符串，便于与旧 UI 兼容）
  final String id;
  final String slug;
  final String title;
  final int cost;
  final IconData icon;
  final MallGiftKind kind;
  final String description;
  final int stock;
  /// OSS 签名 URL；为空时 App 回退到本地默认 Icon。
  final String? iconUrl;

  bool get isVirtual => kind == MallGiftKind.virtual;

  bool get hasRemoteIcon =>
      iconUrl != null && iconUrl!.trim().isNotEmpty;

  int get serverId => int.parse(id);
}

class MallOrder {
  const MallOrder({
    required this.id,
    required this.giftId,
    required this.giftTitle,
    required this.cost,
    required this.kind,
    required this.status,
    required this.code,
    required this.createdAt,
  });

  final String id;
  final String giftId;
  final String giftTitle;
  final int cost;
  final MallGiftKind kind;
  final MallOrderStatus status;
  final String code;
  final DateTime createdAt;

  int get serverOrderId => int.parse(id);

  MallOrder copyWith({MallOrderStatus? status}) {
    return MallOrder(
      id: id,
      giftId: giftId,
      giftTitle: giftTitle,
      cost: cost,
      kind: kind,
      status: status ?? this.status,
      code: code,
      createdAt: createdAt,
    );
  }
}

class PointsLedgerEntry {
  const PointsLedgerEntry({
    required this.id,
    required this.title,
    required this.delta,
    required this.timeLabel,
  });

  final int id;
  final String title;
  final int delta;
  final String timeLabel;
}

class PointsLedgerPage {
  const PointsLedgerPage({
    required this.items,
    required this.hasMore,
    required this.offset,
    required this.limit,
  });

  final List<PointsLedgerEntry> items;
  final bool hasMore;
  final int offset;
  final int limit;
}

class MallOrderPage {
  const MallOrderPage({
    required this.items,
    required this.hasMore,
    required this.offset,
    required this.limit,
    required this.pendingCount,
  });

  final List<MallOrder> items;
  final bool hasMore;
  final int offset;
  final int limit;
  final int pendingCount;
}

/// 积分余额与商城数据来自服务端。
class PointsMallService extends ChangeNotifier {
  PointsMallService._();
  static final PointsMallService instance = PointsMallService._();

  final AuthService _auth = AuthService();

  int _balance = 0;
  List<MallGift> _gifts = const [];
  MallOrder? _lastRedeemedOrder;
  var _pendingCount = 0;
  var _mallLoading = false;
  String? _mallError;
  String _lastGiftQuery = '';
  DateTime? _lastGiftsFetchedAt;
  Future<String?>? _inflightRefresh;

  /// 退出 / 换号时 +1；迟到返回的商城数据若代数变了就丢弃。
  int _generation = 0;

  bool get mallLoading => _mallLoading;
  String? get mallError => _mallError;

  List<MallGift> get gifts => List.unmodifiable(_gifts);

  int get balance => _balance;

  /// 列表是否在 [maxAge] 内拉过。
  /// 只做极短去抖（避免连点/重建页狂刷）；后台改价改名会在下次进页很快看到。
  /// 图片不闪靠 [_stableSignedUrl] 复用同路径签名，不靠拉长这个窗口。
  bool giftsFresh({
    String giftQuery = '',
    Duration maxAge = const Duration(seconds: 45),
  }) {
    if (_gifts.isEmpty || _lastGiftsFetchedAt == null) return false;
    if (_lastGiftQuery != giftQuery.trim()) return false;
    return DateTime.now().difference(_lastGiftsFetchedAt!) <= maxAge;
  }

  /// 最近一次兑换成功的订单（弹窗展示用）。
  MallOrder? get lastRedeemedOrder => _lastRedeemedOrder;

  void syncBalanceFromServer(int points) {
    final next = points < 0 ? 0 : points;
    if (_balance == next) return;
    _balance = next;
    notifyListeners();
  }

  void resetLocalState() {
    _generation++;
    _mallLoading = false;
    _balance = 0;
    _gifts = const [];
    _lastRedeemedOrder = null;
    _pendingCount = 0;
    _mallError = null;
    _lastGiftQuery = '';
    _lastGiftsFetchedAt = null;
    _inflightRefresh = null;
    notifyListeners();
  }

  MallGift? giftById(String id) {
    for (final gift in _gifts) {
      if (gift.id == id) return gift;
    }
    return null;
  }

  int pendingCount() => _pendingCount;

  void syncPendingCount(int count) {
    final next = count < 0 ? 0 : count;
    if (_pendingCount == next) return;
    _pendingCount = next;
    notifyListeners();
  }

  Future<String?> refreshFromServer({
    String giftQuery = '',
    bool force = false,
    bool notify = true,
  }) async {
    final query = giftQuery.trim();
    if (!force && giftsFresh(giftQuery: query) && !_mallLoading) {
      return _mallError;
    }
    // 合并并发刷新，避免签名 URL 抖动导致图片缓存雪崩。
    final inflight = _inflightRefresh;
    if (inflight != null) return inflight;

    final future = _refreshFromServerBody(query, notify: notify);
    _inflightRefresh = future;
    try {
      return await future;
    } finally {
      if (identical(_inflightRefresh, future)) {
        _inflightRefresh = null;
      }
    }
  }

  Future<String?> _refreshFromServerBody(
    String giftQuery, {
    bool notify = true,
  }) async {
    final generation = _generation;
    final session = await _auth.restoreSession();
    if (generation != _generation) return null;
    final token = session?.token;
    if (token == null || token.isEmpty) {
      return '请先登录';
    }
    _mallLoading = true;
    _mallError = null;
    // 默认不在开始时 notify：避免打开商城时把底下「我的」整页刷掉。
    String? err;
    try {
      final results = await Future.wait([
        _loadGifts(token, query: giftQuery),
        _refreshPendingCount(token),
      ]);
      if (generation != _generation) return null;
      err = results[0] ?? results[1];
      _mallError = err;
      if (err == null) {
        _lastGiftQuery = giftQuery;
        _lastGiftsFetchedAt = DateTime.now();
      }
    } catch (e) {
      if (generation != _generation) return null;
      err = e.toString();
      _mallError = err;
    } finally {
      if (generation == _generation) {
        _mallLoading = false;
        if (notify) notifyListeners();
      }
    }
    return err;
  }

  /// 积分明细分页（不写入商城全局状态）。
  Future<PointsLedgerPage> fetchLedgerPage({
    int offset = 0,
    int limit = 20,
    String query = '',
  }) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final keyword = query.trim();
    final uri = ApiConfig.uri('/points/ledger').replace(
      queryParameters: {
        'offset': '$offset',
        'limit': '$limit',
        if (keyword.isNotEmpty) 'q': keyword,
      },
    );
    final response = await apiGet(token, uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final raw = jsonDecode(response.body);
    if (raw is! Map<String, dynamic>) {
      return PointsLedgerPage(
        items: const [],
        hasMore: false,
        offset: offset,
        limit: limit,
      );
    }
    final list = raw['items'];
    final items = <PointsLedgerEntry>[];
    if (list is List) {
      for (final item in list) {
        if (item is! Map<String, dynamic>) continue;
        final id = (item['id'] as num?)?.toInt();
        if (id == null) continue;
        final delta = (item['delta'] as num?)?.toInt() ?? 0;
        final title = (item['title'] as String?)?.trim() ?? '积分变动';
        final createdRaw = item['created_at'] as String?;
        final at = createdRaw != null
            ? (DateTime.tryParse(createdRaw) ?? DateTime.now())
            : DateTime.now();
        items.add(
          PointsLedgerEntry(
            id: id,
            title: title,
            delta: delta,
            timeLabel: _formatTime(at),
          ),
        );
      }
    }
    return PointsLedgerPage(
      items: items,
      hasMore: raw['has_more'] == true,
      offset: (raw['offset'] as num?)?.toInt() ?? offset,
      limit: (raw['limit'] as num?)?.toInt() ?? limit,
    );
  }

  Future<String?> _loadGifts(String token, {String query = ''}) async {
    final generation = _generation;
    final keyword = query.trim();
    final uri = ApiConfig.uri('/mall/gifts').replace(
      queryParameters: {
        if (keyword.isNotEmpty) 'q': keyword,
      },
    );
    final response = await apiGet(token, uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return parseApiDetail(response);
    }
    if (generation != _generation) return null;
    final raw = jsonDecode(response.body);
    if (raw is! List) {
      _gifts = const [];
      return '礼品数据格式异常';
    }
    // 旧签名 URL 按「去掉 query 后的路径」复用，避免每次刷新换签名导致 Image 缓存 miss 闪一下。
    final previousById = <String, MallGift>{
      for (final g in _gifts) g.id: g,
    };
    final parsed = <MallGift>[];
    for (final item in raw) {
      // jsonDecode 有时是 Map<dynamic,dynamic>，不能用 is Map<String,dynamic> 直接滤掉。
      if (item is! Map) continue;
      try {
        final gift = _giftFromJson(Map<String, dynamic>.from(item));
        final prev = previousById[gift.id];
        parsed.add(
          prev == null
              ? gift
              : MallGift(
                  id: gift.id,
                  slug: gift.slug,
                  title: gift.title,
                  cost: gift.cost,
                  icon: gift.icon,
                  kind: gift.kind,
                  description: gift.description,
                  stock: gift.stock,
                  iconUrl: SignedUrlCache.preferStable(
                    prev.iconUrl,
                    gift.iconUrl,
                  ),
                ),
        );
      } catch (_) {
        // 单条坏数据跳过，不让整页空白。
      }
    }
    _gifts = parsed;
    _lastGiftQuery = keyword;
    _lastGiftsFetchedAt = DateTime.now();
    return null;
  }

  Future<String?> _refreshPendingCount(String token) async {
    final generation = _generation;
    try {
      final page = await fetchOrdersPage(offset: 0, limit: 1);
      if (generation != _generation) return null;
      _pendingCount = page.pendingCount;
      return null;
    } on ApiHttpException catch (e) {
      return e.message;
    }
  }

  /// 兑换记录分页（不写入全量列表）。
  Future<MallOrderPage> fetchOrdersPage({
    int offset = 0,
    int limit = 20,
    String query = '',
  }) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final keyword = query.trim();
    final uri = ApiConfig.uri('/mall/orders').replace(
      queryParameters: {
        'offset': '$offset',
        'limit': '$limit',
        if (keyword.isNotEmpty) 'q': keyword,
      },
    );
    final response = await apiGet(token, uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final raw = jsonDecode(response.body);
    if (raw is! Map<String, dynamic>) {
      return MallOrderPage(
        items: const [],
        hasMore: false,
        offset: offset,
        limit: limit,
        pendingCount: _pendingCount,
      );
    }
    final list = raw['items'];
    final items = <MallOrder>[];
    if (list is List) {
      for (final item in list) {
        if (item is! Map) continue;
        final order = _orderFromJson(Map<String, dynamic>.from(item));
        if (order != null) items.add(order);
      }
    }
    final pending = (raw['pending_count'] as num?)?.toInt() ?? _pendingCount;
    return MallOrderPage(
      items: items,
      hasMore: raw['has_more'] == true,
      offset: (raw['offset'] as num?)?.toInt() ?? offset,
      limit: (raw['limit'] as num?)?.toInt() ?? limit,
      pendingCount: pending,
    );
  }

  /// 返回 null 表示成功，否则为错误文案。
  Future<String?> redeem(String giftId) async {
    final gift = giftById(giftId);
    if (gift == null) return '商品不存在';
    final generation = _generation;
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      return '请先登录';
    }
    try {
      final response = await apiPost(
        token,
        ApiConfig.uri('/mall/redeem'),
        body: {'gift_id': gift.serverId},
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return parseApiDetail(response);
      }
      if (generation != _generation) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final order = _orderFromJson(data);
      _lastRedeemedOrder = order;
      if (order != null && order.status == MallOrderStatus.pending) {
        _pendingCount += 1;
      }
      // 兑换后库存和余额都变了，两边一起刷新
      final results = await Future.wait<Object?>([
        _loadGifts(token),
        _auth.fetchMe(session!),
      ]);
      if (generation != _generation) return null;
      final me = results[1] as UserSession?;
      if (me != null) {
        syncBalanceFromServer(me.points);
        await _auth.saveSession(me);
      } else {
        _balance = (_balance - gift.cost).clamp(0, 1 << 30);
      }
      notifyListeners();
      return null;
    } on ApiHttpException catch (e) {
      return e.message;
    } catch (_) {
      return '兑换失败，请稍后重试';
    }
  }

  MallGift _giftFromJson(Map<String, dynamic> json) {
    final id = (json['id'] as num?)?.toInt() ?? 0;
    final slug = '${json['slug'] ?? ''}'.trim();
    final kindRaw = '${json['kind'] ?? 'offline'}'.trim().toLowerCase();
    final iconUrl = '${json['icon_url'] ?? ''}'.trim();
    final title = '${json['title'] ?? ''}'.trim();
    final description = '${json['description'] ?? ''}'.trim();
    return MallGift(
      id: '$id',
      slug: slug,
      title: title.isEmpty ? '礼品' : title,
      cost: (json['cost'] as num?)?.toInt() ?? 0,
      icon: _iconForSlug(slug),
      kind: kindRaw == 'virtual' ? MallGiftKind.virtual : MallGiftKind.offline,
      description: description,
      stock: (json['stock'] as num?)?.toInt() ?? 0,
      iconUrl: iconUrl.isNotEmpty ? iconUrl : null,
    );
  }

  MallOrder? _orderFromJson(Map<String, dynamic> json) {
    final id = json['id'] as num?;
    if (id == null) return null;
    final giftId = (json['gift_id'] as num?)?.toInt() ?? 0;
    final kindRaw = (json['kind'] as String?)?.toLowerCase() ?? 'offline';
    final statusRaw = (json['status'] as String?)?.toLowerCase() ?? 'pending';
    final createdRaw = json['created_at'] as String?;
    return MallOrder(
      id: '${id.toInt()}',
      giftId: '$giftId',
      giftTitle: (json['gift_title'] as String?)?.trim() ?? '',
      cost: (json['cost'] as num?)?.toInt() ?? 0,
      kind: kindRaw == 'virtual' ? MallGiftKind.virtual : MallGiftKind.offline,
      status: statusRaw == 'verified'
          ? MallOrderStatus.verified
          : MallOrderStatus.pending,
      code: (json['verify_code'] as String?)?.trim() ?? '',
      createdAt: createdRaw != null
          ? (DateTime.tryParse(createdRaw) ?? DateTime.now())
          : DateTime.now(),
    );
  }

  IconData _iconForSlug(String slug) {
    return switch (slug) {
      'avatar_frame' => Icons.face_retouching_natural_rounded,
      'title_star' => Icons.workspace_premium_rounded,
      'sticker_pack' => Icons.sticky_note_2_rounded,
      'notebook' => Icons.menu_book_rounded,
      'game_boost' => Icons.sports_esports_rounded,
      'stationery' => Icons.edit_rounded,
      _ => Icons.card_giftcard_rounded,
    };
  }

  String _formatTime(DateTime time) {
    final now = DateTime.now();
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    if (now.year == time.year &&
        now.month == time.month &&
        now.day == time.day) {
      return '今天 $hh:$mm';
    }
  return '${time.month}/${time.day} $hh:$mm';
  }
}