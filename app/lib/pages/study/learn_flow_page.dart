import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/demo_word_sets.dart';
import '../../data/demo_words.dart';
import '../../data/word_entry_adapter.dart';
import '../../services/api_http.dart';
import '../../services/homework_api_service.dart';
import '../../services/speech_eval_service.dart';
import '../../services/study_progress_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/favorite_star_button.dart';
import 'review_session_page.dart';
import 'speak_score_panel.dart';
import 'study_audio.dart';
import 'swipe_rate_card.dart';
import 'tappable_example.dart';
import 'word_pronounce_bar.dart';
import 'zh_meaning_row.dart';

enum LearnStage { setup, cards, review, speak, done }

class _ReviewTask {
  const _ReviewTask({required this.kind, required this.word});

  final ReviewKind kind;
  final DemoWord word;
}

class LearnFlowPage extends StatefulWidget {
  const LearnFlowPage({super.key, required this.wordSet});

  final DemoWordSet wordSet;

  @override
  State<LearnFlowPage> createState() => _LearnFlowPageState();
}

class _LearnFlowPageState extends State<LearnFlowPage> {
  final _rnd = Random();
  final _speech = SpeechEvalService();

  final Set<ReviewKind> _enabledReviewKinds = {
    ReviewKind.meaningChoice,
    ReviewKind.zhToEn,
    ReviewKind.listenMeaning,
  };

  bool _includeSpeak = true;
  LearnStage _stage = LearnStage.setup;

  late final List<DemoWord> _cards;
  final _swipe = SwipeRateCardController();
  int _cardIndex = 0;
  bool _flipped = false;
  bool _cardBusy = false;

  List<DemoWord> _focusWords = [];
  List<_ReviewTask> _reviewPlan = [];
  int _reviewTaskIndex = 0;
  bool _resumeCardsAfterReview = false;
  bool _inFinalReviewStage = false;
  final Map<String, int> _reviewPassCounts = {};
  bool _reviewAnswered = false;
  bool _reviewWasCorrect = false;
  String? _reviewSelected;
  List<String> _reviewOptions = const [];
  final _spellController = TextEditingController();

  int _speakIndex = 0;
  bool _recording = false;
  bool _scoring = false;
  int? _lastSpeakScore;
  List<SpeechPhonemeScore> _lastSpeakPhonemes = const [];
  int _speakSum = 0;
  int _speakCount = 0;

  @override
  void initState() {
    super.initState();
    _cards = List<DemoWord>.from(widget.wordSet.words);
  }

  @override
  void dispose() {
    _spellController.dispose();
    _speech.dispose();
    super.dispose();
  }

  DemoWord get _currentCard => _cards[_cardIndex];
  _ReviewTask get _currentReviewTask => _reviewPlan[_reviewTaskIndex];
  ReviewKind get _currentReviewKind => _currentReviewTask.kind;
  DemoWord get _currentReviewWord => _currentReviewTask.word;
  DemoWord get _currentSpeakWord => _focusWords[_speakIndex];

  void _startLearning() {
    setState(() {
      _stage = LearnStage.cards;
      _cardIndex = 0;
      _flipped = false;
    });
    scheduleAutoDemoPronunciation(context, word: _currentCard.en);
  }

  void _rateCard(CardFamiliarity value) {
    final current = _currentCard;
    StudyProgressService.instance.rate(widget.wordSet.id, current.en, value);
    _cardBusy = false;
    if (_cardIndex >= _cards.length - 1) {
      _prepareReview(finalRound: true);
      return;
    }
    final nextIndex = _cardIndex + 1;
    if (_shouldInjectReview(nextIndex)) {
      setState(() {
        _cardIndex = nextIndex;
        _flipped = false;
      });
      _prepareReview(finalRound: false);
      return;
    }
    setState(() {
      _cardIndex = nextIndex;
      _flipped = false;
    });
    scheduleAutoDemoPronunciation(context, word: _currentCard.en);
  }

