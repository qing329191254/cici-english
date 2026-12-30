import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/demo_word_sets.dart';
import '../../data/demo_words.dart';
import '../../data/homework_modes.dart';
import '../../data/word_entry_adapter.dart';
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

  late List<DemoWord> _cards;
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
  String? _speakQualityHint;
  List<SpeechPhonemeScore> _lastSpeakPhonemes = const [];
  int _speakSum = 0;
  int _speakCount = 0;

  late int _speakPassScore = widget.wordSet.speakPassScore;
  static const int _speakSkipAfterFails = 3;
  static const int _speakSkipAfterEvalFails = 2;
  final Set<String> _choicePassed = {};
  final Set<String> _spellPassed = {};
  final Set<String> _speakPassed = {};
  bool _homeworkCards = true;
  bool _homeworkMasteryLoaded = true;
  int _speakLowAttempts = 0;
  int _speakEvalFails = 0;
  final List<Future<void>> _pendingReports = [];
  Future<void> _reportQueue = Future.value();

  bool get _isHomework => widget.wordSet.source == WordSetSource.homework;

  Set<HomeworkMode> get _allowedModes =>
      widget.wordSet.allowedModes ?? Set<HomeworkMode>.from(kAllHomeworkModes);

  bool get _needChoice => _allowedModes.any(
        (mode) =>
            mode == HomeworkMode.meaningChoice ||
            mode == HomeworkMode.zhToEn ||
            mode == HomeworkMode.listenMeaning,
      );

  bool get _needSpell => _allowedModes.any(
        (mode) =>
            mode == HomeworkMode.spelling ||
            mode == HomeworkMode.exampleSpelling,
      );

  bool get _needSpeak => _allowedModes.contains(HomeworkMode.speak);

  ReviewKind? _reviewKindFor(HomeworkMode mode) => switch (mode) {
        HomeworkMode.meaningChoice => ReviewKind.meaningChoice,
        HomeworkMode.zhToEn => ReviewKind.zhToEn,
        HomeworkMode.spelling => ReviewKind.spelling,
        HomeworkMode.listenMeaning => ReviewKind.listenMeaning,
        HomeworkMode.exampleSpelling => ReviewKind.exampleSpelling,
        HomeworkMode.cards || HomeworkMode.speak => null,
      };

  bool _isSpellKind(ReviewKind kind) =>
      kind == ReviewKind.spelling || kind == ReviewKind.exampleSpelling;

  @override
  void initState() {
    super.initState();
    _cards = List<DemoWord>.from(widget.wordSet.words);
    if (_isHomework) {
      _enabledReviewKinds
        ..clear()
        ..addAll([
          for (final mode in kAllHomeworkModes)
            if (_allowedModes.contains(mode) && _reviewKindFor(mode) != null)
              _reviewKindFor(mode)!,
        ]);
      _includeSpeak = _needSpeak;
      _homeworkCards = _allowedModes.contains(HomeworkMode.cards);
      _homeworkMasteryLoaded = false;
      unawaited(_loadHomeworkMastery());
    }
  }

  Future<void> _loadHomeworkMastery() async {
    final hwId = parseHomeworkId(widget.wordSet.id);
    if (hwId == null) {
      _homeworkMasteryLoaded = true;
      return;
    }
    try {
      final items = await HomeworkApiService().listStudent();
      StudentHomeworkItem? match;
      for (final item in items) {
        if (item.homeworkId == hwId) {
          match = item;
          break;
        }
      }
      if (match != null) {
        _applyHomeworkMastery(match.wordSet);
      }
    } catch (_) {
      // 拉不到过关记录时仍练全部词，交作业仍由服务端拦截。
    }
    if (!mounted) return;
    setState(() => _homeworkMasteryLoaded = true);
  }

  void _applyHomeworkMastery(DemoWordSet wordSet) {
    _choicePassed.clear();
    _spellPassed.clear();
    _speakPassed.clear();
    _speakPassScore = wordSet.speakPassScore;
    final mastered = <String>{};
    for (final row in wordSet.homeworkWordMastery) {
      if (row.choicePassed) _choicePassed.add(row.word);
      if (row.spellPassed) _spellPassed.add(row.word);
      if (row.speakPassed(_speakPassScore)) _speakPassed.add(row.word);
      if (row.mastered) mastered.add(row.word);
    }
    final remaining = widget.wordSet.words
        .where((word) => !mastered.contains(word.en))
        .toList();
    _cards = remaining.isEmpty
        ? List<DemoWord>.from(widget.wordSet.words)
        : remaining;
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
    if (_isHomework && !_homeworkMasteryLoaded) return;
    if (_isHomework && !_homeworkCards) {
      if (_enabledReviewKinds.isNotEmpty) {
        _prepareReview(finalRound: true);
        return;
      }
      _prepareSpeakOrDone(_cards);
      return;
    }
    setState(() {
      _stage = LearnStage.cards;
      _cardIndex = 0;
      _flipped = false;
    });
    scheduleAutoDemoPronunciation(context, word: _currentCard.en);
  }

  /// 按作答顺序逐条上报，服务端记下的首次作答才是学生真正的第一次。
  Future<void> _reportHomeworkProgress({
    required String word,
    required String kind,
    bool? correct,
    int? score,
  }) {
    return _reportQueue = _reportQueue.then(
      (_) => _sendHomeworkProgress(
        word: word,
        kind: kind,
        correct: correct,
        score: score,
      ),
    );
  }

  Future<void> _sendHomeworkProgress({
    required String word,
    required String kind,
    bool? correct,
    int? score,
  }) async {
    final hwId = parseHomeworkId(widget.wordSet.id);
    if (hwId == null) return;
    try {
      await HomeworkApiService().reportWordProgress(
        homeworkId: hwId,
        word: word,
        kind: kind,
        correct: correct,
        score: score,
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.show(context, '练习结果未同步：$e');
    }
  }

  void _rateCard(CardFamiliarity value) {
    final current = _currentCard;
    StudyProgressService.instance.rate(widget.wordSet.id, current.en, value);
    if (_isHomework) {
      _pendingReports.add(
        _reportHomeworkProgress(word: current.en, kind: 'cards'),
      );
    }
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
    if (_isHomework) return false;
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

  bool _homeworkReviewDone(DemoWord word) {
    if (_needChoice && !_choicePassed.contains(word.en)) return false;
    if (_needSpell && !_spellPassed.contains(word.en)) {
      if (word.hasExample || _allowedModes.contains(HomeworkMode.spelling)) {
        return false;
      }
    }
    return true;
  }

  List<DemoWord> _wordsNeedingReview() {
    if (_isHomework) {
      return _cards.where((word) => !_homeworkReviewDone(word)).toList();
    }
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
    final speakWords = _isHomework
        ? _cards.where((word) => !_speakPassed.contains(word.en)).toList()
        : focus;
    _focusWords = speakWords;
    if (_includeSpeak && speakWords.isNotEmpty) {
      _speakIndex = 0;
      _recording = false;
      _scoring = false;
      _lastSpeakScore = null;
      _speakQualityHint = null;
      _lastSpeakPhonemes = const [];
      setState(() => _stage = LearnStage.speak);
      scheduleAutoDemoPronunciation(context, word: _currentSpeakWord.en);
      return;
    }
    unawaited(_finishRound());
  }

  Future<void> _finishRound() async {
    if (_pendingReports.isNotEmpty) {
      await Future.wait(_pendingReports);
      _pendingReports.clear();
    }
    if (!mounted) return;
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
    if (_isHomework) {
      final tasks = <_ReviewTask>[];
      for (final word in focus) {
        if (_needChoice && !_choicePassed.contains(word.en)) {
          final choiceKinds = kinds
              .where((kind) => !_isSpellKind(kind))
              .toList();
          if (choiceKinds.isNotEmpty) {
            tasks.add(
              _ReviewTask(
                kind: choiceKinds[_rnd.nextInt(choiceKinds.length)],
                word: word,
              ),
            );
          }
        }
        if (_needSpell && !_spellPassed.contains(word.en)) {
          final spellKinds = kinds.where((kind) {
            if (!_isSpellKind(kind)) return false;
            if (kind == ReviewKind.exampleSpelling) return word.hasExample;
            return true;
          }).toList();
          if (spellKinds.isNotEmpty) {
            tasks.add(
              _ReviewTask(
                kind: spellKinds[_rnd.nextInt(spellKinds.length)],
                word: word,
              ),
            );
          } else {
            // 没有可用拼写题时，不把这个词卡死。
            _spellPassed.add(word.en);
          }
        }
      }
      tasks.shuffle(_rnd);
      if (maxTasks != null && tasks.length > maxTasks) {
        return tasks.take(maxTasks).toList();
      }
      return tasks;
    }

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
    final pool = (_isHomework ? widget.wordSet.words : _focusWords)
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
        if (_isHomework) _choicePassed.add(word.en);
      } else {
        StudyProgressService.instance.markWrong(widget.wordSet.id, word.en);
      }
    });
    if (_isHomework) {
      _pendingReports.add(
        _reportHomeworkProgress(
          word: word.en,
          kind: _currentReviewKind.name,
          correct: ok,
        ),
      );
    }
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
        if (_isHomework) _spellPassed.add(word.en);
      } else {
        StudyProgressService.instance.markWrong(widget.wordSet.id, word.en);
      }
    });
    if (_isHomework) {
      _pendingReports.add(
        _reportHomeworkProgress(
          word: word.en,
          kind: _currentReviewKind.name,
          correct: ok,
        ),
      );
    }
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
        if (_isHomework) {
          setState(() => _speakEvalFails += 1);
        }
        AppToast.show(context, e.message);
        return;
      } catch (_) {
        if (!mounted) return;
        if (_isHomework) {
          setState(() => _speakEvalFails += 1);
        }
        AppToast.show(context, '无法开始录音');
        return;
      }
      if (!mounted) return;
      setState(() {
        _recording = true;
        _lastSpeakScore = null;
        _speakQualityHint = null;
        _lastSpeakPhonemes = const [];
      });
      return;
    }

    setState(() {
      _recording = false;
      _scoring = true;
    });

    try {
      final hwId = parseHomeworkId(widget.wordSet.id);
      final outcome = await _speech.stopAndEvaluate(
        refText: _currentSpeakWord.en,
        homeworkId: _isHomework ? hwId : null,
        homeworkWord: _isHomework ? _currentSpeakWord.en : null,
      );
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
      final syncError = result.recordingSyncError;
      if (_isHomework && syncError != null && syncError.isNotEmpty) {
        AppToast.show(context, '录音已评分，但未同步给老师：$syncError');
      }
      if (_isHomework) {
        _speakPassScore = result.speakPassScore ?? _speakPassScore;
        if (score >= _speakPassScore) {
          _speakPassed.add(_currentSpeakWord.en);
        } else {
          _speakLowAttempts += 1;
        }
      }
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
      setState(() {
        _scoring = false;
        if (e.audioQuality) {
          _speakQualityHint = e.message;
          if (_isHomework) _speakLowAttempts += 1;
        } else if (_isHomework) {
          _speakEvalFails += 1;
        }
      });
      if (!e.audioQuality) AppToast.show(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _scoring = false;
        if (_isHomework) _speakEvalFails += 1;
      });
      AppToast.show(context, '评测失败，请重试');
    }
  }

  bool get _canAdvanceHomeworkSpeak {
    if (!_isHomework) return _lastSpeakScore != null;
    if (_speakPassed.contains(_currentSpeakWord.en)) return true;
    if (_lastSpeakScore != null && _lastSpeakScore! >= _speakPassScore) {
      return true;
    }
    if (_speakLowAttempts >= _speakSkipAfterFails) return true;
    if (_speakEvalFails >= _speakSkipAfterEvalFails) return true;
    return false;
  }

  bool get _homeworkSpeakSkippedWithoutPass =>
      _isHomework &&
      !_speakPassed.contains(_currentSpeakWord.en) &&
      (_lastSpeakScore == null || _lastSpeakScore! < _speakPassScore);

  Future<void> _nextSpeak() async {
    if (_recording) {
      await _speech.cancelRecording();
    }
    if (_isHomework && !_canAdvanceHomeworkSpeak) {
      if (!mounted) return;
      AppToast.show(context, '跟读未达到 $_speakPassScore 分，请再读一次');
      return;
    }
    if (_homeworkSpeakSkippedWithoutPass && mounted) {
      AppToast.show(context, '这个词还没过关，可以稍后再练');
    }
    if (_speakIndex >= _focusWords.length - 1) {
      unawaited(_finishRound());
      return;
    }
    setState(() {
      _speakIndex += 1;
      _recording = false;
      _scoring = false;
      _lastSpeakScore = null;
      _speakQualityHint = null;
      _lastSpeakPhonemes = const [];
      _speakLowAttempts = 0;
      _speakEvalFails = 0;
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
              Text(
                _isHomework
                    ? '按老师布置的项目练习，不会的词会反复出现，全部过关后才能交作业'
                    : '卡片识记 → 穿插复习 → 可选跟读',
                style: const TextStyle(color: AppTheme.muted, height: 1.45),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (_isHomework) ...[
          const Text(
            '过关项目',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          CartoonCard(
            child: Text(
              homeworkModesSummary(_allowedModes),
              style: const TextStyle(
                color: AppTheme.muted,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ] else ...[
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
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _homeworkMasteryLoaded ? _startLearning : null,
          child: Text(_homeworkMasteryLoaded ? '开始学习' : '正在读取进度…'),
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
                      passScore: _isHomework ? _speakPassScore : null,
                      phonemes: _lastSpeakPhonemes,
                    ),
                    const SizedBox(height: 16),
                  ] else if (_speakQualityHint != null) ...[
                    SpeakQualityHint(message: _speakQualityHint!),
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
                                  : (_lastSpeakScore == null &&
                                          _speakQualityHint == null
                                      ? '开始跟读'
                                      : '再录一次'),
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                      if ((!_isHomework && _lastSpeakScore != null) ||
                          (_isHomework &&
                              _canAdvanceHomeworkSpeak &&
                              (_lastSpeakScore != null ||
                                  _speakLowAttempts >= _speakSkipAfterFails ||
                                  _speakEvalFails >=
                                      _speakSkipAfterEvalFails))) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: FilledButton(
                              onPressed: _nextSpeak,
                              child: Text(
                                _homeworkSpeakSkippedWithoutPass
                                    ? '先练下一个'
                                    : (_speakIndex == _focusWords.length - 1
                                        ? '完成本轮'
                                        : '下一个'),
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
                  _isHomework
                      ? (_cards.every((word) {
                            if (_needChoice &&
                                !_choicePassed.contains(word.en)) {
                              return false;
                            }
                            if (_needSpell &&
                                !_spellPassed.contains(word.en) &&
                                (word.hasExample ||
                                    _allowedModes
                                        .contains(HomeworkMode.spelling))) {
                              return false;
                            }
                            if (_needSpeak &&
                                !_speakPassed.contains(word.en)) {
                              return false;
                            }
                            return true;
                          })
                          ? '本轮单词已过关，可以返回交作业'
                          : '还有单词未过关，可以返回后再练')
                      : (_reviewPlan.isEmpty
                          ? '本轮仅完成了卡片学习'
                          : '薄弱词已达到本轮过关条件${avgSpeak != null ? '，跟读均分 $avgSpeak' : ''}'),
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
