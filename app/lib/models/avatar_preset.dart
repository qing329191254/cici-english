import 'package:flutter/material.dart';

class AvatarPreset {
  const AvatarPreset({
    required this.id,
    required this.icon,
    required this.colors,
  });

  final String id;
  final IconData icon;
  final List<Color> colors;
}

const avatarPresets = <AvatarPreset>[
  AvatarPreset(
    id: 'face_blue',
    icon: Icons.face_rounded,
    colors: [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
  ),
  AvatarPreset(
    id: 'face_orange',
    icon: Icons.emoji_emotions_rounded,
    colors: [Color(0xFFF0B060), Color(0xFFF08A68)],
  ),
  AvatarPreset(
    id: 'face_pink',
    icon: Icons.favorite_rounded,
    colors: [Color(0xFFF5C0D4), Color(0xFFF07A9F)],
  ),
  AvatarPreset(
    id: 'face_mint',
    icon: Icons.pets_rounded,
    colors: [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
  ),
  AvatarPreset(
    id: 'face_purple',
    icon: Icons.auto_awesome_rounded,
    colors: [Color(0xFFC4A8F0), Color(0xFF9B7AE8)],
  ),
  AvatarPreset(
    id: 'face_school',
    icon: Icons.school_rounded,
    colors: [Color(0xFFF5C78A), Color(0xFFF0A85C)],
  ),
];

AvatarPreset avatarPresetById(String? id) {
  if (id == null || id.isEmpty) return avatarPresets.first;
  return avatarPresets.firstWhere(
    (a) => a.id == id,
    orElse: () => avatarPresets.first,
  );
}
