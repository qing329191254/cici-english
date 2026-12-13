import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/demo_word_sets.dart';
import '../data/demo_words.dart';
import '../models/online_user.dart';
import '../models/user_session.dart';
import '../services/ai_chat_service.dart';
import '../services/asr_service.dart';
import '../services/practice_catalog_service.dart';
import '../services/practice_chat_history_store.dart';
import '../services/practice_voice_settings.dart';
import '../services/presence_service.dart';
import '../services/study_catalog_service.dart';
import '../services/tts_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_toast.dart';
import '../widgets/learner_feedback_sheet.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/word_meaning_sheet.dart';
import '../widgets/word_set_picker_sheet.dart';
import '../widgets/word_tap_text.dart';

class PracticePage extends StatefulWidget {
  const PracticePage({super.key, required this.session});

  final UserSession session;

  @override
  State<PracticePage> createState() => _PracticePageState();
}

class _PracticePageState extends State<PracticePage> {
  var _catalogLoading = true;

  @override
  void initState() {
    super.initState();
    PracticeVoiceSettings.instance.ensureLoaded();
    unawaited(_loadCatalog());
  }

  Future<void> _loadCatalog({bool force = false}) async {
    setState(() => _catalogLoading = true);
    await PracticeCatalogService.instance.ensureLoaded(force: force);
    if (!mounted) return;
    setState(() => _catalogLoading = false);
  }

