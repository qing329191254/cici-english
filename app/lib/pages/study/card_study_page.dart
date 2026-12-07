import 'package:flutter/material.dart';

import '../../data/demo_word_sets.dart';
import '../../data/demo_words.dart';
import '../../services/study_progress_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/favorite_star_button.dart';
import 'study_audio.dart';
import 'swipe_rate_card.dart';
import 'tappable_example.dart';
import 'word_pronounce_bar.dart';
import 'zh_meaning_row.dart';

class CardStudyPage extends StatefulWidget {
  const CardStudyPage({super.key, required this.wordSet});

  final DemoWordSet wordSet;

  @override
  State<CardStudyPage> createState() => _CardStudyPageState();
}

class _CardStudyPageState extends State<CardStudyPage> {
  late final List<DemoWord> _words;
  final _swipe = SwipeRateCardController();
  var _index = 0;
  var _flipped = false;
  var _done = false;
  var _busy = false;

  DemoWord get _current => _words[_index];

  @override
  void initState() {
    super.initState();
    _words = List<DemoWord>.from(widget.wordSet.words);
    if (_words.isNotEmpty) {
      scheduleAutoDemoPronunciation(context, word: _words.first.en);
    }
  }

  void _rate(CardFamiliarity value) {
    StudyProgressService.instance.rate(
      widget.wordSet.id,
      _current.en,
      value,
    );
    _busy = false;
    if (_index >= _words.length - 1) {
      StudyProgressService.instance.recordStudyEvent(
        title: '${widget.wordSet.title} · 卡片学习',
        subtitle: widget.wordSet.sourceLabel,
        result: '完成 ${_words.length} 词',
        kind: 'card',
      );
      setState(() => _done = true);
      return;
    }
    setState(() {
      _index += 1;
      _flipped = false;
    });
    scheduleAutoDemoPronunciation(context, word: _current.en);
  }

  void _finishSwipe(SwipeRateAction action) {
    switch (action) {
      case SwipeRateAction.known:
        _rate(CardFamiliarity.known);
      case SwipeRateAction.unknown:
        _rate(CardFamiliarity.unknown);
      case SwipeRateAction.fuzzy:
        _rate(CardFamiliarity.fuzzy);
      case SwipeRateAction.mastered:
        _rate(CardFamiliarity.mastered);
    }
  }

  Future<void> _rateWithSwipe(CardFamiliarity value) async {
    if (_busy || _done || _swipe.isBusy) return;
    _busy = true;
    final Future<bool> flying = switch (value) {
      CardFamiliarity.known => _swipe.dismissKnown(),
      CardFamiliarity.mastered => _swipe.dismissMastered(),
      CardFamiliarity.unknown => _swipe.dismissUnknown(),
      CardFamiliarity.fuzzy => _swipe.dismissFuzzy(),
    };
    final ok = await flying;
    if (!ok && mounted) {
      _busy = false;
    }
  }

  void _markMastered() {
    _rateWithSwipe(CardFamiliarity.mastered);
  }

  @override
  Widget build(BuildContext context) {
    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('卡片学习'),
          actions: [
            if (!_done) ...[
              FavoriteStarButton(
                word: _current,
                wordSet: widget.wordSet,
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(
                    '${_index + 1}/${_words.length}',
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
          child: _done ? _buildDone() : _buildCard(),
        ),
      ),
    );
  }

  Widget _buildDone() {
    final p = StudyProgressService.instance;
    final id = widget.wordSet.id;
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
                  child: const Icon(Icons.check_rounded,
                      color: Colors.white, size: 44),
                ),
                const SizedBox(height: 18),
                const Text(
                  '本轮卡片已过完',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
                ),
                const SizedBox(height: 8),
                Text(
                  '认识 ${p.countOf(id, CardFamiliarity.known) + p.countOf(id, CardFamiliarity.mastered)} · '
                  '模糊 ${p.countOf(id, CardFamiliarity.fuzzy)} · '
                  '不认识 ${p.countOf(id, CardFamiliarity.unknown)}',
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

  Widget _buildCard() {
    final w = _current;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: (_index + 1) / _words.length,
              minHeight: 6,
              backgroundColor: const Color(0xFFEAF2FF),
              color: AppTheme.primary,
            ),
          ),
          const SizedBox(height: 18),
          Expanded(
            child: SwipeRateCard(
              key: ValueKey('card-$_index'),
              controller: _swipe,
              onTap: () {
                final next = !_flipped;
                setState(() => _flipped = next);
                if (next && w.zh.trim().isNotEmpty) {
                  scheduleAutoZhPronunciation(context, text: w.zh);
                }
              },
              onKnown: () => _finishSwipe(SwipeRateAction.known),
              onUnknown: () => _finishSwipe(SwipeRateAction.unknown),
              onFuzzy: () => _finishSwipe(SwipeRateAction.fuzzy),
              onMastered: () => _finishSwipe(SwipeRateAction.mastered),
              child: CartoonCard(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
                child: Column(
                  children: [
                    Align(
                      alignment: Alignment.topRight,
                      child: TextButton(
                        onPressed: _busy ? null : _markMastered,
                        child: const Text('标已掌握'),
                      ),
                    ),
                    const Spacer(),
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
                        w.kind.labelZh,
                        style: const TextStyle(
                          color: AppTheme.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (w.hasImage) ...[
                      const SizedBox(height: 12),
                      WordFlashImage(url: w.imageUrl!),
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
                        letterSpacing: 0.3,
                        height: 1.25,
                      ),
                    ),
                    if (w.showIpa) ...[
                      const SizedBox(height: 10),
                      Text(
                        w.displayIpa,
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 16,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    EntryPronounceControl(text: w.en, kind: w.kind),
                    const SizedBox(height: 22),
                    AnimatedCrossFade(
                      firstChild: const Text(
                        '点按卡片查看释义',
                        style: TextStyle(color: AppTheme.muted),
                      ),
                      // 拦住释义/例句区域的点击，避免点喇叭时触发整卡翻面收起。
                      secondChild: GestureDetector(
                        onTap: () {},
                        behavior: HitTestBehavior.opaque,
                        child: Column(
                          children: [
                            ZhMeaningRow(
                              zh: w.zh,
                              fontSize:
                                  w.kind == WordEntryKind.sentence ? 18 : 22,
                            ),
                            if (w.hasExample &&
                                w.kind != WordEntryKind.sentence) ...[
                              const SizedBox(height: 16),
                              TappableExampleEn(
                                text: w.exampleEn!,
                                zh: w.exampleZh,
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
                  onTap: () => _rateWithSwipe(CardFamiliarity.unknown),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _RateButton(
                  label: '模糊',
                  color: const Color(0xFFF0A85C),
                  onTap: () => _rateWithSwipe(CardFamiliarity.fuzzy),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _RateButton(
                  label: '认识',
                  color: const Color(0xFF4EBEB2),
                  onTap: () => _rateWithSwipe(CardFamiliarity.known),
                ),
              ),
            ],
          ),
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