  void _finishCardSwipe(SwipeRateAction action) {
    switch (action) {
      case SwipeRateAction.known:
        _rateCard(CardFamiliarity.known);
      case SwipeRateAction.unknown:
        _rateCard(CardFamiliarity.unknown);
      case SwipeRateAction.fuzzy:
        _rateCard(CardFamiliarity.fuzzy);
      case SwipeRateAction.mastered:
        _rateCard(CardFamiliarity.mastered);
    }
  }

  Future<void> _rateCardWithSwipe(CardFamiliarity value) async {
    if (_cardBusy || _swipe.isBusy) return;
    _cardBusy = true;
    final Future<bool> flying = switch (value) {
      CardFamiliarity.known => _swipe.dismissKnown(),
      CardFamiliarity.mastered => _swipe.dismissMastered(),
      CardFamiliarity.unknown => _swipe.dismissUnknown(),
      CardFamiliarity.fuzzy => _swipe.dismissFuzzy(),
    };
    final ok = await flying;
    if (!ok && mounted) {
      _cardBusy = false;
    }
  }

  bool _shouldInjectReview(int nextIndex) {
    if (nextIndex <= 0 || nextIndex >= _cards.length) return false;
    if (nextIndex % 3 != 0) return false;
    if (_enabledReviewKinds.isEmpty) return false;
    return _wordsNeedingReview().isNotEmpty;
  }

  List<DemoWord> _currentWeakWords() {
    final progress = StudyProgressService.instance;
    final focus = <DemoWord>[];
    for (final word in _cards) {
      final rating = progress.ratingOf(widget.wordSet.id, word.en);
      if (rating == CardFamiliarity.unknown || rating == CardFamiliarity.fuzzy) {
        focus.add(word);
      }
    }
    return focus;
  }

  int _targetPassesFor(DemoWord word) {
    final rating = StudyProgressService.instance.ratingOf(widget.wordSet.id, word.en);
    return switch (rating) {
      CardFamiliarity.unknown => 2,
      CardFamiliarity.fuzzy => 1,
      CardFamiliarity.known || CardFamiliarity.mastered || null => 0,
    };
  }

  bool _hasMetReviewTarget(DemoWord word) =>
      (_reviewPassCounts[word.en] ?? 0) >= _targetPassesFor(word);

  List<DemoWord> _wordsNeedingReview() {
    final weak = _currentWeakWords();
    return weak.where((word) => !_hasMetReviewTarget(word)).toList();
  }

  void _prepareReview({required bool finalRound}) {
    final focus = _wordsNeedingReview();
    if (focus.isEmpty) {
      if (finalRound) {
        _prepareSpeakOrDone(_cards);
      } else {
        return;
      }
      return;
    }

    final kinds = _enabledReviewKinds
        .where((kind) => _queueFor(kind, focus).isNotEmpty)
        .toList();

    if (kinds.isEmpty) {
      _prepareSpeakOrDone(focus);
      return;
    }

    _focusWords = focus;
    _reviewPlan = _buildReviewPlan(
      focus,
      kinds,
      maxTasks: finalRound ? null : 2,
    );
    if (_reviewPlan.isEmpty) {
      if (finalRound) {
        _prepareSpeakOrDone(focus);
      }
      return;
    }
    _reviewTaskIndex = 0;
    _resumeCardsAfterReview = !finalRound;
    _inFinalReviewStage = finalRound;
    _prepareReviewQuestion();
    setState(() => _stage = LearnStage.review);
  }

  void _prepareSpeakOrDone(List<DemoWord> focus) {
    _focusWords = focus;
    if (_includeSpeak && focus.isNotEmpty) {
      _speakIndex = 0;
      _recording = false;
      _scoring = false;
      _lastSpeakScore = null;
      _lastSpeakPhonemes = const [];
      setState(() => _stage = LearnStage.speak);
      scheduleAutoDemoPronunciation(context, word: _currentSpeakWord.en);
      return;
    }
    _finishRound();
  }