  Future<void> _openChat(
    PracticeTopic topic, {
    DemoWordSet? wordSet,
    PracticeChatSessionRecord? resume,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PracticeChatPage(
          topic: topic,
          wordSet: wordSet,
          session: widget.session,
          resume: resume,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openWordSetTalk() async {
    final study = StudyCatalogService.instance;
    try {
      await study.ensureLoaded();
    } catch (_) {
      // 错误信息走 toast；空列表时也提示
    }
    if (!mounted) return;
    final sets = study.allSets.where((s) => s.wordCount > 0).toList();
    if (sets.isEmpty) {
      AppToast.show(
        context,
        study.loadError ?? '暂无可用词集，请先同步课本或作业',
      );
      return;
    }
    await ensureWordSetMemoryLoaded();
    if (!mounted) return;
    final lastId = lastWordSetIdForGame('talk') ?? lastPlayedWordSetId;
    final chosen = await showModalBottomSheet<DemoWordSet>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => WordSetPickerSheet(
        selectedId: lastId,
        sets: sets,
        subtitle: '带着这组词自由聊，对话里会提醒你使用',
      ),
    );
    if (!mounted || chosen == null) return;
    await rememberWordSetForGame('talk', chosen.id);
    await _openChat(
      PracticeCatalogService.instance.wordSetTalk,
      wordSet: chosen,
    );
  }

  Future<void> _openRecentSessions() async {
    final record = await showModalBottomSheet<PracticeChatSessionRecord>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => const _RecentPracticeSheet(),
    );
    if (!mounted || record == null) return;
    final topic = PracticeCatalogService.instance.findById(record.topicId);
    if (topic == null) {
      AppToast.show(context, '这场练习的话题已不可用');
      return;
    }
    DemoWordSet? wordSet;
    if (record.wordSetId != null && record.wordSetId!.isNotEmpty) {
      final study = StudyCatalogService.instance;
      try {
        await study.ensureLoaded();
      } catch (_) {}
      if (!mounted) return;
      wordSet = study.findById(record.wordSetId);
    }
    await _openChat(topic, resume: record, wordSet: wordSet);
  }

  Future<void> _openTopicList() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PracticeTopicListPage(session: widget.session),
      ),
    );
  }

  Future<void> _openSceneList() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PracticeSceneListPage(session: widget.session),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final catalog = PracticeCatalogService.instance;
    final catalogError = catalog.loadError;

    return CartoonBackground(
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PageLogoHeader('Talk'),
            Expanded(
              child: _catalogLoading
                  ? const Center(child: CircularProgressIndicator())
                  : !catalog.isLoaded
                      ? _CatalogErrorView(
                          message: catalogError ?? '话题目录加载失败，请稍后重试',
                          onRetry: () => _loadCatalog(force: true),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          children: [
                            const CartoonCard(
                              padding: EdgeInsets.fromLTRB(18, 16, 18, 16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'AI 对话',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 17,
                                    ),
                                  ),
                                  SizedBox(height: 4),
                                  Text(
                                    '自由聊、话题聊、场景聊分开练；词集入口已预留',
                                    style: TextStyle(
                                      color: AppTheme.muted,
                                      fontSize: 12,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            if (catalog.freeTalkEnabled) ...[
                              _FreeTalkCard(
                                onTap: () => _openChat(catalog.freeTalk),
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (catalog.wordSetTalkEnabled) ...[
                              _WordSetTalkCard(onTap: _openWordSetTalk),
                              const SizedBox(height: 12),
                            ],
                            _TopicEntryCard(
                              topicCount: catalog.chatTopics.length,
                              onTap: _openTopicList,
                            ),
                            const SizedBox(height: 12),
                            _SceneEntryCard(
                              sceneCount: catalog.chatScenes.length,
                              onTap: _openSceneList,
                            ),
                            const SizedBox(height: 12),
                            _RecentPracticeEntryCard(
                              onTap: _openRecentSessions,
                            ),
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 按话题练：分类 Tab + 两列具体话题
class PracticeTopicListPage extends StatefulWidget {
  const PracticeTopicListPage({
    super.key,
    required this.session,
  });

  final UserSession session;

  @override
  State<PracticeTopicListPage> createState() => _PracticeTopicListPageState();
}

class _PracticeTopicListPageState extends State<PracticeTopicListPage> {
  late String _category;

  @override
  void initState() {
    super.initState();
    final cats = PracticeCatalogService.instance.topicCategoryOrder;
    _category = cats.isNotEmpty ? cats.first : '';
  }

  List<String> get _categories =>
      PracticeCatalogService.instance.topicCategoryOrder;

  List<PracticeTopic> get _topicsInCategory {
    if (_category.isEmpty) return const [];
    return PracticeCatalogService.instance.chatTopics
        .where((t) => t.category == _category)
        .toList();
  }

  Future<void> _openChat(PracticeTopic topic) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PracticeChatPage(
          topic: topic,
          session: widget.session,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topics = _topicsInCategory;
    final categories = _categories;

    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('选择话题')),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 42,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: categories.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final name = categories[index];
                  final selected = name == _category;
                  return Material(
                    color: selected
                        ? AppTheme.primary
                        : const Color(0xFFF3F7FF),
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      onTap: () => setState(() => _category = name),
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Text(
                          name,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: selected ? Colors.white : AppTheme.ink,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 3.1,
                ),
                itemCount: topics.length,
                itemBuilder: (context, index) {
                  final topic = topics[index];
                  return _TopicGridTile(
                    topic: topic,
                    onTap: () => _openChat(topic),
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: () {
                      final pool =
                          PracticeCatalogService.instance.chatTopics;
                      if (pool.isEmpty) return;
                      _openChat(pool[Random().nextInt(pool.length)]);
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.buttonTeal,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const Text(
                      '随机话题',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 按场景练：情境开口，与话题分开
class PracticeSceneListPage extends StatelessWidget {
  const PracticeSceneListPage({
    super.key,
    required this.session,
  });

  final UserSession session;

  Future<void> _openChat(BuildContext context, PracticeTopic scene) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PracticeChatPage(
          topic: scene,
          session: session,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scenes = PracticeCatalogService.instance.chatScenes;

    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('选择场景')),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 3.1,
                ),
                itemCount: scenes.length,
                itemBuilder: (context, index) {
                  final scene = scenes[index];
                  return _TopicGridTile(
                    topic: scene,
                    onTap: () => _openChat(context, scene),
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: () {
                      if (scenes.isEmpty) return;
                      _openChat(
                        context,
                        scenes[Random().nextInt(scenes.length)],
                      );
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.buttonOrange,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const Text(
                      '随机场景',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PracticeChatPage extends StatefulWidget {
  const PracticeChatPage({
    super.key,
    required this.topic,
    required this.session,
    this.wordSet,
    this.resume,
  });

  final PracticeTopic topic;
  final UserSession session;
  final DemoWordSet? wordSet;
  final PracticeChatSessionRecord? resume;

  @override
  State<PracticeChatPage> createState() => _PracticeChatPageState();
}

class _PracticeChatPageState extends State<PracticeChatPage> {
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final Random _random = Random();

  static const _packSizeMin = 6;
  static const _packSizeMax = 10;
  static const _focusIdleTurnsBeforeAdvance = 3;

  final List<_PracticeMessage> _messages = [];
  final Set<String> _coveredWords = <String>{};
  final _asr = AsrService();
  final _ai = AiChatService();
  late String _sessionId;
  var _turn = 0;
  List<DemoWord> _sessionPack = [];
  DemoWord? _focusWord;
  var _focusIdleTurns = 0;
  var _packOfferInflight = false;
  var _voiceMode = false;
  var _recording = false;
  var _recognizing = false;
  var _coachThinking = false;
  var _chatGeneration = 0;
  var _hintVisible = false;
  var _hintLoading = false;
  var _hintRefreshing = false;
  String? _hintEn;
  String? _hintZh;
  String? _hintError;
  final Object _hintPlaybackKey = Object();
  var _bootstrapping = true;

  PracticeTopic get _topic => widget.topic;
  DemoWordSet? get _wordSet => widget.wordSet;
  bool get _hasWords => _wordSet != null && _wordSet!.words.isNotEmpty;
  bool get _packExhausted =>
      _sessionPack.isNotEmpty &&
      _sessionPack.every((w) => _coveredWords.contains(w.en)) &&
      _focusWord == null;
  int get _packProgressCount =>
      _sessionPack.where((w) => _coveredWords.contains(w.en)).length;

  @override
  void initState() {
    super.initState();
    PresenceService.instance.setStatus(OnlineUserStatus.studying);
    PracticeVoiceSettings.instance.ensureLoaded();
    final resume = widget.resume;
    if (resume != null) {
      _restoreSession(resume);
      _bootstrapping = false;
    } else {
      // 同话题（+词集）再进继续上场；只有右上角「开新对话」才换新会话
      unawaited(_bootstrapOrStart());
    }
  }

  Future<void> _bootstrapOrStart() async {
    final latest = await PracticeChatHistoryStore.instance.latestFor(
      topicId: _topic.id,
      wordSetId: _wordSet?.id,
    );
    if (!mounted) return;
    if (latest != null) {
      _restoreSession(latest);
      setState(() => _bootstrapping = false);
      return;
    }
    _bootstrapping = false;
    _startSession();
  }

  @override
  void dispose() {
    PresenceService.instance.setStatus(OnlineUserStatus.idle);
    unawaited(_persistSession());
    TtsService.instance.stop();
    _inputController.dispose();
    _inputFocus.dispose();
    _scrollController.dispose();
    _asr.dispose();
    super.dispose();
  }

  String _newSessionId() =>
      'p_${DateTime.now().millisecondsSinceEpoch}_${_random.nextInt(1 << 20)}';

  void _restoreSession(PracticeChatSessionRecord record) {
    _sessionId = record.id;
    _turn = record.turn;
    _focusIdleTurns = record.focusIdleTurns;
    _coveredWords
      ..clear()
      ..addAll(record.coveredWords);
    _messages
      ..clear()
      ..addAll(
        record.messages.map((m) {
          return m.role == 'learner'
              ? _PracticeMessage.learner(m.text)
              : _PracticeMessage.coach(m.text);
        }),
      );
    _restoreWordPack(record);
  }

  void _restoreWordPack(PracticeChatSessionRecord record) {
    _sessionPack = [];
    _focusWord = null;
    if (!_hasWords) return;

    final byEn = <String, DemoWord>{
      for (final w in _wordSet!.words) w.en: w,
    };
    for (final en in record.sessionPackEns) {
      final w = byEn[en];
      if (w != null) _sessionPack.add(w);
    }
    // 旧会话没有词包字段时，用已覆盖词 + 当前目标词兜底
    if (_sessionPack.isEmpty) {
      final seeds = <String>{
        ...record.coveredWords,
        if (record.focusWordEn != null) record.focusWordEn!,
      };
      for (final en in seeds) {
        final w = byEn[en];
        if (w != null) _sessionPack.add(w);
      }
    }
    if (_sessionPack.isEmpty) {
      _drawSessionPack(resetCovered: true);
      return;
    }

    final focusEn = record.focusWordEn;
    if (focusEn != null) {
      for (final w in _sessionPack) {
        if (w.en == focusEn) {
          _focusWord = w;
          break;
        }
      }
    }
    _focusWord ??= _pickFocusWord();
    if (_focusWord != null) _coveredWords.add(_focusWord!.en);
  }

  Future<void> _persistSession() async {
    final record = PracticeChatSessionRecord(
      id: _sessionId,
      topicId: _topic.id,
      topicTitle: _topic.title,
      wordSetId: _wordSet?.id,
      wordSetTitle: _wordSet?.title,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      turn: _turn,
      focusWordEn: _focusWord?.en,
      coveredWords: _coveredWords.toList(),
      sessionPackEns: [for (final w in _sessionPack) w.en],
      focusIdleTurns: _focusIdleTurns,
      messages: [
        for (final m in _messages)
          PracticeChatMessageRecord(
            role: m.role == _PracticeRole.learner ? 'learner' : 'coach',
            text: m.text,
          ),
      ],
    );
    await PracticeChatHistoryStore.instance.upsert(record);
  }

  List<DemoWord> _sampleSessionPack({Set<String>? avoid}) {
    final source = List<DemoWord>.from(_wordSet!.words);
    var pool = source
        .where((w) => w.kind != WordEntryKind.sentence)
        .toList();
    if (pool.length < _packSizeMin) pool = source;
    if (avoid != null && avoid.isNotEmpty) {
      final fresh = pool.where((w) => !avoid.contains(w.en)).toList();
      if (fresh.length >= _packSizeMin) pool = fresh;
    }
    pool.shuffle(_random);
    if (pool.isEmpty) return const [];
    final upper = min(_packSizeMax, pool.length);
    final lower = min(_packSizeMin, upper);
    final size = lower == upper
        ? upper
        : lower + _random.nextInt(upper - lower + 1);
    return pool.take(size).toList();
  }

  void _drawSessionPack({required bool resetCovered, Set<String>? avoid}) {
    if (!_hasWords) {
      _sessionPack = [];
      _focusWord = null;
      _focusIdleTurns = 0;
      return;
    }
    if (resetCovered) _coveredWords.clear();
    _sessionPack = _sampleSessionPack(avoid: avoid);
    _focusIdleTurns = 0;
    _focusWord = _pickFocusWord();
    if (_focusWord != null) _coveredWords.add(_focusWord!.en);
  }

  DemoWord? _pickFocusWord() {
    if (_sessionPack.isEmpty) return null;
    final remaining =
        _sessionPack.where((w) => !_coveredWords.contains(w.en)).toList();
    if (remaining.isEmpty) return null;
    return remaining[_random.nextInt(remaining.length)];
  }

  /// 返回是否刚把本场词包用完。
  bool _advanceFocusAfterLearner(String learnerText) {
    final focus = _focusWord;
    if (focus == null || _sessionPack.isEmpty) return false;
    final used = learnerText.toLowerCase().contains(focus.en.toLowerCase());
    if (used) {
      _focusIdleTurns = 0;
      return _moveToNextFocus();
    }
    _focusIdleTurns += 1;
    if (_focusIdleTurns >= _focusIdleTurnsBeforeAdvance) {
      _focusIdleTurns = 0;
      return _moveToNextFocus();
    }
    return false;
  }

  bool _moveToNextFocus() {
    if (_focusWord != null) _coveredWords.add(_focusWord!.en);
    final next = _pickFocusWord();
    _focusWord = next;
    if (next != null) {
      _coveredWords.add(next.en);
      return false;
    }
    return _sessionPack.isNotEmpty;
  }

  String _composeChatSystemPrompt() {
    final base = PracticeCatalogService.instance.composeSystemPrompt(_topic);
    if (_sessionPack.isEmpty) return base;
    final pack = _sessionPack.map((w) => '"${w.en}"').join(', ');
    final buf = StringBuffer(base)
      ..writeln()
      ..writeln(
        'Session word pack (weave in lightly when natural, not a quiz): $pack.',
      );
    final focus = _focusWord;
    if (focus != null) {
      buf.writeln(
        'Current focus word: "${focus.en}" (${focus.zh}). '
        'Gently encourage using it.',
      );
    }
    return buf.toString();
  }

  Future<void> _offerNewWordPackIfNeeded() async {
    if (!_packExhausted || _packOfferInflight || !mounted) return;
    _packOfferInflight = true;
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => const _WordPackDoneDialog(),
      );
      if (!mounted) return;
      if (ok == true) {
        final avoid = {for (final w in _sessionPack) w.en};
        setState(() {
          _drawSessionPack(resetCovered: true, avoid: avoid);
        });
        unawaited(_persistSession());
        final focus = _focusWord?.en;
        AppToast.show(
          context,
          focus == null ? '已换一组词' : '已换一组词，目标词 $focus',
        );
      }
    } finally {
      _packOfferInflight = false;
    }
  }

  List<AiChatMessage> _contextHistory() {
    final limit = PracticeChatHistoryStore.contextMessageLimit;
    final slice = _messages.length <= limit
        ? _messages
        : _messages.sublist(_messages.length - limit);
    return [
      for (final m in slice)
        AiChatMessage(
          role: m.role == _PracticeRole.learner ? 'user' : 'assistant',
          content: m.text,
        ),
    ];
  }

  Future<void> _confirmNewConversation() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => const _NewConversationConfirmDialog(),
    );
    if (ok != true || !mounted) return;
    await _persistSession();
    await TtsService.instance.stop();
    if (!mounted) return;
    _hintVisible = false;
    _hintEn = null;
    _hintZh = null;
    _hintError = null;
    _voiceMode = false;
    _startSession();
    AppToast.show(context, '已开新对话');
  }

  Future<void> _speakCoach(_PracticeMessage message) async {
    final cleaned = message.text.trim();
    if (cleaned.isEmpty) return;
    await PracticeVoiceSettings.instance.ensureLoaded();
    if (!PracticeVoiceSettings.instance.autoSpeak) return;
    try {
      // 绑定消息对象，气泡才能同步显示暂停并可点停
      await TtsService.instance.speak(cleaned, playbackKey: message);
    } on TtsException catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.message);
    } catch (_) {
      // 播报失败不打断对话
    }
  }

  Future<void> _toggleAutoSpeak() async {
    await PracticeVoiceSettings.instance.ensureLoaded();
    final next = !PracticeVoiceSettings.instance.autoSpeak;
    await PracticeVoiceSettings.instance.setAutoSpeak(next);
    if (!next) {
      await TtsService.instance.stop();
    }
    if (!mounted) return;
    AppToast.show(context, next ? '已开启自动播报' : '已关闭自动播报，仍可点播放');
  }

  Future<void> _openVoiceSettings() async {
    await PracticeVoiceSettings.instance.ensureLoaded();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return ListenableBuilder(
          listenable: PracticeVoiceSettings.instance,
          builder: (context, _) {
            final voice = PracticeVoiceSettings.instance;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE5EAF2),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      '对话播报',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '默认音色：${voice.summaryLabel}\n可在「我的 → 设置」修改性别与口音',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: voice.autoSpeak,
                      title: const Text(
                        '自动播报',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text('关闭后 AI 回复不自动朗读，仍可点播放'),
                      onChanged: (v) async {
                        await voice.setAutoSpeak(v);
                        if (!v) await TtsService.instance.stop();
                      },
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _startSession();
                        },
                        child: const Text('重新开始本轮对话'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _startSession() {
    _bootstrapping = false;
    _sessionId = _newSessionId();
    _turn = 0;
    _packOfferInflight = false;
    _drawSessionPack(resetCovered: true);
    _chatGeneration++;
    _messages.clear();
    _coachThinking = true;
    setState(() {});
    _jumpToBottom();
    unawaited(_loadAiOpener());
  }

  Future<void> _loadAiOpener() async {
    final generation = _chatGeneration;
    try {
      final opener = await _ai.generatePracticeOpener(
        title: _topic.title,
        subtitle: _topic.subtitle,
        category: _topic.category,
        isFreeTalk: _topic.isFreeTalk,
        isScene: _topic.isScene,
        aiRole: _topic.aiRole,
        learnerRole: _topic.learnerRole,
        focusWord: _focusWord?.en,
        wordSetTitle: _wordSet?.title,
        wordPack: [for (final w in _sessionPack) w.en],
        topicSystemPrompt: _topic.systemPrompt,
      );
      if (!mounted || generation != _chatGeneration) return;
      final coachMsg = _PracticeMessage.coach(opener);
      final speakTask = _speakCoach(coachMsg);
      setState(() {
        _coachThinking = false;
        _messages
          ..clear()
          ..add(coachMsg);
      });
      _jumpToBottom();
      unawaited(_persistSession());
      unawaited(speakTask);
    } on AiChatException catch (e) {
      if (!mounted || generation != _chatGeneration) return;
      setState(() => _coachThinking = false);
      AppToast.show(context, e.message);
    } catch (_) {
      if (!mounted || generation != _chatGeneration) return;
      setState(() => _coachThinking = false);
      AppToast.show(context, '服务器繁忙，请稍后重试');
    }
  }

  void _jumpToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _sendLearnerMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _coachThinking) return;

    final generation = ++_chatGeneration;
    await TtsService.instance.stop();
    _inputController.clear();
    setState(() {
      _messages.add(_PracticeMessage.learner(trimmed));
      _coachThinking = true;
    });
    _jumpToBottom();

    try {
      final reply = await _ai.chat(
        messages: _contextHistory(),
        systemPrompt: _composeChatSystemPrompt(),
        focusWord: _focusWord?.en,
      );
      if (!mounted || generation != _chatGeneration) return;
      final coachMsg = _PracticeMessage.coach(reply);
      // 先拉 TTS（与上屏并行），缩短「字出来了还要等一会儿才出声」
      final speakTask = _speakCoach(coachMsg);
      var packDone = false;
      setState(() {
        _coachThinking = false;
        _turn += 1;
        packDone = _advanceFocusAfterLearner(trimmed);
        _messages.add(coachMsg);
      });
      _jumpToBottom();
      unawaited(_persistSession());
      unawaited(speakTask);
      if (packDone) unawaited(_offerNewWordPackIfNeeded());
    } on AiChatException catch (e) {
      if (!mounted || generation != _chatGeneration) return;
      setState(() => _coachThinking = false);
      unawaited(_persistSession());
      AppToast.show(context, e.message);
    } catch (_) {
      if (!mounted || generation != _chatGeneration) return;
      setState(() => _coachThinking = false);
      unawaited(_persistSession());
      AppToast.show(context, '服务器繁忙，请稍后重试');
    }
  }

  void _editLearnerMessage(_PracticeMessage message) {
    final idx = _messages.indexWhere((m) => identical(m, message));
    if (idx < 0 || message.role != _PracticeRole.learner) return;

    _chatGeneration++;
    unawaited(TtsService.instance.stop());
    final text = message.text;
    setState(() {
      _messages.removeRange(idx, _messages.length);
      _coachThinking = false;
      _voiceMode = false;
    });
    _inputController.text = text;
    _inputController.selection = TextSelection.collapsed(offset: text.length);
    _inputFocus.requestFocus();
  }

  void _recallLearnerMessage(_PracticeMessage message) {
    final idx = _messages.indexWhere((m) => identical(m, message));
    if (idx < 0 || message.role != _PracticeRole.learner) return;

    _chatGeneration++;
    unawaited(TtsService.instance.stop());
    setState(() {
      var end = idx + 1;
      while (end < _messages.length &&
          _messages[end].role == _PracticeRole.coach) {
        end++;
      }
      _messages.removeRange(idx, end);
      _coachThinking = false;
    });
    unawaited(_persistSession());
    AppToast.show(context, '已撤回');
  }

  void _toggleInputMode() {
    if (_recording) {
      unawaited(_onVoiceCancel());
    }
    setState(() {
      _voiceMode = !_voiceMode;
      _recording = false;
    });
    if (_voiceMode) {
      _inputFocus.unfocus();
    } else {
      _inputFocus.requestFocus();
    }
  }

  Future<void> _onVoiceStart() async {
    if (!_voiceMode || _recording || _recognizing || _coachThinking) return;
    await TtsService.instance.stop();
    try {
      await _asr.startRecording();
    } on AsrException catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.message);
      return;
    } catch (_) {
      if (!mounted) return;
      AppToast.show(context, '无法开始录音');
      return;
    }
    if (!mounted) return;
    setState(() => _recording = true);
  }

  Future<void> _onVoiceCancel() async {
    if (!_recording) return;
    await _asr.cancelRecording();
    if (!mounted) return;
    setState(() => _recording = false);
  }

  Future<void> _onVoiceSend() async {
    if (!_recording || _recognizing) return;
    setState(() {
      _recording = false;
      _recognizing = true;
    });
    try {
      final text = await _asr.stopAndRecognize(language: 'en-US');
      if (!mounted) return;
      setState(() {
        _recognizing = false;
        if (_hintVisible) {
          _hintVisible = false;
          _hintError = null;
        }
      });
      _sendLearnerMessage(text);
    } on AsrException catch (e) {
      if (!mounted) return;
      setState(() => _recognizing = false);
      AppToast.show(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _recognizing = false);
      AppToast.show(context, '识别失败，请重试');
    }
  }

  Future<void> _showAnswerHints() async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _hintVisible = true;
      _hintError = null;
    });
    await _loadReplyHint(force: _hintEn == null);
  }

  void _closeReplyHint() {
    unawaited(TtsService.instance.stop());
    setState(() {
      _hintVisible = false;
      _hintRefreshing = false;
      _hintError = null;
    });
  }

  Future<void> _loadReplyHint({bool force = true}) async {
    if (!force && _hintEn != null) return;
    final refreshing = _hintEn != null;
    setState(() {
      if (refreshing) {
        _hintRefreshing = true;
      } else {
        _hintLoading = true;
      }
      _hintError = null;
    });
    try {
      final hint = await _ai.generateReplyHint(
        history: _contextHistory(),
        focusWord: _focusWord?.en,
      );
      if (!mounted) return;
      setState(() {
        _hintEn = hint.en;
        _hintZh = hint.zh;
        _hintLoading = false;
        _hintRefreshing = false;
      });
    } on AiChatException catch (e) {
      if (!mounted) return;
      setState(() {
        _hintLoading = false;
        _hintRefreshing = false;
        _hintError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hintLoading = false;
        _hintRefreshing = false;
        _hintError = '生成提示失败，请重试';
      });
    }
  }

  Future<void> _speakReplyHint() async {
    final text = _hintEn?.trim() ?? '';
    if (text.isEmpty) return;
    final tts = TtsService.instance;
    if (identical(tts.activePlayback.value, _hintPlaybackKey)) {
      await tts.stop();
      return;
    }
    try {
      await tts.speak(text, playbackKey: _hintPlaybackKey);
    } on TtsException catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.message);
    } catch (_) {}
  }

  void _sendReplyHint() {
    final text = _hintEn?.trim() ?? '';
    if (text.isEmpty) return;
    unawaited(TtsService.instance.stop());
    _closeReplyHint();
    unawaited(_sendLearnerMessage(text));
  }

  Future<void> _speakFromReplyHint() async {
    unawaited(TtsService.instance.stop());
    setState(() {
      _voiceMode = true;
    });
    _inputFocus.unfocus();
    await _onVoiceStart();
  }

  @override
  Widget build(BuildContext context) {
    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(_topic.title),
          actions: [
            IconButton(
              tooltip: '开新对话',
              onPressed: _confirmNewConversation,
              icon: const Icon(Icons.maps_ugc_outlined),
            ),
            ListenableBuilder(
              listenable: PracticeVoiceSettings.instance,
              builder: (context, _) {
                final on = PracticeVoiceSettings.instance.autoSpeak;
                return IconButton(
                  tooltip: on ? '关闭自动播报' : '开启自动播报',
                  onPressed: _toggleAutoSpeak,
                  icon: Icon(
                    on
                        ? Icons.volume_up_rounded
                        : Icons.volume_off_rounded,
                  ),
                );
              },
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: ListenableBuilder(
                listenable: PracticeVoiceSettings.instance,
                builder: (context, _) {
                  final voice = PracticeVoiceSettings.instance;
                  final focus = _focusWord;
                  final subtitle = [
                    if (_wordSet != null)
                      _wordSet!.title
                    else if (_topic.isFreeTalk)
                      '自由聊'
                    else if (!_topic.isScene)
                      _topic.subtitle,
                    if (_sessionPack.isNotEmpty)
                      focus != null
                          ? '目标词 ${focus.en} · $_packProgressCount/${_sessionPack.length}'
                          : '词包已练完 · ${_sessionPack.length}/${_sessionPack.length}',
                  ].join(' · ');
                  return CartoonCard(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                gradient:
                                    LinearGradient(colors: _topic.colors),
                              ),
                              child: Icon(
                                _topic.icon,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _topic.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                  if (subtitle.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: AppTheme.muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            InkWell(
                              onTap: _openVoiceSettings,
                              borderRadius: BorderRadius.circular(12),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      voice.summaryLabel,
                                      style: const TextStyle(
                                        color: AppTheme.primary,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    const Icon(
                                      Icons.expand_more_rounded,
                                      size: 18,
                                      color: AppTheme.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_topic.isScene &&
                            _topic.aiRole.isNotEmpty &&
                            _topic.learnerRole.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          _SceneRoleBar(
                            aiRole: _topic.aiRole,
                            learnerRole: _topic.learnerRole,
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  ListView(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    children: [
                      for (final message in _messages) ...[
                        _MessageBubble(
                          message: message,
                          session: widget.session,
                          coachLabel: _topic.isScene && _topic.aiRole.isNotEmpty
                              ? _topic.aiRole
                              : null,
                          learnerLabel: _topic.isScene &&
                                  _topic.learnerRole.isNotEmpty
                              ? _topic.learnerRole
                              : null,
                          onEditLearner: message.role == _PracticeRole.learner
                              ? () => _editLearnerMessage(message)
                              : null,
                          onRecallLearner:
                              message.role == _PracticeRole.learner
                                  ? () => _recallLearnerMessage(message)
                                  : null,
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (_bootstrapping || _coachThinking) ...[
                        _ThinkingBubble(
                          coachLabel: _topic.isScene && _topic.aiRole.isNotEmpty
                              ? _topic.aiRole
                              : null,
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            if (_recording)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: CartoonCard(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                    child: _VoiceRecordingPanel(
                      onCancel: _onVoiceCancel,
                      onSend: _onVoiceSend,
                    ),
                  ),
                ),
              )
            else if (_hintVisible)
              _DialogHintPanel(
                loading: _hintLoading,
                refreshing: _hintRefreshing,
                en: _hintEn,
                zh: _hintZh,
                error: _hintError,
                playbackKey: _hintPlaybackKey,
                onClose: _closeReplyHint,
                onRegenerate: () => _loadReplyHint(force: true),
                onPlay: _speakReplyHint,
                onSpeak: _speakFromReplyHint,
                onSend: _sendReplyHint,
              )
            else
              _ComposerBar(
                controller: _inputController,
                focusNode: _inputFocus,
                voiceMode: _voiceMode,
                recording: false,
                onToggleMode: _toggleInputMode,
                onHint: _showAnswerHints,
                onSend: () => _sendLearnerMessage(_inputController.text),
                onVoiceStart: _onVoiceStart,
                onVoiceSend: _onVoiceSend,
                onVoiceCancel: _onVoiceCancel,
              ),
          ],
        ),
      ),
    );
  }
}

class _DialogHintPanel extends StatelessWidget {
  const _DialogHintPanel({
    required this.loading,
    required this.refreshing,
    required this.en,
    required this.zh,
    required this.error,
    required this.playbackKey,
    required this.onClose,
    required this.onRegenerate,
    required this.onPlay,
    required this.onSpeak,
    required this.onSend,
  });

  final bool loading;
  final bool refreshing;
  final String? en;
  final String? zh;
  final String? error;
  final Object playbackKey;
  final VoidCallback onClose;
  final VoidCallback onRegenerate;
  final VoidCallback onPlay;
  final VoidCallback onSpeak;
  final VoidCallback onSend;

  static const _teal = Color(0xFF4EBEB2);

  @override
  Widget build(BuildContext context) {
    final hasText = (en ?? '').trim().isNotEmpty;
    final busy = loading || refreshing;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Material(
          color: Colors.white,
          elevation: 2,
          shadowColor: const Color(0x22000000),
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      '对话提示',
                      style: TextStyle(
                        color: AppTheme.muted,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _miniIcon(
                      icon: Icons.refresh_rounded,
                      onTap: busy ? null : onRegenerate,
                    ),
                    const SizedBox(width: 4),
                    ValueListenableBuilder<Object?>(
                      valueListenable: TtsService.instance.activePlayback,
                      builder: (context, playing, _) {
                        final isPlaying = identical(playing, playbackKey);
                        return _miniIcon(
                          icon: isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          onTap: hasText && !busy ? onPlay : null,
                        );
                      },
                    ),
                    if (refreshing) ...[
                      const SizedBox(width: 8),
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ],
                    const Spacer(),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: onClose,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppTheme.muted,
                      ),
                    ),
                  ],
                ),
                if (loading && !hasText)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                else if (error != null && !hasText)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 8, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          error!,
                          style: const TextStyle(color: Color(0xFFF07A9F)),
                        ),
                        TextButton(
                          onPressed: onRegenerate,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  )
                else ...[
                  AnimatedOpacity(
                    opacity: refreshing ? 0.55 : 1,
                    duration: const Duration(milliseconds: 160),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Text(
                            en ?? '',
                            style: const TextStyle(
                              fontSize: 15,
                              height: 1.45,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.ink,
                            ),
                          ),
                        ),
                        if ((zh ?? '').trim().isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Text(
                              zh!,
                              style: const TextStyle(
                                fontSize: 14,
                                height: 1.45,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF4A4F5C),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: const TextStyle(
                        color: Color(0xFFF07A9F),
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _GradientSpeakButton(onTap: onSpeak),
                      ),
                      const SizedBox(width: 10),
                      Material(
                        color: const Color(0xFFF3F5F9),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: hasText && !busy ? onSend : null,
                          child: const SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(
                              Icons.send_rounded,
                              color: AppTheme.ink,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniIcon({
    required IconData icon,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: const Color(0xFFE8F8F6),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 28,
          height: 28,
          child: Icon(icon, size: 16, color: _teal),
        ),
      ),
    );
  }
}

class _GradientSpeakButton extends StatelessWidget {
  const _GradientSpeakButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: const LinearGradient(
            colors: [Color(0xFFF5C0D4), Color(0xFFF07A9F)],
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: onTap,
            child: const Center(
              child: Text(
                '点击说话',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CatalogErrorView extends StatelessWidget {
  const _CatalogErrorView({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 42,
              color: AppTheme.muted,
            ),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: 1.4,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              height: 46,
              child: FilledButton(
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.button,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: const Text(
                  '重试',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FreeTalkCard extends StatelessWidget {
  const _FreeTalkCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final topic = PracticeCatalogService.instance.freeTalk;
    return CartoonCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(
                colors: [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
              ),
            ),
            child: const Icon(
              Icons.forum_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  topic.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  topic.subtitle,
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFEAF1FF),
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Text(
              '开始',
              style: TextStyle(
                color: AppTheme.primary,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WordSetTalkCard extends StatelessWidget {
  const _WordSetTalkCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final topic = PracticeCatalogService.instance.wordSetTalk;
    return CartoonCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(
                colors: [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
              ),
            ),
            child: const Icon(
              Icons.menu_book_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  topic.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  topic.subtitle.isNotEmpty ? topic.subtitle : '用这组词自由开口',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFE8F8F5),
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Text(
              '开始',
              style: TextStyle(
                color: Color(0xFF4EBEB2),
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopicEntryCard extends StatelessWidget {
  const _TopicEntryCard({
    required this.topicCount,
    required this.onTap,
  });

  final int topicCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(
                colors: [Color(0xFFF0B060), Color(0xFFF08A68)],
              ),
            ),
            child: const Icon(
              Icons.topic_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '按话题聊',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$topicCount 个话题，分类挑选',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
        ],
      ),
    );
  }
}

class _SceneEntryCard extends StatelessWidget {
  const _SceneEntryCard({
    required this.sceneCount,
    required this.onTap,
  });

  final int sceneCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(
                colors: [Color(0xFFF5C78A), Color(0xFFF0A85C)],
              ),
            ),
            child: const Icon(
              Icons.theater_comedy_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '按场景聊',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$sceneCount 个情境，点餐、问路、报到等',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
        ],
      ),
    );
  }
}

class _NewConversationConfirmDialog extends StatelessWidget {
  const _NewConversationConfirmDialog();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 36),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '开新对话',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              '当前这场会留在「最近练习」里，这里清屏开始新的一场。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 28),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.ink,
                        side: const BorderSide(color: AppTheme.ink, width: 1.2),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('开新对话'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, false),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.button,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('再想想'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentPracticeEntryCard extends StatelessWidget {
  const _RecentPracticeEntryCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(
                colors: [Color(0xFFB8C1EC), Color(0xFF6C7AE0)],
              ),
            ),
            child: const Icon(
              Icons.history_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '最近练习',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  '继续上次聊过的几场，可随时开新对话',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
        ],
      ),
    );
  }
}

class _WordPackDoneDialog extends StatelessWidget {
  const _WordPackDoneDialog();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 36),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '这组词练完了',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              '要不要再抽一轮新词继续聊？也可以先自由聊。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 28),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.ink,
                        side: const BorderSide(color: AppTheme.ink, width: 1.2),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('再抽一轮'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, false),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.button,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('先自由聊'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DeleteRecentPracticeConfirmDialog extends StatelessWidget {
  const _DeleteRecentPracticeConfirmDialog({required this.topicTitle});

  final String topicTitle;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 36),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '删除练习',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '确定删除「$topicTitle」这场练习记录吗？删除后无法恢复。',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 28),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.ink,
                        side: const BorderSide(color: AppTheme.ink, width: 1.2),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('删除'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, false),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.button,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('再想想'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentPracticeSheet extends StatefulWidget {
  const _RecentPracticeSheet();

  @override
  State<_RecentPracticeSheet> createState() => _RecentPracticeSheetState();
}

class _RecentPracticeSheetState extends State<_RecentPracticeSheet> {
  var _loading = true;
  List<PracticeChatSessionRecord> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await PracticeChatHistoryStore.instance.listRecent();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _delete(PracticeChatSessionRecord item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _DeleteRecentPracticeConfirmDialog(
        topicTitle: item.topicTitle,
      ),
    );
    if (ok != true || !mounted) return;
    await PracticeChatHistoryStore.instance.remove(item.id);
    await _load();
  }

  String _timeLabel(int ms) {
    if (ms <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    final sameDay =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;
    final hm =
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    if (sameDay) return '今天 $hm';
    return '${dt.month}/${dt.day} $hm';
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
    return SafeArea(
      child: SizedBox(
        height: maxHeight,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5E7EB),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                '最近练习',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
              const SizedBox(height: 4),
              Text(
                '本地最多保留 ${PracticeChatHistoryStore.maxSessions} 场',
                style: const TextStyle(color: AppTheme.muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              if (_loading)
                const Expanded(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_items.isEmpty)
                const Expanded(
                  child: Center(
                    child: Text(
                      '还没有练习记录\n聊几句后再回来续聊',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.muted, height: 1.4),
                    ),
                  ),
                )
              else
                Expanded(
                  child: ListView.separated(
                    itemCount: _items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = _items[index];
                      final subtitle = [
                        if (item.wordSetTitle != null &&
                            item.wordSetTitle!.isNotEmpty)
                          item.wordSetTitle!,
                        _timeLabel(item.updatedAtMs),
                      ].where((e) => e.isNotEmpty).join(' · ');
                      return Material(
                        color: const Color(0xFFF7F8FC),
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => Navigator.pop(context, item),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.topicTitle,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                        ),
                                      ),
                                      if (subtitle.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          subtitle,
                                          style: const TextStyle(
                                            color: AppTheme.muted,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 4),
                                      Text(
                                        item.preview,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          height: 1.35,
                                          color: AppTheme.ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: '删除',
                                  onPressed: () => _delete(item),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    color: AppTheme.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopicGridTile extends StatelessWidget {
  const _TopicGridTile({required this.topic, required this.onTap});

  final PracticeTopic topic;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFF3F0FF),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Center(
            child: Text(
              topic.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                height: 1.25,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
class _ComposerBar extends StatelessWidget {
  const _ComposerBar({
    required this.controller,
    required this.focusNode,
    required this.voiceMode,
    required this.recording,
    required this.onToggleMode,
    required this.onHint,
    required this.onSend,
    required this.onVoiceStart,
    required this.onVoiceSend,
    required this.onVoiceCancel,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool voiceMode;
  final bool recording;
  final VoidCallback onToggleMode;
  final VoidCallback onHint;
  final VoidCallback onSend;
  final VoidCallback onVoiceStart;
  final VoidCallback onVoiceSend;
  final VoidCallback onVoiceCancel;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: CartoonCard(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: recording
              ? _VoiceRecordingPanel(
                  onCancel: onVoiceCancel,
                  onSend: onVoiceSend,
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: '提示回答',
                      onPressed: onHint,
                      icon: const Icon(Icons.lightbulb_outline_rounded),
                      color: AppTheme.primary,
                    ),
                    IconButton(
                      tooltip: voiceMode ? '切换键盘' : '切换语音',
                      onPressed: onToggleMode,
                      icon: Icon(
                        voiceMode
                            ? Icons.keyboard_alt_outlined
                            : Icons.mic_none_rounded,
                      ),
                      color: AppTheme.ink,
                    ),
                    Expanded(
                      child: voiceMode
                          ? _TapToTalkButton(onStart: onVoiceStart)
                          : TextField(
                              controller: controller,
                              focusNode: focusNode,
                              minLines: 1,
                              maxLines: 4,
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => onSend(),
                              decoration: const InputDecoration(
                                hintText: '用英文回复…',
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 10,
                                ),
                              ),
                            ),
                    ),
                    if (!voiceMode) ...[
                      const SizedBox(width: 4),
                      FilledButton(
                        onPressed: onSend,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(64, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('发送'),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

class _TapToTalkButton extends StatelessWidget {
  const _TapToTalkButton({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return _GradientSpeakButton(onTap: onStart);
  }
}

class _VoiceRecordingPanel extends StatefulWidget {
  const _VoiceRecordingPanel({
    required this.onCancel,
    required this.onSend,
  });

  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  State<_VoiceRecordingPanel> createState() => _VoiceRecordingPanelState();
}

class _VoiceRecordingPanelState extends State<_VoiceRecordingPanel>
    with SingleTickerProviderStateMixin {
  static const _maxSeconds = 60;

  late final AnimationController _wave;
  Timer? _tick;
  var _remaining = _maxSeconds;
  var _finishing = false;

  @override
  void initState() {
    super.initState();
    _wave = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _finishing) return;
      if (_remaining <= 1) {
        _finishByTimeout();
        return;
      }
      setState(() => _remaining -= 1);
    });
  }

  void _finishByTimeout() {
    if (_finishing) return;
    _finishing = true;
    _tick?.cancel();
    setState(() => _remaining = 0);
    widget.onSend();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _wave.dispose();
    super.dispose();
  }

  String get _timeLabel {
    final m = (_remaining ~/ 60).toString().padLeft(2, '0');
    final s = (_remaining % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final urgent = _remaining <= 10;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _timeLabel,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: urgent ? const Color(0xFFF07A9F) : AppTheme.ink,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _roundAction(
                background: const Color(0xFFF1F3F7),
                icon: Icons.close_rounded,
                iconColor: AppTheme.muted,
                onTap: _finishing ? null : widget.onCancel,
              ),
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: AnimatedBuilder(
                    animation: _wave,
                    builder: (context, _) {
                      return CustomPaint(
                        painter: _VoiceWavePainter(progress: _wave.value),
                        size: Size.infinite,
                      );
                    },
                  ),
                ),
              ),
              _roundAction(
                background: const Color(0xFF4EBEB2),
                icon: Icons.send_rounded,
                iconColor: Colors.white,
                onTap: _finishing ? null : widget.onSend,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _roundAction({
    required Color background,
    required IconData icon,
    required Color iconColor,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: background,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: iconColor, size: 22),
        ),
      ),
    );
  }
}

class _VoiceWavePainter extends CustomPainter {
  _VoiceWavePainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;

    final midY = size.height / 2;
    final path = Path();
    const steps = 48;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final x = t * size.width;
      final amp = size.height *
          0.32 *
          (0.45 + 0.55 * sin((t * 4 + progress * 2) * pi * 2).abs());
      final y = midY + sin((t * 3.2 + progress) * pi * 2) * amp;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final rect = Offset.zero & size;
    paint.shader = const LinearGradient(
      colors: [
        Color(0xFFE6F8EF),
        Color(0xFF4EBEB2),
        Color(0xFF7B61FF),
        Color(0xFFF07A9F),
      ],
    ).createShader(rect);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _VoiceWavePainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

class _SceneRoleBar extends StatelessWidget {
  const _SceneRoleBar({
    required this.aiRole,
    required this.learnerRole,
  });

  final String aiRole;
  final String learnerRole;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _RoleChip(
            prefix: 'AI',
            role: aiRole,
            color: const Color(0xFF4EBEB2),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _RoleChip(
            prefix: '我',
            role: learnerRole,
            color: const Color(0xFF5B84EA),
          ),
        ),
      ],
    );
  }
}

class _RoleChip extends StatelessWidget {
  const _RoleChip({
    required this.prefix,
    required this.role,
    required this.color,
  });

  final String prefix;
  final String role;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Text(
            prefix,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              role,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatefulWidget {
  const _MessageBubble({
    required this.message,
    required this.session,
    this.coachLabel,
    this.learnerLabel,
    this.onEditLearner,
    this.onRecallLearner,
  });

  final _PracticeMessage message;
  final UserSession session;
  final String? coachLabel;
  final String? learnerLabel;
  final VoidCallback? onEditLearner;
  final VoidCallback? onRecallLearner;

  @override
  State<_MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<_MessageBubble> {
  static const _actionTeal = Color(0xFF4EBEB2);
  final _ai = AiChatService();
  var _translating = false;

  _PracticeMessage get message => widget.message;
  bool get _isCoach => message.role == _PracticeRole.coach;
  bool get _hasText => message.text.trim().isNotEmpty;
  bool get _showCoachActions => _isCoach && _hasText;
  bool get _showLearnerActions => !_isCoach && _hasText;

  Future<void> _togglePlay() async {
    final tts = TtsService.instance;
    if (identical(tts.activePlayback.value, message)) {
      await tts.stop();
      return;
    }
    try {
      await tts.speak(message.text, playbackKey: message);
    } on TtsException catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppToast.show(context, '播放失败');
    }
  }

  Future<void> _toggleTranslate() async {
    if (message.showTranslation) {
      setState(() => message.showTranslation = false);
      return;
    }
    if (message.translation != null && message.translation!.isNotEmpty) {
      setState(() => message.showTranslation = true);
      return;
    }
    setState(() => _translating = true);
    try {
      final zh = await _ai.translate(message.text);
      if (!mounted) return;
      setState(() {
        message.translation = zh;
        message.showTranslation = true;
        _translating = false;
      });
    } on AiChatException catch (e) {
      if (!mounted) return;
      setState(() => _translating = false);
      AppToast.show(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _translating = false);
      AppToast.show(context, '翻译失败');
    }
  }

  Future<void> _copyText() async {
    final buf = StringBuffer(message.text);
    if (message.showTranslation &&
        message.translation != null &&
        message.translation!.isNotEmpty) {
      buf.writeln();
      buf.write(message.translation);
    }
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    if (!mounted) return;
    AppToast.show(context, '已复制');
  }

  Widget _messageBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WordTapText(
          text: message.text,
          onWordTap: (word) => showWordMeaningSheet(context, word: word),
          style: const TextStyle(
            height: 1.45,
            fontWeight: FontWeight.w600,
            fontSize: 15,
            color: AppTheme.ink,
          ),
        ),
        if (message.showTranslation &&
            message.translation != null &&
            message.translation!.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            message.translation!,
            style: const TextStyle(
              height: 1.45,
              fontSize: 14,
              color: Color(0xFF4A4F5C),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
    );
  }

  Widget _circleAction({
    required Widget child,
    required VoidCallback? onTap,
    Color background = const Color(0xFFE8F8F6),
  }) {
    return Material(
      color: background,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Center(child: child),
        ),
      ),
    );
  }

  Widget _actionBar() {
    return ValueListenableBuilder<Object?>(
      valueListenable: TtsService.instance.activePlayback,
      builder: (context, playing, _) {
        final isPlaying = identical(playing, message);
        return Row(
          children: [
            _circleAction(
              onTap: _togglePlay,
              child: Icon(
                isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 20,
                color: _actionTeal,
              ),
            ),
            const SizedBox(width: 8),
            _circleAction(
              onTap: _translating ? null : _toggleTranslate,
              background: message.showTranslation
                  ? const Color(0xFFD7F3EF)
                  : const Color(0xFFE8F8F6),
              child: _translating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _actionTeal,
                      ),
                    )
                  : CustomPaint(
                      size: const Size(18, 18),
                      painter: _EnZhSwapIconPainter(
                        color: _actionTeal,
                        active: message.showTranslation,
                      ),
                    ),
            ),
            const Spacer(),
            Builder(
              builder: (btnCtx) => _circleAction(
                background: const Color(0xFFF1F3F7),
                onTap: () => _openBubbleMoreMenu(btnCtx, forLearner: false),
                child: const Icon(
                  Icons.more_horiz_rounded,
                  size: 18,
                  color: AppTheme.muted,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  PopupMenuItem<String> _menuItem({
    required String value,
    required String label,
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
  }) {
    return PopupMenuItem<String>(
      value: value,
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 16, color: iconColor),
          ),
          const SizedBox(width: 10),
          Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppTheme.ink,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openBubbleMoreMenu(
    BuildContext buttonContext, {
    required bool forLearner,
  }) async {
    final box = buttonContext.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(buttonContext).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) {
      await _copyText();
      return;
    }

    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    final size = box.size;
    final anchor = RelativeRect.fromRect(
      Rect.fromLTWH(topLeft.dx, topLeft.dy, size.width, size.height),
      Offset.zero & overlay.size,
    );

    final items = <PopupMenuEntry<String>>[
      _menuItem(
        value: 'copy',
        label: '复制',
        icon: Icons.copy_rounded,
        iconColor: const Color(0xFF5B84EA),
        iconBg: const Color(0xFFEEF3FF),
      ),
      if (forLearner) ...[
        _menuItem(
          value: 'edit',
          label: '修改',
          icon: Icons.edit_rounded,
          iconColor: const Color(0xFF4EBEB2),
          iconBg: const Color(0xFFE8F8F6),
        ),
        _menuItem(
          value: 'recall',
          label: '撤回',
          icon: Icons.undo_rounded,
          iconColor: const Color(0xFFE85D4C),
          iconBg: const Color(0xFFFFF0EE),
        ),
      ],
    ];

    // 先收起键盘，避免关菜单时点击穿透把输入框重新聚焦
    FocusManager.instance.primaryFocus?.unfocus();

    final selected = await showMenu<String>(
      context: buttonContext,
      position: anchor,
      elevation: 6,
      shadowColor: const Color(0x33000000),
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      items: items,
    );
    if (!mounted) return;

    if (selected == null) {
      // 点空白关闭时，同一击可能落到输入框，延后卸焦点吞掉穿透
      WidgetsBinding.instance.addPostFrameCallback((_) {
        FocusManager.instance.primaryFocus?.unfocus();
        Future<void>.delayed(const Duration(milliseconds: 50), () {
          FocusManager.instance.primaryFocus?.unfocus();
        });
      });
      return;
    }

    if (selected == 'copy') {
      await _copyText();
      FocusManager.instance.primaryFocus?.unfocus();
    } else if (selected == 'edit') {
      widget.onEditLearner?.call();
    } else if (selected == 'recall') {
      widget.onRecallLearner?.call();
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  Widget _learnerActionBar() {
    return Row(
      children: [
        _circleAction(
          onTap: _translating ? null : _toggleTranslate,
          background: message.showTranslation
              ? const Color(0xFFD7F3EF)
              : const Color(0xFFE8F8F6),
          child: _translating
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: _actionTeal,
                  ),
                )
              : CustomPaint(
                  size: const Size(18, 18),
                  painter: _EnZhSwapIconPainter(
                    color: _actionTeal,
                    active: message.showTranslation,
                  ),
                ),
        ),
        const Spacer(),
        Builder(
          builder: (btnCtx) => _circleAction(
            background: const Color(0xFFF1F3F7),
            onTap: () => _openBubbleMoreMenu(btnCtx, forLearner: true),
            child: const Icon(
              Icons.more_horiz_rounded,
              size: 18,
              color: AppTheme.muted,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openLearnerFeedback(SuggestionTab tab) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await showSuggestionSheet(
      context,
      text: message.text,
      initialTab: tab,
      cached: message.suggestionFeedback,
      onLoaded: (value) => message.suggestionFeedback = value,
    );
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      FocusManager.instance.primaryFocus?.unfocus();
      Future<void>.delayed(const Duration(milliseconds: 50), () {
        FocusManager.instance.primaryFocus?.unfocus();
      });
    });
    setState(() {});
  }

  Widget _feedbackPill({
    required String label,
    required Color background,
    required Widget trailing,
    required VoidCallback onTap,
  }) {
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 10, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.ink,
                ),
              ),
              const SizedBox(width: 6),
              trailing,
            ],
          ),
        ),
      ),
    );
  }

  Widget _learnerFeedbackPills() {
    return _feedbackPill(
      label: '优化建议',
      background: const Color(0xFFE8F7FB),
      trailing: const Icon(
        Icons.play_arrow_rounded,
        size: 16,
        color: AppTheme.ink,
      ),
      onTap: () => _openLearnerFeedback(SuggestionTab.express),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isCoach = _isCoach;
    final bubbleColor = isCoach ? Colors.white : const Color(0xFFDDF7F2);
    final roleLabel = isCoach ? widget.coachLabel : widget.learnerLabel;

    return Row(
      mainAxisAlignment:
          isCoach ? MainAxisAlignment.start : MainAxisAlignment.end,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isCoach) ...[
          const CircleAvatar(
            radius: 16,
            backgroundColor: Color(0xFF4EBEB2),
            child: Icon(Icons.smart_toy_rounded, size: 18, color: Colors.white),
          ),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Column(
            crossAxisAlignment:
                isCoach ? CrossAxisAlignment.start : CrossAxisAlignment.end,
            children: [
              if (roleLabel != null) ...[
                Text(
                  roleLabel,
                  style: TextStyle(
                    color: isCoach
                        ? const Color(0xFF4EBEB2)
                        : const Color(0xFF5B84EA),
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 4),
              ],
              Container(
                padding:
                    const EdgeInsets.fromLTRB(14, 12, 14, 10),
                decoration: BoxDecoration(
                  color: bubbleColor,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: isCoach
                      ? [
                          BoxShadow(
                            color: const Color(0xFF5B84EA)
                                .withValues(alpha: 0.06),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : null,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _messageBody(),
                    if (_showCoachActions) ...[
                      const SizedBox(height: 10),
                      _actionBar(),
                    ],
                    if (_showLearnerActions) ...[
                      const SizedBox(height: 8),
                      _learnerActionBar(),
                    ],
                  ],
                ),
              ),
              if (_showLearnerActions) ...[
                const SizedBox(height: 8),
                _learnerFeedbackPills(),
              ],
            ],
          ),
        ),
        if (!isCoach) ...[
          const SizedBox(width: 8),
          ProfileAvatar(
            avatarId: widget.session.avatarId,
            avatarPath: widget.session.avatarPath,
            size: 32,
          ),
        ],
      ],
    );
  }
}

class _ThinkingBubble extends StatelessWidget {
  const _ThinkingBubble({this.coachLabel});

  final String? coachLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const CircleAvatar(
          radius: 16,
          backgroundColor: Color(0xFF4EBEB2),
          child: Icon(Icons.smart_toy_rounded, size: 18, color: Colors.white),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (coachLabel != null) ...[
              Text(
                coachLabel!,
                style: const TextStyle(
                  color: Color(0xFF4EBEB2),
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 4),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF5B84EA).withValues(alpha: 0.06),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const _ThinkingDots(),
            ),
          ],
        ),
      ],
    );
  }
}

class _ThinkingDots extends StatefulWidget {
  const _ThinkingDots();

  @override
  State<_ThinkingDots> createState() => _ThinkingDotsState();
}

class _ThinkingDotsState extends State<_ThinkingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              _dot(i),
            ],
          ],
        );
      },
    );
  }

  Widget _dot(int index) {
    final t = (_controller.value + index * 0.18) % 1.0;
    // 0→1→0 的弹跳感
    final bounce = t < 0.5 ? (t * 2) : (2 - t * 2);
    final dy = -4.0 * Curves.easeInOut.transform(bounce);
    final opacity = 0.35 + 0.65 * bounce;
    return Transform.translate(
      offset: Offset(0, dy),
      child: Opacity(
        opacity: opacity,
        child: Container(
          width: 8,
          height: 8,
          decoration: const BoxDecoration(
            color: Color(0xFF4EBEB2),
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

enum _PracticeRole { coach, learner }

class _PracticeMessage {
  _PracticeMessage({
    required this.role,
    required this.text,
  });

  _PracticeMessage.coach(String text)
      : this(role: _PracticeRole.coach, text: text);

  _PracticeMessage.learner(String text)
      : this(role: _PracticeRole.learner, text: text);

  final _PracticeRole role;
  final String text;
  String? translation;
  bool showTranslation = false;
  SuggestionFeedback? suggestionFeedback;
}

class PracticeTopic {
  const PracticeTopic({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.colors,
    this.category = '其他',
    this.systemPrompt = '',
    this.isFreeTalk = false,
    this.isScene = false,
    this.aiRole = '',
    this.learnerRole = '',
  });

  final String id;
  final String title;
  final String subtitle;
  /// 预设图标，运营从图标库勾选即可，无需上传配图
  final IconData icon;
  /// 预设色板
  final List<Color> colors;
  /// 话题列表分组用（场景不走话题分类）
  final String category;
  /// 给大模型的系统提示
  final String systemPrompt;
  final bool isFreeTalk;
  /// 情境角色扮演（与话题分开入口）
  final bool isScene;
  /// 场景中 AI 扮演的角色（中文展示）
  final String aiRole;
  /// 场景中学生扮演的角色（中文展示）
  final String learnerRole;
}

const _cHobby = [Color(0xFFF5C0D4), Color(0xFFF07A9F)];
const _cFood = [Color(0xFFF0B060), Color(0xFFF08A68)];
const _cShare = [Color(0xFFC4A8F0), Color(0xFF9B7AE8)];
const _cTech = [Color(0xFFC4A8F0), Color(0xFF5B84EA)];
const _cHistory = [Color(0xFF9EE4DC), Color(0xFF4EBEB2)];
const _cSociety = [Color(0xFF9EE4DC), Color(0xFF4EBEB2)];
const _cScene = [Color(0xFFF5C78A), Color(0xFFF0A85C)];

(IconData, List<Color>) styleOfCategory(String category) => switch (category) {
      '兴趣爱好' => (Icons.sports_esports_rounded, _cHobby),
      '食物' => (Icons.restaurant_rounded, _cFood),
      '个人分享' => (Icons.person_rounded, _cShare),
      '科技前沿' => (Icons.memory_rounded, _cTech),
      '历史与哲学' => (Icons.menu_book_rounded, _cHistory),
      '社会' => (Icons.public_rounded, _cSociety),
      '场景' => (Icons.theater_comedy_rounded, _cScene),
      _ => (Icons.chat_bubble_rounded, _cShare),
    };

PracticeTopic? findPracticeTopicById(String id) =>
    PracticeCatalogService.instance.findById(id);

/// 自由对话模板（接口缺字段时补齐）
const builtinFreeTalkTopic = PracticeTopic(
  id: 'free_talk',
  title: '自由对话',
  subtitle: '想聊什么都可以',
  icon: Icons.forum_rounded,
  colors: [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
  category: '自由聊',
  isFreeTalk: true,
  systemPrompt: '''
You are a friendly English speaking coach for Chinese learners.
Rules:
- Follow the user's topic; do not force school/food/travel themes.
- Prefer short English replies and ask one gentle follow-up question.
- Correct only key mistakes briefly; do not interrupt fluency.
- Keep content safe and age-appropriate.
- If the user is stuck, offer 1-2 simple sentence starters.
''',
);

/// 带着词集聊模板（接口缺字段时补齐）
const builtinWordSetTalkTopic = PracticeTopic(
  id: 'word_set_talk',
  title: '带着词集聊',
  subtitle: '用这组词自由开口',
  icon: Icons.menu_book_rounded,
  colors: [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
  category: '词集聊',
  isFreeTalk: true,
  systemPrompt: '''
You are a friendly English speaking coach for Chinese learners.
Rules:
- Follow the user's topic; do not force school/food/travel themes.
- Prefer short English replies and ask one gentle follow-up question.
- When a focus word is provided, gently encourage the learner to use it naturally.
- Correct only key mistakes briefly; do not interrupt fluency.
- Keep content safe and age-appropriate.
- If the user is stuck, offer 1-2 simple sentence starters that can include the focus word.
''',
);

PracticeTopic get freeTalkTopic => PracticeCatalogService.instance.freeTalk;
PracticeTopic get wordSetTalkTopic =>
    PracticeCatalogService.instance.wordSetTalk;

/// Compact EN ↔ 中 swap glyph for bubble translate action.
class _EnZhSwapIconPainter extends CustomPainter {
  const _EnZhSwapIconPainter({
    required this.color,
    this.active = false,
  });

  final Color color;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Soft rounded plate behind letters.
    final plate = Paint()
      ..color = color.withValues(alpha: active ? 0.18 : 0.10)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, w, h),
        Radius.circular(w * 0.22),
      ),
      plate,
    );

    final enStyle = TextStyle(
      color: color,
      fontSize: w * 0.42,
      fontWeight: FontWeight.w800,
      height: 1,
      letterSpacing: -0.4,
    );
    final zhStyle = TextStyle(
      color: color,
      fontSize: w * 0.40,
      fontWeight: FontWeight.w800,
      height: 1,
    );

    final en = TextPainter(
      text: TextSpan(text: 'A', style: enStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    final zh = TextPainter(
      text: TextSpan(text: '中', style: zhStyle),
      textDirection: TextDirection.ltr,
    )..layout();

    en.paint(canvas, Offset(w * 0.10, h * 0.06));
    zh.paint(canvas, Offset(w - zh.width - w * 0.06, h - zh.height - h * 0.04));

    // Diagonal swap marks.
    final stroke = Paint()
      ..color = color
      ..strokeWidth = w * 0.09
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final p1 = Offset(w * 0.62, h * 0.28);
    final p2 = Offset(w * 0.38, h * 0.72);
    canvas.drawLine(p1, p2, stroke);

    // Arrow heads (small ticks).
    canvas.drawLine(p1, Offset(p1.dx - w * 0.12, p1.dy + h * 0.02), stroke);
    canvas.drawLine(p1, Offset(p1.dx + w * 0.02, p1.dy + h * 0.14), stroke);
    canvas.drawLine(p2, Offset(p2.dx + w * 0.12, p2.dy - h * 0.02), stroke);
    canvas.drawLine(p2, Offset(p2.dx - w * 0.02, p2.dy - h * 0.14), stroke);
  }

  @override
  bool shouldRepaint(covariant _EnZhSwapIconPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.active != active;
  }
}
