import 'dart:io';

import 'package:flutter/material.dart';

import '../models/avatar_preset.dart';
import '../utils/signed_url_cache.dart';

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
    final url = SignedUrlCache.stabilize(avatarUrl);
    final hasNetwork = url != null && url.isNotEmpty;
    final path = avatarPath?.trim();
    final hasFile =
        !hasNetwork && path != null && path.isNotEmpty && File(path).existsSync();
    final hasImage = hasNetwork || hasFile;
    final radius = size * 0.34;

    final Widget child;
    if (hasNetwork) {
      child = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.network(
          url,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (context, error, stackTrace) => _presetFace(
            preset: preset,
            size: size,
            radius: radius,
          ),
          frameBuilder: (context, image, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || frame != null) return image;
            // 缓存未命中时先铺预设底，避免空白闪一下。
            return _presetFace(preset: preset, size: size, radius: radius);
          },
        ),
      );
    } else if (hasFile) {
      child = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.file(
          File(path),
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) => _presetFace(
            preset: preset,
            size: size,
            radius: radius,
          ),
        ),
      );
    } else {
      child = _presetFace(preset: preset, size: size, radius: radius);
    }

    if (onTap == null) return child;
    return GestureDetector(onTap: onTap, child: child);
  }

  static Widget _presetFace({
    required AvatarPreset preset,
    required double size,
    required double radius,
  }) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(colors: preset.colors),
      ),
      child: Icon(preset.icon, color: Colors.white, size: size * 0.5),
    );
  }
}
