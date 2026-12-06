import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';

class AiChatException implements Exception {
  AiChatException(this.message);
  final String message;

  @override
  String toString() => message;
}

class AiChatMessage {
  const AiChatMessage({required this.role, required this.content});

  final String role; // user | assistant
  final String content;
}

class WordDefinition {
  const WordDefinition({
    required this.word,
    required this.meaning,
    this.phonetic = '',
    this.phoneticUk = '',
    this.phoneticUs = '',
    this.tags = '',
  });

  final String word;
  final String meaning;
  final String phonetic;
  final String phoneticUk;
  final String phoneticUs;
  final String tags;
}

class SuggestStyle {
  const SuggestStyle({
    required this.en,
    this.zh = '',
    this.analysis = const [],
  });

  final String en;
  final String zh;
  final List<String> analysis;

  factory SuggestStyle.fromJson(
    Map<String, dynamic>? json, {
    required String fallbackEn,
  }) {
    if (json == null) {
      return SuggestStyle(en: fallbackEn);
    }
    final analysis = <String>[];
    final raw = json['analysis'];
    if (raw is List) {
      for (final item in raw.take(3)) {
        if (item is String && item.trim().isNotEmpty) {
          analysis.add(item.trim());
        }
      }
    }
    final en = (json['en'] as String?)?.trim();
    return SuggestStyle(
      en: (en != null && en.isNotEmpty) ? en : fallbackEn,
      zh: (json['zh'] as String?)?.trim() ?? '',
      analysis: analysis,
    );
  }
}

class SuggestPronunciation {
  const SuggestPronunciation({
    this.tips = const [],
    this.highlightWords = const [],
  });

  final List<String> tips;
  final List<String> highlightWords;

  factory SuggestPronunciation.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const SuggestPronunciation();
    final tips = <String>[];
    final highlights = <String>[];
    final tipsRaw = json['tips'];
    if (tipsRaw is List) {
      for (final item in tipsRaw.take(3)) {
        if (item is String && item.trim().isNotEmpty) {
          tips.add(item.trim());
        }
      }
    }
    final hwRaw = json['highlight_words'];
    if (hwRaw is List) {
      for (final item in hwRaw.take(6)) {
        if (item is String && item.trim().isNotEmpty) {
          highlights.add(item.trim());
        }
      }
    }
    return SuggestPronunciation(tips: tips, highlightWords: highlights);
  }
}

class ReplyHint {
  const ReplyHint({required this.en, this.zh = ''});

  final String en;
  final String zh;
}

class SuggestionFeedback {
  const SuggestionFeedback({
    required this.originalEn,
    required this.zh,
    required this.nativeComment,
    required this.natural,
    required this.formal,
    required this.pronunciation,
  });

  final String originalEn;
  final String zh;
  final String nativeComment;
  final SuggestStyle natural;
  final SuggestStyle formal;
  final SuggestPronunciation pronunciation;

  factory SuggestionFeedback.fromJson(
    Map<String, dynamic> json, {
    required String fallbackText,
  }) {
    final yours = json['yours'];
    final yoursMap = yours is Map<String, dynamic> ? yours : null;
    final originalEn = (yoursMap?['en'] as String?)?.trim().isNotEmpty == true
        ? (yoursMap!['en'] as String).trim()
        : fallbackText.trim();
    final styles = json['styles'];
    final stylesMap = styles is Map<String, dynamic> ? styles : null;
    final naturalRaw = stylesMap?['natural'];
    final formalRaw = stylesMap?['formal'];
    // API flattened shape: natural/formal at top level
    final naturalJson = naturalRaw is Map<String, dynamic>
        ? naturalRaw
        : (json['natural'] is Map<String, dynamic>
            ? json['natural'] as Map<String, dynamic>
            : null);
    final formalJson = formalRaw is Map<String, dynamic>
        ? formalRaw
        : (json['formal'] is Map<String, dynamic>
            ? json['formal'] as Map<String, dynamic>
            : null);
    final pronRaw = json['pronunciation'];

    return SuggestionFeedback(
      originalEn: originalEn,
      zh: (yoursMap?['zh'] as String?)?.trim() ?? '',
      nativeComment: (yoursMap?['native_comment'] as String?)?.trim() ?? '',
      natural: SuggestStyle.fromJson(naturalJson, fallbackEn: originalEn),
      formal: SuggestStyle.fromJson(formalJson, fallbackEn: originalEn),
      pronunciation: SuggestPronunciation.fromJson(
        pronRaw is Map<String, dynamic> ? pronRaw : null,
      ),
    );
  }
}