  void _finishRound() {
    final progress = StudyProgressService.instance;
    final known = progress.countOf(widget.wordSet.id, CardFamiliarity.known) +
        progress.countOf(widget.wordSet.id, CardFamiliarity.mastered);
    progress.recordStudyEvent(
      title: '${widget.wordSet.title} · 学习',
      subtitle: widget.wordSet.sourceLabel,
      result: '认识 $known / ${widget.wordSet.wordCount}',
      kind: 'learn',
    );
    setState(() => _stage = LearnStage.done);
  }

  List<DemoWord> _queueFor(ReviewKind kind, [List<DemoWord>? source]) {
    var pool = List<DemoWord>.from(source ?? _focusWords);
    if (kind == ReviewKind.exampleSpelling) {
      pool = pool.where((w) => w.hasExample).toList();
    }
    return pool;
  }

  List<_ReviewTask> _buildReviewPlan(
    List<DemoWord> focus,
    List<ReviewKind> kinds,
    {int? maxTasks}
  ) {
    final progress = StudyProgressService.instance;
    final weightedWords = <DemoWord>[];
    for (final word in focus) {
      if (_targetPassesFor(word) <= 0) continue;
      final remaining = (_targetPassesFor(word) - (_reviewPassCounts[word.en] ?? 0))
          .clamp(1, 3);
      final rating = progress.ratingOf(widget.wordSet.id, word.en);
      final bonus = rating == CardFamiliarity.unknown ? 1 : 0;
      final repeat = remaining + bonus;
      for (var i = 0; i < repeat; i++) {
        weightedWords.add(word);
      }
    }
    weightedWords.shuffle(_rnd);

    final tasks = <_ReviewTask>[];
    var kindIndex = 0;
    for (final word in weightedWords) {
      final usableKinds = kinds.where((kind) {
        if (kind == ReviewKind.exampleSpelling) return word.hasExample;
        return true;
      }).toList();
      if (usableKinds.isEmpty) continue;
      final kind = usableKinds[kindIndex % usableKinds.length];
      tasks.add(_ReviewTask(kind: kind, word: word));
      if (maxTasks != null && tasks.length >= maxTasks) break;
      kindIndex += 1;
    }
    return tasks;
  }

  void _prepareReviewQuestion() {
    _reviewAnswered = false;
    _reviewWasCorrect = false;
    _reviewSelected = null;
    _spellController.clear();
    final word = _currentReviewWord;
    _reviewOptions = switch (_currentReviewKind) {
      ReviewKind.meaningChoice || ReviewKind.listenMeaning =>
        _choiceOptions(word, ofZh: true),
      ReviewKind.zhToEn => _choiceOptions(word, ofZh: false),
      ReviewKind.spelling || ReviewKind.exampleSpelling => const [],
    };
    // 展示英文的题型用默认音色自动播；中文选义不播以免泄题。
    final shouldAutoPlay = switch (_currentReviewKind) {
      ReviewKind.meaningChoice ||
      ReviewKind.spelling ||
      ReviewKind.listenMeaning =>
        true,
      ReviewKind.zhToEn || ReviewKind.exampleSpelling => false,
    };
    if (shouldAutoPlay) {
      scheduleAutoDemoPronunciation(context, word: word.en);
    }
  }

  List<String> _choiceOptions(DemoWord word, {required bool ofZh}) {
    final correct = ofZh ? word.zh : word.en;
    final pool = _focusWords
        .map((w) => ofZh ? w.zh : w.en)
        .where((v) => v != correct)
        .toSet()
        .toList()
      ..shuffle(_rnd);
    final options = <String>[correct, ...pool.take(3)];
    options.shuffle(_rnd);
    return options;
  }

  void _submitReviewChoice(String value) {
    if (_reviewAnswered) return;
    final word = _currentReviewWord;
    final correct = switch (_currentReviewKind) {
      ReviewKind.meaningChoice || ReviewKind.listenMeaning => word.zh,
      ReviewKind.zhToEn => word.en,
      _ => '',
    };
    final ok = value == correct;
    setState(() {
      _reviewAnswered = true;
      _reviewWasCorrect = ok;
      _reviewSelected = value;
      if (ok) {
        _reviewPassCounts[word.en] = (_reviewPassCounts[word.en] ?? 0) + 1;
      } else {
        StudyProgressService.instance.markWrong(widget.wordSet.id, word.en);
      }
    });
  }

