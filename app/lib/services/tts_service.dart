import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../config/api_config.dart';
import 'auth_service.dart';
import 'practice_voice_settings.dart';

class TtsException implements Exception {
  TtsException(this.message);
  final String message;

  @override
  String toString() => message;
}

class _ReadyAudio {
  _ReadyAudio.file(this.file) : bytes = null;
  _ReadyAudio.bytes(this.bytes) : file = null;

  final File? file;
  final Uint8List? bytes;
}

/// 通过后端调用豆包 TTS，播放单词/短句发音（英文或中文）。
/// 本地按 文本+口音+性别+语言 缓存 mp3；对话优先按句流水线：先播首句并预取后续。
class TtsService {
  TtsService._();
  static final TtsService instance = TtsService._();

  static const int maxChunkChars = 500;

  final AuthService _auth = AuthService();
  final AudioPlayer _player = AudioPlayer();
  Directory? _cacheDir;
  int _speakGeneration = 0;
  String? _cachedToken;
  DateTime? _tokenCachedAt;

  /// 当前正在播报的标记（通常传消息对象）；null 表示空闲。
  final ValueNotifier<Object?> activePlayback = ValueNotifier<Object?>(null);

  Future<Directory> _ensureCacheDir() async {
    final existing = _cacheDir;
    if (existing != null) return existing;
    final root = await getApplicationSupportDirectory();
    final dir = Directory('${root.path}${Platform.pathSeparator}tts_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cacheDir = dir;
    return dir;
  }

  /// 稳定短哈希，用作文件名（不引入 crypto 依赖）。
  static String _cacheKey(
    String text,
    String accent,
    String gender,
    String languageCode,
  ) {
    final raw = 'v2|$text|$accent|$gender|$languageCode';
    var hash = 0xcbf29ce484222325;
    for (final unit in utf8.encode(raw)) {
      hash ^= unit;
      hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  Future<File> _cacheFile(
    String text,
    String accent,
    String gender,
    String languageCode,
  ) async {
    final dir = await _ensureCacheDir();
    final key = _cacheKey(text, accent, gender, languageCode);
    return File('${dir.path}${Platform.pathSeparator}$key.mp3');
  }

  /// 送 TTS 前清洗：避免引擎把符号读成中文（如 `_` →「下划线」）。
  static String sanitizeForSpeech(String text) {
    var s = text.trim();
    // 填空下划线 → 短停顿；单个 `_` → 空格（snake_case / 占位）
    s = s.replaceAll(RegExp(r'_{2,}'), ', ');
    s = s.replaceAll('_', ' ');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s;
  }

  /// 按句号等切段，单段不超过 [maxLen]（兼容旧逻辑）。
  static List<String> chunkText(String text, {int maxLen = maxChunkChars}) {
    final cleaned = sanitizeForSpeech(text);
    if (cleaned.isEmpty) return const [];
    if (cleaned.length <= maxLen) return [cleaned];

    final parts = <String>[];
    final sentences = cleaned
        .split(RegExp(r'(?<=[.!?。！？])\s+'))
        .where((s) => s.trim().isNotEmpty)
        .toList();
    final buf = StringBuffer();
    void flush() {
      final piece = buf.toString().trim();
      if (piece.isNotEmpty) parts.add(piece);
      buf.clear();
    }

    for (final sentence in sentences) {
      final s = sentence.trim();
      if (s.length > maxLen) {
        flush();
        for (var i = 0; i < s.length; i += maxLen) {
          final end = (i + maxLen < s.length) ? i + maxLen : s.length;
          parts.add(s.substring(i, end).trim());
        }
        continue;
      }
      final next = buf.isEmpty ? s : '${buf.toString()} $s';
      if (next.length > maxLen) {
        flush();
        buf.write(s);
      } else {
        if (buf.isNotEmpty) buf.write(' ');
        buf.write(s);
      }
    }
    flush();
    return parts;
  }

  /// 播报用：尽量按句子切开，让首句更快出声。
  static List<String> speechChunks(String text) {
    final cleaned = sanitizeForSpeech(text);
    if (cleaned.isEmpty) return const [];

    final raw = cleaned
        .split(RegExp(r'(?<=[.!?。！？])\s+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (raw.isEmpty) return [cleaned];
    if (raw.length == 1) {
      return raw[0].length <= maxChunkChars
          ? raw
          : chunkText(raw[0], maxLen: maxChunkChars);
    }

    final merged = <String>[];
    for (final s in raw) {
      if (s.length > maxChunkChars) {
        merged.addAll(chunkText(s, maxLen: maxChunkChars));
        continue;
      }
      // 过短的尾巴并进上一句，减少碎请求
      if (merged.isNotEmpty && s.length < 18) {
        merged[merged.length - 1] = '${merged.last} $s';
      } else {
        merged.add(s);
      }
    }
    return merged;
  }

  Future<String> _authToken() async {
    final cached = _cachedToken;
    final at = _tokenCachedAt;
    if (cached != null &&
        cached.isNotEmpty &&
        at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 25)) {
      return cached;
    }
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw TtsException('请先登录后再播放发音');
    }
    _cachedToken = token;
    _tokenCachedAt = DateTime.now();
    return token;
  }

  void _clearTokenCache() {
    _cachedToken = null;
    _tokenCachedAt = null;
  }

  /// 跟读录音期间不播报，避免示范音被录进去。
  bool recordingLock = false;

  Future<void> speak(
    String text, {
    String? accent,
    String? gender,
    String? languageCode,
    Object? playbackKey,
  }) async {
    if (recordingLock) return;
    final chunks = speechChunks(text);
    if (chunks.isEmpty) {
      throw TtsException('没有可播放的文本');
    }

    await PracticeVoiceSettings.instance.ensureLoaded();
    if (recordingLock) return;
    final voice = PracticeVoiceSettings.instance;
    final isZh = _isZh(languageCode);
    final resolvedAccent = isZh ? 'zh' : (accent ?? voice.accentLabel);
    final resolvedGender = gender ?? voice.genderLabel;
    final resolvedLang = isZh ? 'zh-CN' : (languageCode?.trim().isNotEmpty == true
        ? languageCode!.trim()
        : 'en');

    final key = playbackKey ?? text;
    final generation = ++_speakGeneration;
    await _player.stop();
    activePlayback.value = key;

    Future<_ReadyAudio>? nextReady;
    try {
      for (var i = 0; i < chunks.length; i++) {
        if (generation != _speakGeneration) return;
        final chunk = chunks[i];
        final ready = await (nextReady ??
            _resolveAudio(
              chunk,
              accent: resolvedAccent,
              gender: resolvedGender,
              languageCode: resolvedLang,
            ));
        if (generation != _speakGeneration) return;

        // 播放当前句的同时预取下一句
        if (i + 1 < chunks.length) {
          nextReady = _resolveAudio(
            chunks[i + 1],
            accent: resolvedAccent,
            gender: resolvedGender,
            languageCode: resolvedLang,
          );
        } else {
          nextReady = null;
        }

        await _playReady(ready, generation: generation);
      }
    } finally {
      if (generation == _speakGeneration && activePlayback.value == key) {
        activePlayback.value = null;
      }
    }
  }

  static bool _isZh(String? languageCode) {
    final lang = (languageCode ?? '').trim().toLowerCase().replaceAll('_', '-');
    return lang == 'zh' ||
        lang == 'zh-cn' ||
        lang == 'zh-hans' ||
        lang.startsWith('zh-');
  }

  Future<_ReadyAudio> _resolveAudio(
    String text, {
    required String accent,
    required String gender,
    required String languageCode,
  }) async {
    final file = await _cacheFile(text, accent, gender, languageCode);
    if (await file.exists() && await file.length() > 0) {
      return _ReadyAudio.file(file);
    }
    final bytes = await _downloadBytes(
      text,
      accent: accent,
      gender: gender,
      languageCode: languageCode,
    );
    unawaited(_writeCache(file, bytes));
    return _ReadyAudio.bytes(bytes);
  }

  Future<void> _writeCache(File file, Uint8List bytes) async {
    try {
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      await tmp.rename(file.path);
    } catch (_) {
      // 缓存失败不影响本次播放
    }
  }

  Future<void> _playReady(
    _ReadyAudio ready, {
    required int generation,
  }) async {
    if (generation != _speakGeneration) return;

    final done = Completer<void>();
    StreamSubscription<void>? sub;
    sub = _player.onPlayerComplete.listen((_) {
      if (!done.isCompleted) done.complete();
    });

    try {
      if (generation != _speakGeneration) return;
      final file = ready.file;
      final bytes = ready.bytes;
      if (file != null) {
        await _player.play(DeviceFileSource(file.path));
      } else if (bytes != null && bytes.isNotEmpty) {
        await _player.play(BytesSource(bytes));
      } else {
        throw TtsException('发音数据为空');
      }
      await done.future.timeout(
        const Duration(seconds: 90),
        onTimeout: () {},
      );
    } finally {
      await sub.cancel();
    }
  }

  Future<Uint8List> _downloadBytes(
    String word, {
    required String accent,
    required String gender,
    required String languageCode,
  }) async {
    final token = await _authToken();
    final body = <String, dynamic>{
      'text': word,
      'language_code': languageCode,
    };
    if (!_isZh(languageCode)) {
      body['accent'] = accent;
      body['gender'] = gender;
    } else {
      body['gender'] = gender;
    }

    late final http.Response response;
    try {
      response = await http
          .post(
            ApiConfig.uri('/speech/tts'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw TtsException('无法连接服务器，请检查网络');
    }

    if (response.statusCode == 401) {
      _clearTokenCache();
      throw TtsException('登录已过期，请重新登录');
    }
    if (response.statusCode == 503) {
      throw TtsException('发音服务未配置');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw TtsException('发音失败（${response.statusCode}）');
    }
    if (response.bodyBytes.isEmpty) {
      throw TtsException('发音数据为空');
    }
    return response.bodyBytes;
  }

  Future<void> stop() async {
    _speakGeneration++;
    activePlayback.value = null;
    await _player.stop();
  }
}