/// 调用后端 /ai/chat（火山方舟 Doubao）。
class AiChatService {
  AiChatService({AuthService? authService})
      : _auth = authService ?? AuthService();

  final AuthService _auth;

  Future<String> chat({
    required List<AiChatMessage> messages,
    String? systemPrompt,
    String? focusWord,
    double? temperature,
  }) async {
    if (messages.isEmpty) {
      throw AiChatException('没有可发送的消息');
    }

    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw AiChatException('请先登录后再对话');
    }

    late final http.Response response;
    try {
      response = await http
          .post(
            ApiConfig.uri('/ai/chat'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'messages': [
                for (final m in messages)
                  {'role': m.role, 'content': m.content},
              ],
              if (systemPrompt != null && systemPrompt.trim().isNotEmpty)
                'system_prompt': systemPrompt.trim(),
              if (focusWord != null && focusWord.trim().isNotEmpty)
                'focus_word': focusWord.trim(),
              if (temperature != null) 'temperature': temperature,
            }),
          )
          .timeout(const Duration(seconds: 45));
    } catch (_) {
      throw AiChatException('无法连接服务器，请检查网络');
    }

    if (response.statusCode == 401) {
      throw AiChatException('登录已过期，请重新登录');
    }
    if (response.statusCode == 503) {
      throw AiChatException(
        _detail(response.body) ?? 'AI 服务未配置或可能已欠费',
      );
    }
    if (response.statusCode == 429 || response.statusCode == 502) {
      throw AiChatException(_detail(response.body) ?? '服务器繁忙，请稍后重试');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AiChatException(
        _detail(response.body) ?? '对话失败，请稍后重试',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final reply = (data['reply'] as String?)?.trim() ?? '';
    if (reply.isEmpty) {
      throw AiChatException('AI 没有返回内容，请稍后重试');
    }
    return reply;
  }

  Future<WordDefinition> define(String word) async {
    final w = word.trim();
    if (w.isEmpty) {
      throw AiChatException('没有可查询的单词');
    }

    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw AiChatException('请先登录后再查词');
    }

    late final http.Response response;
    try {
      response = await http
          .post(
            ApiConfig.uri('/ai/define'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'word': w}),
          )
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw AiChatException('无法连接服务器，请检查网络');
    }

    if (response.statusCode == 401) {
      throw AiChatException('登录已过期，请重新登录');
    }
    if (response.statusCode == 503) {
      throw AiChatException(
        _detail(response.body) ?? '查词服务未配置或可能已欠费',
      );
    }
    if (response.statusCode == 429 || response.statusCode == 502) {
      throw AiChatException(_detail(response.body) ?? '服务器繁忙，请稍后重试');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AiChatException(
        _detail(response.body) ?? '查词失败，请稍后重试',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final meaning = (data['meaning'] as String?)?.trim() ?? '';
    if (meaning.isEmpty) {
      throw AiChatException('没有返回释义');
    }
    final phonetic = (data['phonetic'] as String?)?.trim() ?? '';
    return WordDefinition(
      word: (data['word'] as String?)?.trim().isNotEmpty == true
          ? (data['word'] as String).trim()
          : w,
      meaning: meaning,
      phonetic: phonetic,
      phoneticUk: (data['phonetic_uk'] as String?)?.trim() ?? phonetic,
      phoneticUs: (data['phonetic_us'] as String?)?.trim() ?? phonetic,
      tags: (data['tags'] as String?)?.trim() ?? '',
    );
  }

  static const _practiceOpenerSystem = '''
You are a friendly English speaking coach for Chinese learners.
Write ONE short opening message to start a speaking practice chat.
Rules:
- English only; 1-2 short sentences
- Warm, conversational, age-appropriate
- End with one easy question the learner can answer
- No markdown, labels, quotes, or Chinese
- Do not invent the learner's name
- Stay on the given topic/scene; for free talk, invite any everyday topic
- If a focus word is provided, gently invite using it without sounding like a quiz
- If a session word pack is provided, you may lightly weave other pack words later,
  but open around the focus word only — never list the whole pack
- Sound fresh every time: vary wording, rhythm, and how you start
- Do NOT start with stock greetings such as "Hi there", "Hello there",
  "Hey there", "Hi!", "Hello!", "Hey!", or "Good morning/afternoon/evening"
- Prefer jumping into the topic, a tiny observation, or a soft invitation
- Follow the Style hint when one is given
''';

  static const _openerStyleHints = <String>[
    'Jump straight into the topic with a tiny detail, no greeting.',
    'Start with a soft invitation like "Want to..." / "Shall we...".',
    'Open with a light observation about the topic, then ask.',
    'Ask the question first; keep any lead-in under five words.',
    'Start mid-thought, as if continuing a friendly chat.',
    'Use a playful choice question (A or B) about the topic.',
    'Begin with "Today," / "Quick one:" / "I\'m curious—" then the ask.',
  ];

  /// 根据话题/场景/词集元数据生成进房开场白。
  Future<String> generatePracticeOpener({
    required String title,
    String? subtitle,
    String? category,
    bool isFreeTalk = false,
    bool isScene = false,
    String? aiRole,
    String? learnerRole,
    String? focusWord,
    String? wordSetTitle,
    List<String>? wordPack,
    String? topicSystemPrompt,
  }) async {
    final style =
        _openerStyleHints[Random().nextInt(_openerStyleHints.length)];
    final buf = StringBuffer()
      ..writeln('Generate the coach opening line for this practice session.')
      ..writeln('Style hint: $style')
      ..writeln('Title: $title');
    if (subtitle != null && subtitle.trim().isNotEmpty) {
      buf.writeln('Subtitle: ${subtitle.trim()}');
    }
    if (category != null && category.trim().isNotEmpty) {
      buf.writeln('Category: ${category.trim()}');
    }
    if (isFreeTalk) buf.writeln('Mode: free talk');
    if (isScene) {
      buf.writeln('Mode: role-play scene');
      if (aiRole != null && aiRole.trim().isNotEmpty) {
        buf.writeln('Your role: ${aiRole.trim()}');
      }
      if (learnerRole != null && learnerRole.trim().isNotEmpty) {
        buf.writeln('Learner role: ${learnerRole.trim()}');
      }
    } else if (!isFreeTalk) {
      buf.writeln('Mode: topic chat');
    }
    if (wordSetTitle != null && wordSetTitle.trim().isNotEmpty) {
      buf.writeln('Word set: ${wordSetTitle.trim()}');
    }
    final pack = [
      for (final w in wordPack ?? const <String>[])
        if (w.trim().isNotEmpty) w.trim(),
    ];
    if (pack.isNotEmpty) {
      buf.writeln('Session word pack (do not list aloud): ${pack.join(', ')}');
    }
    if (focusWord != null && focusWord.trim().isNotEmpty) {
      buf.writeln('Focus word to gently encourage: ${focusWord.trim()}');
    }
    if (topicSystemPrompt != null && topicSystemPrompt.trim().isNotEmpty) {
      buf.writeln('Coach brief: ${topicSystemPrompt.trim()}');
    }

    final reply = await chat(
      messages: [AiChatMessage(role: 'user', content: buf.toString())],
      systemPrompt: _practiceOpenerSystem,
      focusWord: focusWord,
      temperature: 1.0,
    );
    final cleaned = reply
        .replaceAll(RegExp(r'^["“]+|["”]+$'), '')
        .trim();
    if (cleaned.isEmpty) {
      throw AiChatException('没有生成开场白');
    }
    return cleaned;
  }

  static const _replyHintSystem = '''
You help Chinese learners in an English speaking practice chat.
Suggest ONE natural short English reply the learner can say next.
Reply with ONLY valid JSON (no markdown):
{"en":"English reply, 1-2 sentences","zh":"Simplified Chinese translation"}
Keep it conversational and age-appropriate. If a focus word is given in the user message, try to include it naturally.
''';

  Future<ReplyHint> generateReplyHint({
    required List<AiChatMessage> history,
    String? focusWord,
  }) async {
    final buf = StringBuffer();
    if (history.isEmpty) {
      buf.writeln('Conversation just started. Suggest a natural opening reply.');
    } else {
      buf.writeln('Recent conversation:');
      for (final m in history.take(12)) {
        buf.writeln('${m.role}: ${m.content}');
      }
      buf.writeln('Suggest the learner\'s next reply.');
    }
    if (focusWord != null && focusWord.trim().isNotEmpty) {
      buf.writeln('Try to include the word "${focusWord.trim()}" naturally.');
    }

    final reply = await chat(
      messages: [AiChatMessage(role: 'user', content: buf.toString())],
      systemPrompt: _replyHintSystem,
      temperature: 0.7,
    );
    final parsed = _extractJsonObject(reply);
    if (parsed == null) {
      throw AiChatException('提示生成格式异常，请重试');
    }
    final en = (parsed['en'] as String?)?.trim() ?? '';
    final zh = (parsed['zh'] as String?)?.trim() ?? '';
    if (en.isEmpty) {
      throw AiChatException('没有生成可用提示');
    }
    return ReplyHint(en: en, zh: zh);
  }

  static Map<String, dynamic>? _extractJsonObject(String raw) {
    var s = raw.trim();
    if (s.startsWith('```')) {
      final lines = s.split('\n');
      if (lines.length >= 3) {
        s = lines.sublist(1, lines.length - 1).join('\n').trim();
        if (s.toLowerCase().startsWith('json')) {
          s = s.substring(4).trim();
        }
      }
    }
    try {
      final data = jsonDecode(s);
      if (data is Map<String, dynamic>) return data;
    } catch (_) {}
    final start = s.indexOf('{');
    final end = s.lastIndexOf('}');
    if (start >= 0 && end > start) {
      try {
        final data = jsonDecode(s.substring(start, end + 1));
        if (data is Map<String, dynamic>) return data;
      } catch (_) {}
    }
    return null;
  }

  Future<SuggestionFeedback> suggest(String text) async {
    final content = text.trim();
    if (content.isEmpty) {
      throw AiChatException('没有可分析的文本');
    }

    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw AiChatException('请先登录后再查看建议');
    }

    late final http.Response response;
    try {
      response = await http
          .post(
            ApiConfig.uri('/ai/suggest'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'text': content}),
          )
          .timeout(const Duration(seconds: 45));
    } catch (_) {
      throw AiChatException('无法连接服务器，请检查网络');
    }

    if (response.statusCode == 401) {
      throw AiChatException('登录已过期，请重新登录');
    }
    if (response.statusCode == 503) {
      throw AiChatException(
        _detail(response.body) ?? '建议服务未配置或可能已欠费',
      );
    }
    if (response.statusCode == 429 || response.statusCode == 502) {
      throw AiChatException(_detail(response.body) ?? '服务器繁忙，请稍后重试');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AiChatException(
        _detail(response.body) ?? '获取建议失败，请稍后重试',
      );
    }

    final data = jsonDecode(response.body);
    if (data is! Map<String, dynamic>) {
      throw AiChatException('建议结果格式异常');
    }
    return SuggestionFeedback.fromJson(data, fallbackText: content);
  }

  /// 英译中；返回中文译文（不替换原文）。
  Future<String> translate(String text) async {
    final content = text.trim();
    if (content.isEmpty) {
      throw AiChatException('没有可翻译的文本');
    }

    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw AiChatException('请先登录后再翻译');
    }

    late final http.Response response;
    try {
      response = await http
          .post(
            ApiConfig.uri('/ai/translate'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'text': content}),
          )
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw AiChatException('无法连接服务器，请检查网络');
    }

    if (response.statusCode == 401) {
      throw AiChatException('登录已过期，请重新登录');
    }
    if (response.statusCode == 503) {
      throw AiChatException(
        _detail(response.body) ?? '翻译服务未配置或可能已欠费',
      );
    }
    if (response.statusCode == 429 || response.statusCode == 502) {
      throw AiChatException(_detail(response.body) ?? '服务器繁忙，请稍后重试');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AiChatException(
        _detail(response.body) ?? '翻译失败，请稍后重试',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final translation = (data['translation'] as String?)?.trim() ?? '';
    if (translation.isEmpty) {
      throw AiChatException('没有返回译文');
    }
    return translation;
  }

  static String? _detail(String body) {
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