  void _submitReviewSpell() {
    if (_reviewAnswered) return;
    final word = _currentReviewWord;
    final ok = word.matchesSpellInput(_spellController.text);
    setState(() {
      _reviewAnswered = true;
      _reviewWasCorrect = ok;
      if (ok) {
        _reviewPassCounts[word.en] = (_reviewPassCounts[word.en] ?? 0) + 1;
      } else {
        StudyProgressService.instance.markWrong(widget.wordSet.id, word.en);
      }
    });
  }

  void _nextReviewQuestion() {
    if (_reviewTaskIndex < _reviewPlan.length - 1) {
      setState(() {
        _reviewTaskIndex += 1;
        _prepareReviewQuestion();
      });
      return;
    }

    if (_resumeCardsAfterReview) {
      setState(() {
        _stage = LearnStage.cards;
        _flipped = false;
      });
      scheduleAutoDemoPronunciation(context, word: _currentCard.en);
      return;
    }

    if (_inFinalReviewStage) {
      final remaining = _wordsNeedingReview();
      if (remaining.isNotEmpty) {
        _prepareReview(finalRound: true);
        return;
      }
    }

    _prepareSpeakOrDone(_focusWords);
  }

  Future<void> _toggleSpeakRecord() async {
    if (_scoring) return;
    if (!_recording) {
      try {
        await _speech.startRecording();
      } on SpeechEvalException catch (e) {
        if (!mounted) return;
        AppToast.show(context, e.message);
        return;
      } catch (_) {
        if (!mounted) return;
        AppToast.show(context, '无法开始录音');
        return;
      }
      if (!mounted) return;
      setState(() {
        _recording = true;
        _lastSpeakScore = null;
        _lastSpeakPhonemes = const [];
      });
      return;
    }

    setState(() {
      _recording = false;
      _scoring = true;
    });

    try {
      final outcome =
          await _speech.stopAndEvaluate(refText: _currentSpeakWord.en);
      if (!mounted) return;
      final result = outcome.result;
      final score = result.overall;
      StudyProgressService.instance.saveSpeakScore(
        widget.wordSet.id,
        _currentSpeakWord.en,
        score,
        pronunciation: result.pronunciation ?? result.accuracy,
        fluency: result.fluency,
        integrity: result.integrity,
      );
      await _maybeUploadHomeworkSpeak(
        word: _currentSpeakWord,
        score: score,
        audioBytes: outcome.audioBytes,
      );
      if (!mounted) return;
      setState(() {
        _scoring = false;
        _lastSpeakScore = score;
        _lastSpeakPhonemes = result.phonemes;
        _speakSum += score;
        _speakCount += 1;
      });
    } on SpeechEvalException catch (e) {
      if (!mounted) return;
      setState(() => _scoring = false);
      AppToast.show(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _scoring = false);
      AppToast.show(context, '评测失败，请重试');
    }
  }

  Future<void> _maybeUploadHomeworkSpeak({
    required DemoWord word,
    required int score,
    required List<int> audioBytes,
  }) async {
    final hwId = parseHomeworkId(widget.wordSet.id);
    if (hwId == null) return;
    try {
      await HomeworkApiService().submitSpeakRecording(
        homeworkId: hwId,
        word: word.en,
        wordZh: word.zh,
        aiScore: score,
        audioBytes: audioBytes,
      );
    } on ApiHttpException catch (e) {
      if (!mounted) return;
      AppToast.show(context, '录音已评分，但未同步给老师：${e.message}');
    } catch (_) {
      if (!mounted) return;
      AppToast.show(context, '录音已评分，但未同步给老师');
    }
  }

