import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../config/api_config.dart';
import 'auth_service.dart';

class AsrException implements Exception {
  AsrException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 本地录音 → 上传后端 → 豆包流式 ASR 转写。
class AsrService {
  AsrService({AuthService? authService}) : _auth = authService ?? AuthService();

  final AuthService _auth;
  final AudioRecorder _recorder = AudioRecorder();
  String? _activePath;
  var _recording = false;

  bool get isRecording => _recording;

  Future<void> startRecording() async {
    if (_recording) return;
    final allowed = await _recorder.hasPermission();
    if (!allowed) {
      throw AsrException('请先允许麦克风权限');
    }

    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}${Platform.pathSeparator}cici_asr_${DateTime.now().millisecondsSinceEpoch}.wav';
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
  }

  Future<void> cancelRecording() async {
    if (!_recording) return;
    try {
      await _recorder.stop();
    } catch (_) {}
    _recording = false;
    _deleteActiveFile();
  }

  Future<String> stopAndRecognize({String language = 'en-US'}) async {
    if (!_recording) {
      throw AsrException('尚未开始录音');
    }
    final path = await _recorder.stop();
    _recording = false;
    final filePath = path ?? _activePath;
    _activePath = null;
    if (filePath == null || filePath.isEmpty) {
      throw AsrException('录音失败，请重试');
    }

    final file = File(filePath);
    if (!await file.exists()) {
      throw AsrException('录音文件不存在');
    }
    final bytes = await file.readAsBytes();
    try {
      await file.delete();
    } catch (_) {}

    if (bytes.isEmpty) {
      throw AsrException('录音太短，请再说一次');
    }
    return recognizeBytes(audioBytes: bytes, language: language);
  }

  Future<String> recognizeBytes({
    required List<int> audioBytes,
    String language = 'en-US',
    String filename = 'audio.wav',
  }) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw AsrException('请先登录后再使用语音输入');
    }

    final request = http.MultipartRequest('POST', ApiConfig.uri('/speech/asr'));
    request.headers['Authorization'] = 'Bearer $token';
    request.fields['language'] = language;
    request.files.add(
      http.MultipartFile.fromBytes('audio', audioBytes, filename: filename),
    );

    late final http.StreamedResponse streamed;
    try {
      streamed = await request.send().timeout(const Duration(seconds: 45));
    } catch (_) {
      throw AsrException('无法连接服务器，请检查网络');
    }

    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode == 401) {
      throw AsrException('登录已过期，请重新登录');
    }
    if (streamed.statusCode == 503) {
      throw AsrException(_detailFromBody(body) ?? '语音识别未配置');
    }
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw AsrException(
        _detailFromBody(body) ?? '识别失败（${streamed.statusCode}）',
      );
    }

    final data = jsonDecode(body) as Map<String, dynamic>;
    final text = (data['text'] as String?)?.trim() ?? '';
    if (text.isEmpty) {
      throw AsrException('没有听清，请再说一次');
    }
    return text;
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
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
  }

  static String? _detailFromBody(String body) {
    try {
      final data = jsonDecode(body);
      if (data is Map<String, dynamic>) {
        final detail = data['detail'];
        if (detail is String && detail.trim().isNotEmpty) return detail.trim();
      }
    } catch (_) {}
    return null;
  }
}
