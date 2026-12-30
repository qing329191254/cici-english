import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../config/api_config.dart';
import 'auth_service.dart';
import 'speak_pass_score.dart';
import 'tts_service.dart';

class SpeechPhonemeScore {
  const SpeechPhonemeScore({
    required this.symbol,
    required this.ipa,
    required this.score,
    this.error = false,
  });

  final String symbol;
  final String ipa;
  final int score;
  final bool error;

  String get displayLabel {
    final label = ipa.trim().isNotEmpty ? ipa.trim() : symbol.trim();
    return label.isEmpty ? '?' : label;
  }

  factory SpeechPhonemeScore.fromJson(Map<String, dynamic> json) {
    final symbol = (json['symbol'] as String?)?.trim() ??
        (json['char'] as String?)?.trim() ??
        '';
    final ipa = (json['ipa'] as String?)?.trim() ?? '';
    final score = (json['score'] as num?)?.round() ?? 0;
    final err = json['error'] == true ||
        json['pherr'] == 1 ||
        json['pherr'] == '1';
    return SpeechPhonemeScore(
      symbol: symbol,
      ipa: ipa.isNotEmpty ? ipa : _fallbackIpa(symbol),
      score: score.clamp(0, 100),
      error: err,
    );
  }
}

class SpeechEvalResult {
  const SpeechEvalResult({
    required this.overall,
    this.accuracy,
    this.fluency,
    this.integrity,
    this.pronunciation,
    this.rhythm,
    this.coreType,
    this.refText,
    this.phonemes = const [],
    this.speakPassScore,
    this.recordingSyncError,
  });

  final int overall;
  final int? accuracy;
  final int? fluency;
  final int? integrity;
  final int? pronunciation;
  final int? rhythm;
  final String? coreType;
  final String? refText;
  final List<SpeechPhonemeScore> phonemes;
  final int? speakPassScore;

  /// 作业跟读录音没能存给老师时的原因。
  final String? recordingSyncError;
}

class SpeechEvalOutcome {
  const SpeechEvalOutcome({
    required this.result,
    required this.audioBytes,
  });

  final SpeechEvalResult result;
  final List<int> audioBytes;
}

class SpeechEvalException implements Exception {
  SpeechEvalException(this.message, {this.audioQuality = false});
  final String message;
  /// 录音质量不合格，这次不计分。
  final bool audioQuality;

  @override
  String toString() => message;
}

/// 本地录音（16k / mono / wav）→ 上传后端 → 阿里云口语评测。
class SpeechEvalService {
  SpeechEvalService({AuthService? authService})
      : _auth = authService ?? AuthService();

  final AuthService _auth;
  final AudioRecorder _recorder = AudioRecorder();
  String? _activePath;
  var _recording = false;

  bool get isRecording => _recording;

