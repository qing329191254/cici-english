import 'dart:async';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/points_mall_service.dart';
import '../theme/app_theme.dart';
import '../utils/signed_url_cache.dart';
import '../widgets/app_toast.dart';

/// 学生积分商城（独立页）。
///
/// 已确认：1–4 步不卡死；CartoonCard 内嵌 OutlinedButton 会 ANR。
/// 第 5 步结论：本页用 OutlinedButton 会 ANR（嵌套或单独放均会）。
/// 头卡用软阴影 Container + 自绘描边按钮，不走 OutlinedButton。
class PointsMallPage extends StatefulWidget {
  const PointsMallPage({super.key, required this.onOpenOrders});

  final VoidCallback onOpenOrders;

  @override
  State<PointsMallPage> createState() => _PointsMallPageState();
}

class _PointsMallPageState extends State<PointsMallPage> {
  final _auth = AuthService();
  final _searchCtrl = TextEditingController();
  Timer? _debounce;

  var _loading = true;
  String? _error;
  var _query = '';
  List<_GiftItem> _gifts = const [];
  var _balance = 0;
  var _pending = 0;

  @override
  void initState() {
    super.initState();
    _balance = PointsMallService.instance.balance;
    _pending = PointsMallService.instance.pendingCount();
    // 有内存缓存先铺上，避免空→满突然闪现。
    _gifts = _mapServiceGifts(PointsMallService.instance.gifts);
    _loading = _gifts.isEmpty;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  static List<_GiftItem> _mapServiceGifts(List<MallGift> gifts) {
    return [
      for (final g in gifts)
        _GiftItem(
          id: int.tryParse(g.id) ?? 0,
          title: g.title,
          cost: g.cost,
          description: g.description,
          slug: g.slug,
          iconUrl: g.iconUrl,
        ),
    ].where((e) => e.id > 0).toList();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    setState(() {
      // 已有列表时后台刷新，不要先清空再闪出来。
      if (_gifts.isEmpty) _loading = true;
      _error = null;
    });

    try {
      final session = await _auth.restoreSession();
      final token = session?.token;
      if (token == null || token.isEmpty) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = '请先登录';
          _gifts = const [];
        });
        return;
      }
      _balance = session!.points;

      // 走服务层：短时内复用内存礼品（含签名 URL），避免每次进页换签名导致图片闪。
      final err = await PointsMallService.instance.refreshFromServer(
        giftQuery: _query,
        force: force,
        notify: false,
      );
      if (!mounted) return;

