import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/demo_word_sets.dart';
import '../../data/demo_words.dart';
import '../../services/study_progress_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/favorite_star_button.dart';
import 'study_audio.dart';
import 'word_pronounce_bar.dart';
import 'zh_meaning_row.dart';

enum ReviewKind {
  meaningChoice,
  zhToEn,
  spelling,
  listenMeaning,
  exampleSpelling,
}

extension ReviewKindX on ReviewKind {
  String get title => switch (this) {
        ReviewKind.meaningChoice => '解释选择',
        ReviewKind.zhToEn => '中文选义',
        ReviewKind.spelling => '拼写练习',
        ReviewKind.listenMeaning => '听音辨意',
        ReviewKind.exampleSpelling => '例句填空',
      };

  String get subtitle => switch (this) {
        ReviewKind.meaningChoice => '看英文，选正确中文释义',
        ReviewKind.zhToEn => '看中文，选正确英文',
        ReviewKind.spelling => '听提示，拼出英文',
        ReviewKind.listenMeaning => '听发音，选出对应释义',
        ReviewKind.exampleSpelling => '根据中文，补全英文空缺',
      };

  IconData get icon => switch (this) {
        ReviewKind.meaningChoice => Icons.checklist_rounded,
        ReviewKind.zhToEn => Icons.translate_rounded,
        ReviewKind.spelling => Icons.keyboard_rounded,
        ReviewKind.listenMeaning => Icons.hearing_rounded,
        ReviewKind.exampleSpelling => Icons.short_text_rounded,
      };

