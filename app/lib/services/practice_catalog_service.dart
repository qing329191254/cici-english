import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../pages/practice_page.dart';
import 'auth_service.dart';

class PracticeCatalogService {
  PracticeCatalogService._();
  static final PracticeCatalogService instance = PracticeCatalogService._();

  final AuthService _auth = AuthService();
  var _loaded = false;
  var _loading = false;
  String? _loadError;

  var freeTalkEnabled = true;
  var wordSetTalkEnabled = true;
  PracticeTopic? _freeTalk;
  PracticeTopic? _wordSetTalk;
  List<String> categoryOrder = const [];
  List<PracticeTopic> topics = const [];
  List<PracticeTopic> scenes = const [];

  bool get isLoaded => _loaded;
  bool get isLoading => _loading;
  String? get loadError => _loadError;

  PracticeTopic get freeTalk => _freeTalk ?? builtinFreeTalkTopic;
  PracticeTopic get wordSetTalk => _wordSetTalk ?? builtinWordSetTalkTopic;

  List<PracticeTopic> get chatTopics => topics;
  List<PracticeTopic> get chatScenes => scenes;

  List<String> get topicCategoryOrder => categoryOrder;

  Future<void> ensureLoaded({bool force = false}) async {
    if (_loaded && !force) return;
    if (_loading) return;
    _loading = true;
    _loadError = null;
    try {
      final session = await _auth.restoreSession();
      final token = session?.token;
      if (token == null || token.isEmpty) {
        _failLoad('请先登录后再加载话题');
        return;
      }

      final response = await http
          .get(
            ApiConfig.uri('/practice/catalog'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        _failLoad('登录已过期，请重新登录');
        return;
      }
      if (response.statusCode == 429 ||
          response.statusCode == 502 ||
          response.statusCode == 503) {
        _failLoad('服务器繁忙，请稍后重试');
        return;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _failLoad('话题目录加载失败，请稍后重试');
        return;
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      _applyJson(data);
      _loaded = true;
      _loadError = null;
    } catch (_) {
      _failLoad('无法连接服务器，请检查网络');
    } finally {
      _loading = false;
    }
  }

  void _failLoad(String message) {
    if (_loaded) {
      // 已有成功数据时保留目录，只记录错误供重试提示
      _loadError = message;
      return;
    }
    _loaded = false;
    _loadError = message;
    topics = const [];
    scenes = const [];
    categoryOrder = const [];
  }

  void _applyJson(Map<String, dynamic> data) {
    final settings = data['settings'];
    if (settings is Map<String, dynamic>) {
      final free = settings['free_talk'];
      if (free is Map<String, dynamic>) {
        freeTalkEnabled = free['enabled'] as bool? ?? true;
        _freeTalk = _entryTopic(
          id: 'free_talk',
          title: (free['title'] as String?)?.trim().isNotEmpty == true
              ? (free['title'] as String).trim()
              : builtinFreeTalkTopic.title,
          subtitle: (free['subtitle'] as String?)?.trim() ??
              builtinFreeTalkTopic.subtitle,
          // 自由聊提示词用客户端内置，不走运营「全局」配置
          systemPrompt: builtinFreeTalkTopic.systemPrompt,
          isFreeTalk: true,
          icon: Icons.forum_rounded,
          colors: const [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
          category: '自由聊',
        );
      }
      final word = settings['word_set_talk'];
      if (word is Map<String, dynamic>) {
        wordSetTalkEnabled = word['enabled'] as bool? ?? true;
        _wordSetTalk = _entryTopic(
          id: 'word_set_talk',
          title: (word['title'] as String?)?.trim().isNotEmpty == true
              ? (word['title'] as String).trim()
              : builtinWordSetTalkTopic.title,
          subtitle: (word['subtitle'] as String?)?.trim() ??
              builtinWordSetTalkTopic.subtitle,
          systemPrompt: builtinWordSetTalkTopic.systemPrompt,
          isFreeTalk: true,
          icon: Icons.menu_book_rounded,
          colors: const [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
          category: '词集聊',
        );
      }
    }

    final cats = <String>[];
    final rawCats = data['categories'];
    if (rawCats is List) {
      for (final item in rawCats) {
        if (item is Map<String, dynamic>) {
          final name = (item['name'] as String?)?.trim() ?? '';
          if (name.isNotEmpty) cats.add(name);
        }
      }
    }
    categoryOrder = cats;

    final nextTopics = <PracticeTopic>[];
    final rawTopics = data['topics'];
    if (rawTopics is List) {
      for (final item in rawTopics) {
        if (item is! Map<String, dynamic>) continue;
        final title = (item['title'] as String?)?.trim() ?? '';
        final slug = (item['slug'] as String?)?.trim() ?? '';
        if (title.isEmpty || slug.isEmpty) continue;
        final category =
            (item['category_name'] as String?)?.trim().isNotEmpty == true
                ? (item['category_name'] as String).trim()
                : '其他';
        final focus = (item['focus_en'] as String?)?.trim() ?? '';
        final style = styleOfCategory(category);
        final overridePrompt =
            (item['system_prompt'] as String?)?.trim() ?? '';
        nextTopics.add(
          PracticeTopic(
            id: slug,
            title: title,
            subtitle: (item['subtitle'] as String?)?.trim().isNotEmpty == true
                ? (item['subtitle'] as String).trim()
                : title,
            icon: style.$1,
            colors: style.$2,
            category: category,
            systemPrompt: overridePrompt.isNotEmpty
                ? overridePrompt
                : 'You are an English coach for Chinese learners. '
                    'Topic: "$title". Focus (may be Chinese): "$focus". '
                    'Ask short follow-ups in English. Keep content age-appropriate.',
          ),
        );
      }
    }
    topics = nextTopics;

    final nextScenes = <PracticeTopic>[];
    final rawScenes = data['scenes'];
    if (rawScenes is List) {
      for (final item in rawScenes) {
        if (item is! Map<String, dynamic>) continue;
        final title = (item['title'] as String?)?.trim() ?? '';
        final slug = (item['slug'] as String?)?.trim() ?? '';
        if (title.isEmpty || slug.isEmpty) continue;
        final focus = (item['focus_en'] as String?)?.trim() ?? '';
        final aiRole = (item['ai_role'] as String?)?.trim() ?? '';
        final learnerRole = (item['learner_role'] as String?)?.trim() ?? '';
        final aiRoleEn = (item['ai_role_en'] as String?)?.trim() ?? '';
        final learnerRoleEn =
            (item['learner_role_en'] as String?)?.trim() ?? '';
        final overridePrompt =
            (item['system_prompt'] as String?)?.trim() ?? '';
        final style = styleOfCategory('场景');
        final aiLabel = aiRole.isNotEmpty ? aiRole : aiRoleEn;
        final learnerLabel =
            learnerRole.isNotEmpty ? learnerRole : learnerRoleEn;
        nextScenes.add(
          PracticeTopic(
            id: slug,
            title: title,
            subtitle: title,
            icon: style.$1,
            colors: style.$2,
            category: '场景',
            isScene: true,
            aiRole: aiRole,
            learnerRole: learnerRole,
            systemPrompt: overridePrompt.isNotEmpty
                ? overridePrompt
                : 'You are an English speaking coach for Chinese learners. '
                    'Role-play as "$aiLabel". The learner is "$learnerLabel". '
                    'Situation (may be Chinese): $focus. Stay in character, '
                    'keep turns short, and help the learner use useful phrases. '
                    'Keep content age-appropriate.',
          ),
        );
      }
    }
    scenes = nextScenes;
  }

  /// 场景可用运营配置的提示词；话题/自由聊用内置或按焦点生成，不再叠「全局」。
  String composeSystemPrompt(PracticeTopic topic) {
    final specific = topic.systemPrompt.trim();
    if (topic.isScene) {
      if (specific.isNotEmpty) return specific;
      final ai = topic.aiRole.isNotEmpty ? topic.aiRole : 'partner';
      final learner =
          topic.learnerRole.isNotEmpty ? topic.learnerRole : 'learner';
      return 'You are an English speaking coach for Chinese learners. '
          'Role-play as "$ai". The learner is "$learner". '
          'Stay in character, keep turns short, and keep content age-appropriate.';
    }
    if (specific.isNotEmpty) return specific;
    return 'You are a friendly English speaking coach for Chinese learners. '
        'Prefer short English replies and ask one gentle follow-up. '
        'Correct only key mistakes briefly. Keep content age-appropriate.';
  }

  PracticeTopic? findById(String id) {
    if (id == freeTalk.id) return freeTalk;
    if (id == wordSetTalk.id) return wordSetTalk;
    for (final t in chatTopics) {
      if (t.id == id) return t;
    }
    for (final t in chatScenes) {
      if (t.id == id) return t;
    }
    return null;
  }

  static PracticeTopic _entryTopic({
    required String id,
    required String title,
    required String subtitle,
    required String systemPrompt,
    required bool isFreeTalk,
    required IconData icon,
    required List<Color> colors,
    required String category,
  }) {
    return PracticeTopic(
      id: id,
      title: title,
      subtitle: subtitle,
      icon: icon,
      colors: colors,
      category: category,
      isFreeTalk: isFreeTalk,
      systemPrompt: systemPrompt,
    );
  }
}