  Future<void> _nextSpeak() async {
    if (_recording) {
      await _speech.cancelRecording();
    }
    if (_speakIndex >= _focusWords.length - 1) {
      _finishRound();
      return;
    }
    setState(() {
      _speakIndex += 1;
      _recording = false;
      _scoring = false;
      _lastSpeakScore = null;
      _lastSpeakPhonemes = const [];
    });
    if (!mounted) return;
    scheduleAutoDemoPronunciation(context, word: _currentSpeakWord.en);
  }

  @override
  Widget build(BuildContext context) {
    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(widget.wordSet.title),
          actions: [
            if (_favoriteWord != null)
              FavoriteStarButton(
                word: _favoriteWord!,
                wordSet: widget.wordSet,
              ),
            if (_stage != LearnStage.setup && _stage != LearnStage.done)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Center(
                  child: Text(
                    _stageLabel,
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: switch (_stage) {
            LearnStage.setup => _buildSetup(),
            LearnStage.cards => _buildCards(),
            LearnStage.review => _buildReview(),
            LearnStage.speak => _buildSpeak(),
            LearnStage.done => _buildDone(),
          },
        ),
      ),
    );
  }

  String get _stageLabel => switch (_stage) {
        LearnStage.setup => '',
        LearnStage.cards => '卡片 ${_cardIndex + 1}/${_cards.length}',
        LearnStage.review => '${_currentReviewKind.title} ${_reviewTaskIndex + 1}/${_reviewPlan.length}',
        LearnStage.speak => '跟读 ${_speakIndex + 1}/${_focusWords.length}',
        LearnStage.done => '',
      };

  DemoWord? get _favoriteWord {
    switch (_stage) {
      case LearnStage.cards:
        if (_cards.isEmpty) return null;
        return _currentCard;
      case LearnStage.review:
        if (_reviewPlan.isEmpty) return null;
        return _currentReviewWord;
      case LearnStage.speak:
        if (_focusWords.isEmpty) return null;
        return _currentSpeakWord;
      case LearnStage.setup:
      case LearnStage.done:
        return null;
    }
  }

