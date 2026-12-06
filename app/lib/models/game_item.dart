import 'package:flutter/material.dart';

class GameItem {
  const GameItem({
    required this.id,
    required this.title,
    required this.imageHeight,
    required this.colors,
    required this.icon,
    this.coverUrl,
    this.localCoverAsset,
  });

  final String id;
  final String title;
  final double imageHeight;
  final List<Color> colors;
  final IconData icon;
  final String? coverUrl;
  /// 本地兜底封面（远端 OSS 失败时使用）
  final String? localCoverAsset;
}

/// 本地内置玩法路由表。远端目录按 id 合并名称 / 封面 / 排序。
const demoGames = <GameItem>[
  GameItem(
    id: 'match',
    title: 'Matchy 对对碰',
    imageHeight: 210,
    colors: [Color(0xFFF0B060), Color(0xFFF08A68)],
    icon: Icons.grid_view_rounded,
    localCoverAsset: 'assets/games/match.jpg',
  ),
  GameItem(
    id: 'blast',
    title: '星词突击',
    imageHeight: 230,
    colors: [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
    icon: Icons.rocket_launch_rounded,
    localCoverAsset: 'assets/games/blast.jpg',
  ),
];