  List<Color> get colors => switch (this) {
        ReviewKind.meaningChoice => const [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
        ReviewKind.zhToEn => const [Color(0xFFC4A8F0), Color(0xFF9B7AE8)],
        ReviewKind.spelling => const [Color(0xFFF0B060), Color(0xFFF08A68)],
        ReviewKind.listenMeaning => const [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
        ReviewKind.exampleSpelling => const [Color(0xFFF5C0D4), Color(0xFFF07A9F)],
      };
}

class ReviewSessionPage extends StatefulWidget {
  const ReviewSessionPage({
    super.key,
    required this.wordSet,
    required this.kind,
  });

  final DemoWordSet wordSet;
  final ReviewKind kind;

  @override
  State<ReviewSessionPage> createState() => _ReviewSessionPageState();
}

class _ReviewSessionPageState extends State<ReviewSessionPage> {
  final _rnd = Random();
  final _spellController = TextEditingController();

  late List<DemoWord> _queue;
  var _index = 0;
  var _correct = 0;
  var _answered = false;
  var _wasCorrect = false;
  var _done = false;
  String? _selected;
  List<String> _options = const [];

  DemoWord get _current => _queue[_index];

  @override
  void initState() {
    super.initState();
    _queue = _buildQueue();
    if (_queue.isEmpty) {
      _done = true;
    } else {
      _prepareQuestion();
    }
  }

  @override
  void dispose() {
    _spellController.dispose();
    super.dispose();
  }

  List<DemoWord> _buildQueue() {
    var pool = List<DemoWord>.from(widget.wordSet.words);
    if (widget.kind == ReviewKind.exampleSpelling) {
      pool = pool.where((w) => w.hasExample).toList();
    }
    pool.shuffle(_rnd);
    return pool;
  }

  void _prepareQuestion() {
    _answered = false;
    _wasCorrect = false;
    _selected = null;
    _spellController.clear();
    _options = switch (widget.kind) {
      ReviewKind.meaningChoice || ReviewKind.listenMeaning =>
        _choiceOptions(ofZh: true),
      ReviewKind.zhToEn => _choiceOptions(ofZh: false),
      ReviewKind.spelling || ReviewKind.exampleSpelling => const [],
    };
    // 展示英文的题型用默认音色自动播；中文选义不播以免泄题。
    final shouldAutoPlay = switch (widget.kind) {
      ReviewKind.meaningChoice ||
      ReviewKind.spelling ||
      ReviewKind.listenMeaning =>
        true,
      ReviewKind.zhToEn || ReviewKind.exampleSpelling => false,
    };
    if (shouldAutoPlay) {
      scheduleAutoDemoPronunciation(context, word: _current.en);
    }
  }

  List<String> _choiceOptions({required bool ofZh}) {
    final correct = ofZh ? _current.zh : _current.en;
    final pool = widget.wordSet.words
        .map((w) => ofZh ? w.zh : w.en)
        .where((v) => v != correct)
        .toSet()
        .toList()
      ..shuffle(_rnd);
    final opts = <String>[correct, ...pool.take(3)];
    opts.shuffle(_rnd);
    return opts;
  }

  void _submitChoice(String value) {
    if (_answered) return;
    final correct = switch (widget.kind) {
      ReviewKind.meaningChoice || ReviewKind.listenMeaning => _current.zh,
      ReviewKind.zhToEn => _current.en,
      _ => '',
    };
    final ok = value == correct;
    setState(() {
      _answered = true;
      _wasCorrect = ok;
      _selected = value;
      if (ok) _correct += 1;
      if (!ok) {
        StudyProgressService.instance.markWrong(widget.wordSet.id, _current.en);
      }
    });
  }

  void _submitSpell() {
    if (_answered) return;
    final ok = _current.matchesSpellInput(_spellController.text);
    setState(() {
      _answered = true;
      _wasCorrect = ok;
      if (ok) _correct += 1;
      if (!ok) {
        StudyProgressService.instance.markWrong(widget.wordSet.id, _current.en);
      }
    });
  }

  void _next() {
    if (_index >= _queue.length - 1) {
      setState(() => _done = true);
      return;
    }
    setState(() {
      _index += 1;
      _prepareQuestion();
    });
  }

  @override
  Widget build(BuildContext context) {
    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(widget.kind.title),
          actions: [
            if (!_done && _queue.isNotEmpty) ...[
              FavoriteStarButton(
                word: _current,
                wordSet: widget.wordSet,
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(
                    '${_index + 1}/${_queue.length}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppTheme.muted,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        body: SafeArea(
          child: _done ? _buildResult() : _buildQuestion(),
        ),
      ),
    );
  }

  Widget _buildResult() {
    final total = _queue.isEmpty ? 0 : _queue.length;
    final rate = total == 0 ? 0 : ((_correct / total) * 100).round();
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          const Spacer(),
          CartoonCard(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
            child: Column(
              children: [
                Text(
                  total == 0 ? '暂无可用题目' : '复习完成',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  total == 0
                      ? '当前词集缺少带例句的词，换个模式试试'
                      : '正确 $_correct / $total · 正确率 $rate%',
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

  Widget _buildQuestion() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: (_index + 1) / _queue.length,
              minHeight: 6,
              backgroundColor: const Color(0xFFEAF2FF),
              color: widget.kind.colors.last,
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
                    widget.kind.subtitle,
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ..._promptWidgets(),
                          if (_answered) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: _wasCorrect
                                    ? const Color(0xFFE6F8EF)
                                    : const Color(0xFFFFE8F2),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                _wasCorrect
                                    ? '答对了'
                                    : _current.usesClozeSpelling
                                        ? '正确答案：${_current.spellAnswer}（${_current.en}）'
                                        : '正确答案：${_current.en} · ${_current.zh}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: _wasCorrect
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
                  if (_answered) ...[
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _next,
                      child: Text(
                        _index >= _queue.length - 1 ? '查看结果' : '下一题',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!_answered) ...[
            const SizedBox(height: 12),
            ..._answerWidgets(),
          ],
        ],
      ),
    );
  }

  List<Widget> _promptWidgets() {
    final w = _current;
    switch (widget.kind) {
      case ReviewKind.meaningChoice:
        return [
          _KindChip(kind: w.kind),
          if (w.hasImage) ...[
            const SizedBox(height: 10),
            Center(child: WordFlashImage(url: w.imageUrl!, maxHeight: 140)),
          ],
          const SizedBox(height: 10),
          Text(
            w.en,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: w.hasImage
                  ? (w.kind == WordEntryKind.sentence ? 20 : 26)
                  : w.primaryEnFontSize,
              fontWeight: FontWeight.w800,
              height: 1.25,
            ),
          ),
          if (w.showIpa) ...[
            const SizedBox(height: 8),
            Text(
              w.displayIpa,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.muted),
            ),
          ],
          const SizedBox(height: 12),
          EntryPronounceControl(text: w.en, kind: w.kind),
        ];
      case ReviewKind.zhToEn:
        return [
          _KindChip(kind: w.kind),
          const SizedBox(height: 10),
          Text(
            w.zh,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: w.kind == WordEntryKind.sentence ? 22 : 28,
              fontWeight: FontWeight.w800,
              height: 1.3,
            ),
          ),
        ];
      case ReviewKind.spelling:
        return [
          _KindChip(kind: w.kind),
          if (w.hasImage) ...[
            const SizedBox(height: 10),
            Center(child: WordFlashImage(url: w.imageUrl!, maxHeight: 140)),
          ],
          const SizedBox(height: 10),
          Text(
            w.zh,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: w.kind == WordEntryKind.sentence ? 22 : 28,
              fontWeight: FontWeight.w800,
              height: 1.3,
            ),
          ),
          if (w.usesClozeSpelling) ...[
            const SizedBox(height: 16),
            Text(
              w.clozePromptEn,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 12),
          EntryPronounceControl(text: w.en, kind: w.kind),
          const SizedBox(height: 8),
          Text(
            w.spellHintText,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.muted, fontSize: 13),
          ),
        ];
      case ReviewKind.listenMeaning:
        return [
          const SizedBox(height: 12),
          EntryPronounceControl(text: w.en, kind: w.kind),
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
            w.exampleZh ?? w.zh,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            w.exampleBlankedText,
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

  List<Widget> _answerWidgets() {
    switch (widget.kind) {
      case ReviewKind.meaningChoice:
      case ReviewKind.zhToEn:
      case ReviewKind.listenMeaning:
        return [
          for (final opt in _options) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton(
                onPressed: () => _submitChoice(opt),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  side: BorderSide(
                    color: _selected == opt
                        ? AppTheme.primary
                        : const Color(0xFFE6EAF5),
                    width: 1.4,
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
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                    height: 1.3,
                  ),
                ),
              ),
            ),
          ],
        ];
      case ReviewKind.spelling:
      case ReviewKind.exampleSpelling:
        return [
          CartoonCard(
            child: Column(
              children: [
                TextField(
                  controller: _spellController,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submitSpell(),
                  maxLines: _current.usesClozeSpelling ? 1 : 2,
                  decoration: InputDecoration(
                    hintText: _current.spellFieldHint,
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
                  onPressed: _submitSpell,
                  child: const Text('提交'),
                ),
              ],
            ),
          ),
        ];
    }
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({required this.kind});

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
