import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/api_config.dart';
import '../config/app_info.dart';

enum AppUpdateKind { none, optional, forced }

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.kind,
    required this.latestVersion,
    required this.title,
    required this.changelog,
    required this.downloadUrl,
    required this.platform,
  });

  final AppUpdateKind kind;
  final String latestVersion;
  final String title;
  final String changelog;
  final String downloadUrl;
  final String platform;

  bool get hasUpdate => kind != AppUpdateKind.none;
  bool get isForced => kind == AppUpdateKind.forced;
}

class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  static const _skipPrefKey = 'app_update_skipped_version';

  bool _checking = false;
  bool _dialogVisible = false;

  String get currentPlatform {
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.android:
        return 'android';
      default:
        return 'android';
    }
  }

  Future<AppUpdateInfo?> check({bool ignoreSoftSkip = false}) async {
    await AppInfo.ensureLoaded();
    final platform = currentPlatform;
    // 安卓比版本号；iOS / TF 比构建号，避免运营为了强更去改 1.0.0。
    final current =
        platform == 'ios' ? AppInfo.buildNumber : AppInfo.versionName;
    final uri = ApiConfig.uri('/app/version').replace(
      queryParameters: {
        'platform': platform,
        'current': current,
      },
    );

    try {
      final response = await http
          .get(uri)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body);
      if (data is! Map) return null;

      final kindRaw = (data['update'] as String? ?? 'none').toLowerCase();
      final kind = switch (kindRaw) {
        'forced' => AppUpdateKind.forced,
        'optional' => AppUpdateKind.optional,
        _ => AppUpdateKind.none,
      };
      final latest = (data['latest_version'] as String? ?? '').trim();
      final title = (data['title'] as String? ?? '发现新版本').trim();
      final changelog = (data['changelog'] as String? ?? '').trim();
      final url = (data['download_url'] as String? ?? '').trim();

      if (kind == AppUpdateKind.none) return null;
      if (url.isEmpty) return null;

      final skipToken = '$platform:$latest';
      if (kind == AppUpdateKind.optional && !ignoreSoftSkip) {
        final prefs = await SharedPreferences.getInstance();
        final skipped = prefs.getString(_skipPrefKey) ?? '';
        if (skipped == skipToken) return null;
      }

      return AppUpdateInfo(
        kind: kind,
        latestVersion: latest.isEmpty ? current : latest,
        title: title.isEmpty ? '发现新版本' : title,
        changelog: changelog,
        downloadUrl: url,
        platform: platform,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> skipOptional(String latestVersion) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _skipPrefKey,
      '$currentPlatform:$latestVersion',
    );
  }

  Future<bool> openDownload(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return false;
    try {
      return launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// 启动后检查；同一时间只弹一次。失败静默。
  Future<void> checkAndPrompt(
    Future<void> Function(AppUpdateInfo info) showDialog,
  ) async {
    if (_checking || _dialogVisible) return;
    _checking = true;
    try {
      final info = await check();
      if (info == null || !info.hasUpdate) return;
      _dialogVisible = true;
      try {
        await showDialog(info);
      } finally {
        _dialogVisible = false;
      }
    } finally {
      _checking = false;
    }
  }
}
