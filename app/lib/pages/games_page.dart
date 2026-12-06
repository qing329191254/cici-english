import 'package:flutter/material.dart';

import '../models/game_item.dart';
import '../services/game_catalog_service.dart';
import '../theme/app_theme.dart';
import 'games/game_lobby_page.dart';

export '../models/game_item.dart';

class GamesPage extends StatefulWidget {
  const GamesPage({super.key});

  @override
  State<GamesPage> createState() => _GamesPageState();
}

class _GamesPageState extends State<GamesPage> {
  final _catalog = GameCatalogService.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    await _catalog.ensureLoaded(force: force);
    if (mounted) setState(() {});
  }

  void _openGame(BuildContext context, GameItem item) {
    final kind = switch (item.id) {
      'match' => GameLobbyKind.match,
      'blast' => GameLobbyKind.blast,
      _ => null,
    };
    if (kind == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GameLobbyPage(kind: kind, title: item.title),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _catalog.games;
    final left = <GameItem>[];
    final right = <GameItem>[];
    for (var i = 0; i < items.length; i++) {
      (i.isEven ? left : right).add(items[i]);
    }

    return CartoonBackground(
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PageLogoHeader('Games'),
            if (_catalog.isLoading && !_catalog.isLoaded)
              const LinearProgressIndicator(minHeight: 2)
            else if (_catalog.loadError != null && !_catalog.isLoaded)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _catalog.loadError!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _load(force: true),
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        _catalog.isLoading
                            ? '加载中…'
                            : (_catalog.loadError != null
                                ? '暂时无法加载游戏'
                                : '暂无上架游戏'),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: () => _load(force: true),
                      child: SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _GameColumn(
                                items: left,
                                onOpen: (item) => _openGame(context, item),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _GameColumn(
                                items: right,
                                onOpen: (item) => _openGame(context, item),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GameColumn extends StatelessWidget {
  const _GameColumn({required this.items, required this.onOpen});

  final List<GameItem> items;
  final ValueChanged<GameItem> onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final item in items) ...[
          _GameCard(item: item, onOpen: onOpen),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _GameCard extends StatelessWidget {
  const _GameCard({required this.item, required this.onOpen});

  final GameItem item;
  final ValueChanged<GameItem> onOpen;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 0,
      shadowColor: Colors.black12,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onOpen(item),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: item.imageHeight,
              width: double.infinity,
              child: _GameCover(item: item),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1A1A1A),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GameCover extends StatelessWidget {
  const _GameCover({required this.item});

  final GameItem item;

  @override
  Widget build(BuildContext context) {
    // 内置玩法优先本地封面，避免每次打开游戏页都拉远端图（省流量）
    final asset = item.localCoverAsset;
    if (asset != null && asset.isNotEmpty) {
      return Image.asset(
        asset,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _networkOrGradientCover(),
      );
    }
    return _networkOrGradientCover();
  }

  Widget _networkOrGradientCover() {
    final url = item.coverUrl;
    if (url != null && url.isNotEmpty) {
      return Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _gradientCover(),
      );
    }
    return _gradientCover();
  }

  Widget _gradientCover() {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: item.colors,
        ),
      ),
      child: Center(
        child: Icon(item.icon, size: 52, color: Colors.white),
      ),
    );
  }
}