  Future<void> startRecording() async {
    if (_recording) return;

    final allowed = await _recorder.hasPermission();
    if (!allowed) {
      throw SpeechEvalException('请先允许麦克风权限');
    }

    final tts = TtsService.instance;
    tts.recordingLock = true;
    try {
      await tts.stop();
    } catch (_) {}

    try {
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}${Platform.pathSeparator}cici_oral_${DateTime.now().millisecondsSinceEpoch}.wav';

      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
          bitRate: 256000,
        ),
        path: path,
      );
      _activePath = path;
      _recording = true;
    } catch (_) {
      tts.recordingLock = false;
      rethrow;
    }
  }

  Future<void> cancelRecording() async {
    if (!_recording) return;
    try {
      await _recorder.stop();
    } catch (_) {}
    _recording = false;
    TtsService.instance.recordingLock = false;
    _deleteActiveFile();
  }

  Future<SpeechEvalOutcome> stopAndEvaluate({
    required String refText,
    String? coreType,
    int? homeworkId,
    String? homeworkWord,
  }) async {
    if (!_recording) {
      throw SpeechEvalException('尚未开始录音');
    }

    final String? path;
    try {
      path = await _recorder.stop();
    } finally {
      TtsService.instance.recordingLock = false;
    }
    _recording = false;
    final filePath = path ?? _activePath;
    _activePath = null;

    if (filePath == null || filePath.isEmpty) {
      throw SpeechEvalException('录音失败，请重试');
    }

    final file = File(filePath);
    if (!await file.exists()) {
      throw SpeechEvalException('录音文件不存在');
    }
    final bytes = await file.readAsBytes();
    try {
      await file.delete();
    } catch (_) {}

    if (bytes.isEmpty) {
      throw SpeechEvalException('录音太短，请再说一次');
    }

    final result = await evaluateBytes(
      audioBytes: bytes,
      filename: 'audio.wav',
      refText: refText,
      coreType: coreType,
      homeworkId: homeworkId,
      homeworkWord: homeworkWord,
    );
    return SpeechEvalOutcome(result: result, audioBytes: bytes);
  }

  Future<SpeechEvalResult> evaluateBytes({
    required List<int> audioBytes,
    required String refText,
    String filename = 'audio.wav',
    String? coreType,
    int? homeworkId,
    String? homeworkWord,
  }) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw SpeechEvalException('请先登录后再测评');
    }

    final request = http.MultipartRequest(
      'POST',
      ApiConfig.uri('/speech/evaluate'),
    );
    request.headers['Authorization'] = 'Bearer $token';
    request.fields['ref_text'] = refText.trim();
    request.fields['sample_rate'] = '16000';
    if (coreType != null && coreType.trim().isNotEmpty) {
      request.fields['core_type'] = coreType.trim();
    }
    if (homeworkId != null) {
      request.fields['homework_id'] = '$homeworkId';
      final speakWord = (homeworkWord ?? refText).trim();
      if (speakWord.isNotEmpty) {
        request.fields['word'] = speakWord;
      }
    }
    request.files.add(
      http.MultipartFile.fromBytes(
        'audio',
        audioBytes,
        filename: filename,
      ),
    );

    late final http.StreamedResponse streamed;
    try {
      streamed = await request.send().timeout(const Duration(seconds: 45));
    } catch (_) {
      throw SpeechEvalException('无法连接服务器，请检查网络');
    }

    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode == 401) {
      throw SpeechEvalException('登录已过期，请重新登录');
    }
    if (streamed.statusCode == 503) {
      throw SpeechEvalException(_detailFromBody(body) ?? '口语评测服务未配置');
    }
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw SpeechEvalException(
        _detailFromBody(body) ?? '评测失败（${streamed.statusCode}）',
        audioQuality: streamed.statusCode == 422 &&
            streamed.headers['x-speech-issue'] == 'audio-quality',
      );
    }

    final data = jsonDecode(body) as Map<String, dynamic>;
    final overall = (data['overall'] as num?)?.round();
    if (overall == null) {
      throw SpeechEvalException('评测结果异常');
    }
    SpeakPassScore.instance.update(data['speak_pass_score']);
    return SpeechEvalResult(
      overall: overall.clamp(0, 100),
      speakPassScore: (data['speak_pass_score'] as num?)?.round(),
      recordingSyncError: data['recording_sync_error'] as String?,
      accuracy: (data['accuracy'] as num?)?.round(),
      fluency: (data['fluency'] as num?)?.round(),
      integrity: (data['integrity'] as num?)?.round(),
      pronunciation: (data['pronunciation'] as num?)?.round(),
      rhythm: (data['rhythm'] as num?)?.round(),
      coreType: data['core_type'] as String?,
      refText: data['ref_text'] as String?,
      phonemes: _parsePhonemes(data),
    );
  }

  Future<void> dispose() async {
    await cancelRecording();
    await _recorder.dispose();
  }

  void _deleteActiveFile() {
    final path = _activePath;
    _activePath = null;
    if (path == null) return;
    try {
      final file = File(path);
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {}
  }

  static List<SpeechPhonemeScore> _parsePhonemes(Map<String, dynamic> data) {
    final rawPhonemes = data['phonemes'];
    if (rawPhonemes is List && rawPhonemes.isNotEmpty) {
      return [
        for (final item in rawPhonemes)
          if (item is Map<String, dynamic>) SpeechPhonemeScore.fromJson(item),
      ];
    }
    // 兼容旧接口：从 details[].phone[] 解析
    return _phonemesFromDetails(data['details']);
  }

  static List<SpeechPhonemeScore> _phonemesFromDetails(dynamic details) {
    if (details is! List) return const [];
    final out = <SpeechPhonemeScore>[];
    for (final item in details) {
      if (item is! Map<String, dynamic>) continue;
      final phones = item['phone'];
      if (phones is List) {
        for (final phone in phones) {
          if (phone is Map<String, dynamic>) {
            final parsed = SpeechPhonemeScore.fromJson(phone);
            if (parsed.symbol.isEmpty) continue;
            if ({'sil', 'sp', 'spn'}.contains(parsed.symbol.toLowerCase())) {
              continue;
            }
            out.add(parsed);
          }
        }
        continue;
      }
      final nested = item['words'] ?? item['details'];
      if (nested != null) {
        out.addAll(_phonemesFromDetails(nested));
      }
    }
    return out;
  }

  static String? _detailFromBody(String body) {
    try {
      final data = jsonDecode(body);
      if (data is Map<String, dynamic>) {
        final detail = data['detail'];
        if (detail is String && detail.trim().isNotEmpty) {
          return detail.trim();
        }
        if (detail is List && detail.isNotEmpty) {
          return detail.first.toString();
        }
        final msg = data['message'] ?? data['msg'];
        if (msg is String && msg.trim().isNotEmpty) {
          return msg.trim();
        }
      }
    } catch (_) {}
    return null;
  }
}

String _fallbackIpa(String symbol) {
  const map = <String, String>{
    'ih': 'ɪ',
    'ix': 'ɪ',
    'ax': 'ə',
    'ah': 'ʌ',
    'ao': 'ɔ',
    'aa': 'ɑ',
    'ae': 'æ',
    'eh': 'ɛ',
    'ey': 'eɪ',
    'ay': 'aɪ',
    'oy': 'ɔɪ',
    'aw': 'aʊ',
    'ow': 'oʊ',
    'uw': 'u',
    'uh': 'ʊ',
    'er': 'ɜ',
    'iy': 'i',
    'y': 'j',
    'hh': 'h',
    'ng': 'ŋ',
    'sh': 'ʃ',
    'zh': 'ʒ',
    'ch': 'tʃ',
    'jh': 'dʒ',
    'th': 'θ',
    'dh': 'ð',
  };
  final key = symbol.trim().toLowerCase();
  return map[key] ?? symbol.trim();
}