  Widget _buildSetup() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        CartoonCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF2FF),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      widget.wordSet.sourceLabel,
                      style: const TextStyle(
                        color: AppTheme.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${widget.wordSet.wordCount} 词',
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                widget.wordSet.subtitle ?? '连续学习',
                style: const TextStyle(color: AppTheme.muted),
              ),
              const SizedBox(height: 16),
              const Text(
                '本轮流程',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              const Text(
                '卡片识记 → 穿插复习 → 可选跟读',
                style: TextStyle(color: AppTheme.muted, height: 1.45),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          '复习题型',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        CartoonCard(
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final kind in ReviewKind.values)
                _ModeSelectChip(
                  label: kind.title,
                  selected: _enabledReviewKinds.contains(kind),
                  colors: kind.colors,
                  onTap: () {
                    setState(() {
                      if (_enabledReviewKinds.contains(kind)) {
                        if (_enabledReviewKinds.length > 1) {
                          _enabledReviewKinds.remove(kind);
                        }
                      } else {
                        _enabledReviewKinds.add(kind);
                      }
                    });
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        CartoonCard(
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _includeSpeak,
            onChanged: (value) => setState(() => _includeSpeak = value),
            title: const Text(
              '本轮带跟读测评',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: const Text(
              '复习完成后自动进入跟读打分',
              style: TextStyle(color: AppTheme.muted, fontSize: 12),
            ),
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _startLearning,
          child: const Text('开始学习'),
        ),
      ],
    );
  }

  Widget _buildCards() {
    final word = _currentCard;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: (_cardIndex + 1) / _cards.length,
              minHeight: 6,
              backgroundColor: const Color(0xFFEAF2FF),
              color: AppTheme.primary,
            ),
          ),
          const SizedBox(height: 18),
          Expanded(
            child: SwipeRateCard(
              key: ValueKey('flow-card-$_cardIndex'),
              controller: _swipe,
              onTap: () {
                final next = !_flipped;
                setState(() => _flipped = next);
                if (next && word.zh.trim().isNotEmpty) {
                  scheduleAutoZhPronunciation(context, text: word.zh);
                }
              },
              onKnown: () => _finishCardSwipe(SwipeRateAction.known),
              onUnknown: () => _finishCardSwipe(SwipeRateAction.unknown),
              onFuzzy: () => _finishCardSwipe(SwipeRateAction.fuzzy),
              onMastered: () => _finishCardSwipe(SwipeRateAction.mastered),
              child: CartoonCard(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
                child: Column(
                  children: [
                    Align(
                      alignment: Alignment.topRight,
                      child: TextButton(
                        onPressed: _cardBusy
                            ? null
                            : () => _rateCardWithSwipe(
                                  CardFamiliarity.mastered,
                                ),
                        child: const Text('标已掌握'),
                      ),
                    ),
                    const Spacer(),
                    _EntryKindChip(kind: word.kind),
                    const SizedBox(height: 10),
                    Text(
                      word.en,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: word.primaryEnFontSize,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),
                    if (word.showIpa) ...[
                      const SizedBox(height: 10),
                      Text(
                        word.displayIpa,
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 16,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    EntryPronounceControl(text: word.en, kind: word.kind),
                    const SizedBox(height: 22),
                    AnimatedCrossFade(
                      firstChild: const Text(
                        '点按卡片查看释义和例句',
                        style: TextStyle(color: AppTheme.muted),
                      ),
                      secondChild: GestureDetector(
                        onTap: () {},
                        behavior: HitTestBehavior.opaque,
                        child: Column(
                          children: [
                            ZhMeaningRow(
                              zh: word.zh,
                              fontSize: word.kind == WordEntryKind.sentence
                                  ? 18
                                  : 22,
                            ),
                            if (word.hasExample &&
                                word.kind != WordEntryKind.sentence) ...[
                              const SizedBox(height: 16),
                              TappableExampleEn(
                                text: word.exampleEn!,
                                zh: word.exampleZh,
                              ),
                            ],
                          ],
                        ),
                      ),
                      crossFadeState: _flipped
                          ? CrossFadeState.showSecond
                          : CrossFadeState.showFirst,
                      duration: const Duration(milliseconds: 220),
                    ),
                    const Spacer(),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          const SwipeHintText(),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _RateButton(
                  label: '不认识',
                  color: const Color(0xFFF07A9F),
                  onTap: () => _rateCardWithSwipe(CardFamiliarity.unknown),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _RateButton(
                  label: '模糊',
                  color: const Color(0xFFF0A85C),
                  onTap: () => _rateCardWithSwipe(CardFamiliarity.fuzzy),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _RateButton(
                  label: '认识',
                  color: const Color(0xFF4EBEB2),
                  onTap: () => _rateCardWithSwipe(CardFamiliarity.known),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildReview() {
    final kind = _currentReviewKind;
    final word = _currentReviewWord;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: kind.colors.first.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              '复习中 · ${kind.title}',
              style: TextStyle(
                color: kind.colors.last,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: _reviewPlan.isEmpty ? 1 : (_reviewTaskIndex + 1) / _reviewPlan.length,
              minHeight: 6,
              backgroundColor: const Color(0xFFEAF2FF),
              color: kind.colors.last,
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: CartoonCard(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    kind.subtitle,
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ..._reviewPromptWidgets(word, kind),
                          if (_reviewAnswered) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: _reviewWasCorrect
                                    ? const Color(0xFFE6F8EF)
                                    : const Color(0xFFFFE8F2),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                _reviewWasCorrect
                                    ? '答对了'
                                    : word.usesClozeSpelling
                                        ? '正确答案：${word.spellAnswer}（${word.en}）'
                                        : '正确答案：${word.en} · ${word.zh}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: _reviewWasCorrect
                                      ? const Color(0xFF4EBEB2)
                                      : const Color(0xFFF07A9F),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (_reviewAnswered) ...[
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _nextReviewQuestion,
                      child: Text(
                        _reviewTaskIndex == _reviewPlan.length - 1
                            ? (_includeSpeak ? '进入跟读' : '完成本轮')
                            : '下一题',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!_reviewAnswered) ...[
            const SizedBox(height: 12),
            ..._reviewAnswerWidgets(kind),
          ],
        ],
      ),
    );
  }

  List<Widget> _reviewPromptWidgets(DemoWord word, ReviewKind kind) {
    switch (kind) {
      case ReviewKind.meaningChoice:
        return [
          _EntryKindChip(kind: word.kind),
          const SizedBox(height: 10),
          Text(
            word.en,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: word.primaryEnFontSize,
              fontWeight: FontWeight.w800,
              height: 1.25,
            ),
          ),
          if (word.showIpa) ...[
            const SizedBox(height: 8),
            Text(
              word.displayIpa,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.muted),
            ),
          ],
          const SizedBox(height: 12),
          EntryPronounceControl(text: word.en, kind: word.kind),
        ];
      case ReviewKind.zhToEn:
        return [
          _EntryKindChip(kind: word.kind),
          const SizedBox(height: 10),
          Text(
            word.zh,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: word.kind == WordEntryKind.sentence ? 22 : 28,
              fontWeight: FontWeight.w800,
              height: 1.3,
            ),
          ),
        ];
      case ReviewKind.spelling:
        return [
          _EntryKindChip(kind: word.kind),
          const SizedBox(height: 10),
          Text(
            word.zh,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: word.kind == WordEntryKind.sentence ? 22 : 28,
              fontWeight: FontWeight.w800,
              height: 1.3,
            ),
          ),
          if (word.usesClozeSpelling) ...[
            const SizedBox(height: 16),
            Text(
              word.clozePromptEn,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 12),
          EntryPronounceControl(text: word.en, kind: word.kind),
          const SizedBox(height: 8),
          Text(
            word.spellHintText,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.muted, fontSize: 13),
          ),
        ];
      case ReviewKind.listenMeaning:
        return [
          const SizedBox(height: 12),
          EntryPronounceControl(text: word.en, kind: word.kind),
          const SizedBox(height: 16),
          const Text(
            '点英 / 美 / 全球再听一遍，选出释义',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.muted),
          ),
        ];
      case ReviewKind.exampleSpelling:
        return [
          Text(
            word.exampleZh ?? word.zh,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            word.exampleBlankedText,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              height: 1.45,
            ),
          ),
        ];
    }
  }

  List<Widget> _reviewAnswerWidgets(ReviewKind kind) {
    switch (kind) {
      case ReviewKind.meaningChoice:
      case ReviewKind.zhToEn:
      case ReviewKind.listenMeaning:
        return [
          for (final opt in _reviewOptions) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton(
                onPressed: () => _submitReviewChoice(opt),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  side: BorderSide(
                    color: _reviewSelected == opt
                        ? AppTheme.primary
                        : const Color(0xFFE6EAF5),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  backgroundColor: Colors.white,
                ),
                child: Text(
                  opt,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
              ),
            ),
          ],
        ];
      case ReviewKind.spelling:
      case ReviewKind.exampleSpelling:
        final word = _currentReviewWord;
        return [
          CartoonCard(
            child: Column(
              children: [
                TextField(
                  controller: _spellController,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submitReviewSpell(),
                  maxLines: word.usesClozeSpelling ? 1 : 2,
                  decoration: InputDecoration(
                    hintText: word.spellFieldHint,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _submitReviewSpell,
                  child: const Text('提交'),
                ),
              ],
            ),
          ),
        ];
    }
  }

  Widget _buildSpeak() {
    final word = _currentSpeakWord;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFE8F2),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Text(
              '跟读薄弱内容',
              style: TextStyle(
                color: Color(0xFFF07A9F),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: (_speakIndex + 1) / _focusWords.length,
              minHeight: 6,
              backgroundColor: const Color(0xFFEAF2FF),
              color: const Color(0xFFF07A9F),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: CartoonCard(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
              child: Column(
                children: [
                  const Text(
                    '听示范后跟读',
                    style: TextStyle(
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  _EntryKindChip(kind: word.kind),
                  const SizedBox(height: 10),
                  Text(
                    word.en,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: word.primaryEnFontSize,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
                    ),
                  ),
                  if (word.showIpa) ...[
                    const SizedBox(height: 8),
                    Text(
                      word.displayIpa,
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 16,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    word.zh,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: word.kind == WordEntryKind.sentence ? 16 : 18,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primary,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 18),
                  EntryPronounceControl(text: word.en, kind: word.kind),
                  const Spacer(),
                  if (_lastSpeakScore != null) ...[
                    SpeakScorePanel(
                      overall: _lastSpeakScore!,
                      phonemes: _lastSpeakPhonemes,
                    ),
                    const SizedBox(height: 16),
                  ] else if (_scoring) ...[
                    const CircularProgressIndicator(),
                    const SizedBox(height: 12),
                    const Text(
                      '正在评分…',
                      style: TextStyle(color: AppTheme.muted),
                    ),
                    const SizedBox(height: 16),
                  ] else if (_recording) ...[
                    const Text(
                      '录音中… 再点一次结束',
                      style: TextStyle(
                        color: Color(0xFFF07A9F),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 52,
                          child: FilledButton(
                            onPressed: _scoring ? null : _toggleSpeakRecord,
                            style: FilledButton.styleFrom(
                              backgroundColor: _recording
                                  ? const Color(0xFFF07A9F)
                                  : const Color(0xFFF07A9F),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            child: Text(
                              _recording
                                  ? '结束录音'
                                  : (_lastSpeakScore == null ? '开始跟读' : '再录一次'),
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                      if (_lastSpeakScore != null) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: FilledButton(
                              onPressed: _nextSpeak,
                              child: Text(
                                _speakIndex == _focusWords.length - 1
                                    ? '完成本轮'
                                    : '下一个',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDone() {
    final progress = StudyProgressService.instance;
    final known = progress.countOf(widget.wordSet.id, CardFamiliarity.known) +
        progress.countOf(widget.wordSet.id, CardFamiliarity.mastered);
    final fuzzy = progress.countOf(widget.wordSet.id, CardFamiliarity.fuzzy);
    final unknown = progress.countOf(widget.wordSet.id, CardFamiliarity.unknown);
    final avgSpeak = _speakCount == 0 ? null : (_speakSum / _speakCount).round();

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          const Spacer(),
          CartoonCard(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
            child: Column(
              children: [
                Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    gradient: const LinearGradient(
                      colors: [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
                    ),
                  ),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    color: Colors.white,
                    size: 42,
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  '本轮学习完成',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
                ),
                const SizedBox(height: 10),
                Text(
                  '认识 $known · 模糊 $fuzzy · 不认识 $unknown',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppTheme.muted),
                ),
                const SizedBox(height: 8),
                Text(
                  _reviewPlan.isEmpty
                      ? '本轮仅完成了卡片学习'
                      : '薄弱词已达到本轮过关条件${avgSpeak != null ? '，跟读均分 $avgSpeak' : ''}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppTheme.muted),
                ),
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('返回词集'),
                ),
              ],
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

class _RateButton extends StatelessWidget {
  const _RateButton({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}

class _ModeSelectChip extends StatelessWidget {
  const _ModeSelectChip({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final List<Color> colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 104,
      height: 42,
      child: Material(
        color: selected ? colors.first.withValues(alpha: 0.16) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected
                    ? colors.last
                    : colors.last.withValues(alpha: 0.28),
                width: 1.4,
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Center(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: selected ? colors.last : AppTheme.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EntryKindChip extends StatelessWidget {
  const _EntryKindChip({required this.kind});

  final WordEntryKind kind;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFEAF2FF),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          kind.labelZh,
          style: const TextStyle(
            color: AppTheme.primary,
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}
