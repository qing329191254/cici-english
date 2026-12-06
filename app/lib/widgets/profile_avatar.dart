import 'dart:io';

import 'package:flutter/material.dart';

import '../models/avatar_preset.dart';

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.avatarId,
    this.avatarPath,
    this.avatarUrl,
    this.size = 64,
    this.onTap,
  });

  final String? avatarId;
  final String? avatarPath;
  final String? avatarUrl;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final preset = avatarPresetById(avatarId);
    final url = avatarUrl?.trim();
    final hasNetwork = url != null && url.isNotEmpty;
    final path = avatarPath?.trim();
    final hasFile =
        !hasNetwork && path != null && path.isNotEmpty && File(path).existsSync();
    final hasImage = hasNetwork || hasFile;
    final radius = size * 0.34;

    final child = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: hasImage ? null : LinearGradient(colors: preset.colors),
        image: hasNetwork
            ? DecorationImage(
                image: NetworkImage(url),
                fit: BoxFit.cover,
              )
            : hasFile
                ? DecorationImage(
                    image: FileImage(File(path)),
                    fit: BoxFit.cover,
                  )
                : null,
      ),
      child: hasImage
          ? null
          : Icon(preset.icon, color: Colors.white, size: size * 0.5),
    );

    if (onTap == null) return child;
    return GestureDetector(onTap: onTap, child: child);
  }
}