      final nextGifts = _mapServiceGifts(PointsMallService.instance.gifts);
      setState(() {
        _loading = false;
        // 搜索无结果必须清空；未搜索时刷新失败才保留旧列表，避免图片闪空。
        if (nextGifts.isNotEmpty || _query.isNotEmpty) {
          _gifts = nextGifts;
        }
        _pending = PointsMallService.instance.pendingCount();
        _error = err;
      });
      PointsMallService.instance.syncBalanceFromServer(_balance);
    } catch (e, st) {
      debugPrint('PointsMallPage._load failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      final next = value.trim();
      if (next == _query) return;
      _query = next;
      unawaited(_load());
    });
  }

  Future<void> _openGift(_GiftItem gift, int index) async {
    final mallGift =
        PointsMallService.instance.giftById('${gift.id}') ??
        MallGift(
          id: '${gift.id}',
          slug: gift.slug,
          title: gift.title,
          cost: gift.cost,
          icon: _iconForSlug(gift.slug),
          kind: MallGiftKind.offline,
          description: gift.description,
          iconUrl: gift.iconUrl,
        );
    final iconUrl = (mallGift.iconUrl ?? gift.iconUrl)?.trim();
    // 确认后到服务器返回之间，防止网络慢时再次触发兑换
    var redeeming = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        final enough = _balance >= mallGift.cost;
        final colors = index.isEven
            ? const [Color(0xFFF5C0D4), Color(0xFFF07A9F)]
            : const [Color(0xFFC4A8F0), Color(0xFF5B84EA)];
        return StatefulBuilder(
          builder: (ctx, setSheetState) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _GiftIconThumb(
                        iconUrl: iconUrl,
                        slug: gift.slug,
                        colors: colors,
                        size: 56,
                        iconSize: 28,
                        borderRadius: 16,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          mallGift.title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    mallGift.description,
                    style: const TextStyle(color: AppTheme.muted, height: 1.45),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text(
                        '${mallGift.cost} 积分',
                        style: const TextStyle(
                          color: AppTheme.accentOrange,
                          fontWeight: FontWeight.w800,
                          fontSize: 20,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '余额 $_balance',
                        style: TextStyle(
                          color: enough
                              ? AppTheme.muted
                              : const Color(0xFFF07A9F),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: FilledButton(
                      onPressed: redeeming
                          ? null
                          : () async {
                              if (!enough) {
                                AppToast.show(ctx, '积分不足');
                                return;
                              }
                              final confirm = await showDialog<bool>(
                                context: ctx,
                                builder: (dialogCtx) => Dialog(
                                  backgroundColor: Colors.white,
                                  elevation: 0,
                                  insetPadding: const EdgeInsets.symmetric(
                                    horizontal: 36,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      24,
                                      28,
                                      24,
                                      24,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Text(
                                          '确认兑换',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w800,
                                            color: AppTheme.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          '将花费 ${mallGift.cost} 积分兑换「${mallGift.title}」。\n兑换后不可撤销。',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.muted,
                                            height: 1.45,
                                          ),
                                        ),
                                        const SizedBox(height: 24),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: SizedBox(
                                                height: 46,
                                                child: OutlinedButton(
                                                  onPressed: () =>
                                                      Navigator.pop(
                                                        dialogCtx,
                                                        true,
                                                      ),
                                                  style: OutlinedButton.styleFrom(
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            999,
                                                          ),
                                                    ),
                                                  ),
                                                  child: const Text('确认兑换'),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: SizedBox(
                                                height: 46,
                                                child: FilledButton(
                                                  onPressed: () =>
                                                      Navigator.pop(
                                                        dialogCtx,
                                                        false,
                                                      ),
                                                  style: FilledButton.styleFrom(
                                                    backgroundColor:
                                                        AppTheme.primary,
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            999,
                                                          ),
                                                    ),
                                                  ),
                                                  child: const Text('再想想'),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                              if (confirm != true || !ctx.mounted) return;
                              if (redeeming) return;
                              setSheetState(() => redeeming = true);
                              try {
                                await PointsMallService.instance
                                    .refreshFromServer(
                                      force: true,
                                      notify: false,
                                    );
                                final err = await PointsMallService.instance
                                    .redeem(mallGift.id);
                                if (!ctx.mounted) return;
                                if (err != null) {
                                  AppToast.show(ctx, err);
                                  return;
                                }
                                Navigator.pop(ctx);
                                if (mounted) {
                                  setState(
                                    () => _balance =
                                        PointsMallService.instance.balance,
                                  );
                                  widget.onOpenOrders();
                                }
                              } finally {
                                if (ctx.mounted) {
                                  setSheetState(() => redeeming = false);
                                }
                              }
                            },
                      child: Text(
                        redeeming ? '兑换中…' : (enough ? '立即兑换' : '积分不足'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);

    // CartoonBackground 内是 Stack；外包 SizedBox.expand，避免内容区被收成 0 高。
    return Material(
      color: Colors.transparent,
      child: SizedBox(
        width: media.size.width,
        height: media.size.height,
        child: CartoonBackground(
          child: SizedBox.expand(
            child: Padding(
              padding: EdgeInsets.only(
                top: media.padding.top,
                bottom: media.padding.bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: kToolbarHeight,
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.maybePop(context),
                          icon: const Icon(Icons.arrow_back_rounded),
                        ),
                        const Expanded(
                          child: Text(
                            '积分商城',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: _HeaderCard(
                      balance: _balance,
                      pending: _pending,
                      onOpenOrders: widget.onOpenOrders,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: _MallSearchField(
                      controller: _searchCtrl,
                      onChanged: _onSearch,
                      onClear: () {
                        _debounce?.cancel();
                        _searchCtrl.clear();
                        if (_query.isEmpty) return;
                        _query = '';
                        unawaited(_load());
                      },
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          color: Color(0xFFF07A9F),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      switchInCurve: Curves.easeOut,
                      switchOutCurve: Curves.easeIn,
                      child: _buildGiftList(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGiftList() {
    if (_loading && _gifts.isEmpty) {
      return const Center(
        key: ValueKey('mall-loading'),
        child: CircularProgressIndicator(),
      );
    }
    if (_gifts.isEmpty) {
      return Center(
        key: const ValueKey('mall-empty'),
        child: Text(
          _query.isEmpty ? '暂无可兑换礼品' : '没有匹配的礼品',
          style: const TextStyle(
            color: AppTheme.muted,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    // GridView.builder 只构建可见卡，避免 Column 一次挂满导致卡顿。
    // key 只跟搜索词走，勿绑 length，刷新列表时不要整表重建导致图片重解码。
    return GridView.builder(
      key: ValueKey('mall-grid-$_query'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.72,
      ),
      itemCount: _gifts.length,
      itemBuilder: (context, i) {
        final gift = _gifts[i];
        return _GiftCard(
          key: ValueKey('gift-${gift.id}'),
          gift: gift,
          colorIndex: i,
          onTap: () => _openGift(gift, i),
        );
      },
    );
  }
}

class _GiftItem {
  const _GiftItem({
    required this.id,
    required this.title,
    required this.cost,
    required this.description,
    required this.slug,
    this.iconUrl,
  });

  final int id;
  final String title;
  final int cost;
  final String description;
  final String slug;
  final String? iconUrl;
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

/// 优先展示后台 OSS 图标；无图或加载失败时回退到本地 Material Icon。
class _GiftIconThumb extends StatelessWidget {
  const _GiftIconThumb({
    required this.iconUrl,
    required this.slug,
    required this.colors,
    required this.size,
    required this.iconSize,
    required this.borderRadius,
    this.expandWidth = false,
  });

  final String? iconUrl;
  final String slug;
  final List<Color> colors;
  final double size;
  final double iconSize;
  final double borderRadius;
  final bool expandWidth;

  @override
  Widget build(BuildContext context) {
    final url = SignedUrlCache.stabilize(iconUrl) ?? '';
    final radius = BorderRadius.circular(borderRadius);
    return ClipRRect(
      borderRadius: radius,
      child: Container(
        height: size,
        width: expandWidth ? double.infinity : size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(colors: colors),
        ),
        child: url.isEmpty
            ? _fallbackIcon()
            : Image.network(
                url,
                fit: BoxFit.cover,
                width: expandWidth ? double.infinity : size,
                height: size,
                // 同图换签名 URL 时保留上一帧，避免空白闪一下。
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                errorBuilder: (context, error, stackTrace) => _fallbackIcon(),
                frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                  if (wasSynchronouslyLoaded || frame != null) return child;
                  // 缓存未命中时先铺渐变底（外层已有），不要再叠一层占位闪动。
                  return const SizedBox.expand();
                },
              ),
      ),
    );
  }

  Widget _fallbackIcon() {
    return Icon(_iconForSlug(slug), color: Colors.white, size: iconSize);
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.balance,
    required this.pending,
    required this.onOpenOrders,
  });

  final int balance;
  final int pending;
  final VoidCallback onOpenOrders;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF5B84EA).withValues(alpha: 0.08),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '我的积分',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$balance',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 28,
                    color: AppTheme.accentOrange,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  '虚拟奖品即时到账 · 实物找老师领取',
                  style: TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          // 自绘描边按钮：视觉接近 OutlinedButton，但不走 Material Button 路径。
          GestureDetector(
            onTap: onOpenOrders,
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppTheme.primary, width: 1),
              ),
              child: Text(
                pending > 0 ? '我的兑换($pending)' : '我的兑换',
                style: const TextStyle(
                  color: AppTheme.primary,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 对齐「我的」页 `_RecordSearchField` 观感。
class _MallSearchField extends StatelessWidget {
  const _MallSearchField({
    required this.controller,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        return TextField(
          controller: controller,
          onChanged: onChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: '搜索礼品',
            filled: true,
            fillColor: const Color(0xFFEAF2FF),
            prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.muted),
            suffixIcon: value.text.trim().isEmpty
                ? null
                : IconButton(
                    onPressed: onClear,
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppTheme.muted,
                    ),
                  ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
        );
      },
    );
  }
}

class _GiftCard extends StatelessWidget {
  const _GiftCard({
    super.key,
    required this.gift,
    required this.colorIndex,
    required this.onTap,
  });

  final _GiftItem gift;
  final int colorIndex;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = colorIndex.isEven
        ? const [Color(0xFFF5C0D4), Color(0xFFF07A9F)]
        : const [Color(0xFFC4A8F0), Color(0xFF5B84EA)];

    return CartoonCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _GiftIconThumb(
            iconUrl: gift.iconUrl,
            slug: gift.slug,
            colors: colors,
            size: 96,
            iconSize: 42,
            borderRadius: 16,
            expandWidth: true,
          ),
          const SizedBox(height: 10),
          Text(
            gift.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            '${gift.cost} 积分',
            style: const TextStyle(
              color: AppTheme.accentOrange,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            '兑换后待发放',
            style: TextStyle(
              color: AppTheme.muted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
