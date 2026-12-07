import 'package:flutter/material.dart';

import '../../data/demo_word_sets.dart';
import '../../data/demo_words.dart';
import '../../data/homework_modes.dart';
import '../../services/study_progress_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/favorite_star_button.dart';
import 'card_study_page.dart';
import 'learn_flow_page.dart';
import 'review_session_page.dart';
import 'speak_study_page.dart';
import 'word_pronounce_bar.dart';
import 'zh_meaning_row.dart';

class WordSetHubPage extends StatefulWidget {
  const WordSetHubPage({
    super.key,
    required this.wordSet,
    this.categoryTitle,
  });

  final DemoWordSet wordSet;
  /// 外面点进来的分类名，如「老师作业」「课本 / 词库」。
  final String? categoryTitle;

  @override
  State<WordSetHubPage> createState() => _WordSetHubPageState();
}

class _WordSetHubPageState extends State<WordSetHubPage> {
  static const int _previewLimit = 12;

  bool _showAllPreview = false;

  Future<void> _openFlow() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LearnFlowPage(wordSet: widget.wordSet),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openCards() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CardStudyPage(wordSet: widget.wordSet),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openReview(ReviewKind kind) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ReviewSessionPage(wordSet: widget.wordSet, kind: kind),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openSpeak() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SpeakStudyPage(wordSet: widget.wordSet),
      ),
    );
    if (mounted) setState(() {});
  }

  String get _categoryTitle {
    if (widget.categoryTitle != null && widget.categoryTitle!.trim().isNotEmpty) {
      return widget.categoryTitle!;
    }
    final set = widget.wordSet;
    return switch (set.source) {
      WordSetSource.homework => '老师作业',
      WordSetSource.textbook => '课本 / 词库',
      WordSetSource.mine => '我的词集',
      WordSetSource.demo => set.id == 'weak_words'
          ? '薄弱词本'
          : set.id == 'favorites' || set.id.startsWith('fav_')
              ? '收藏词本'
              : '练习',
    };
  }

  HomeworkMode? _modeForReview(ReviewKind kind) => switch (kind) {
        ReviewKind.meaningChoice => HomeworkMode.meaningChoice,
        ReviewKind.zhToEn => HomeworkMode.zhToEn,
        ReviewKind.spelling => HomeworkMode.spelling,
        ReviewKind.listenMeaning => HomeworkMode.listenMeaning,
        ReviewKind.exampleSpelling => HomeworkMode.exampleSpelling,
      };

  List<Widget> _buildModeSections(DemoWordSet wordSet) {
    final isHomework = wordSet.source == WordSetSource.homework;
    final showCards = wordSet.allowsMode(HomeworkMode.cards);
    final showSpeak = wordSet.allowsMode(HomeworkMode.speak);
    final reviewKinds = [
      for (final kind in ReviewKind.values)
        if (wordSet.allowsMode(_modeForReview(kind)!)) kind,
    ];

    final tiles = <Widget>[];

    // 作业场景隐藏「系统学习」，避免绕过单项限制；其它词集保持原样。
    if (!isHomework) {
      tiles.addAll([
        const Text(
          '开始学习',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 8),
        _ModeTile(
          title: '系统学习',
          subtitle: '卡片识记后自动进入复习',
          icon: Icons.auto_awesome_rounded,
          colors: const [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
          onTap: _openFlow,
        ),
        const SizedBox(height: 10),
      ]);
    } else if (showCards || showSpeak) {
      tiles.addAll([
        const Text(
          '开始学习',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 8),
      ]);
    }

    if (showCards) {
      tiles.addAll([
        _ModeTile(
          title: '只看卡片',
          subtitle: '按熟悉度翻卡片',
          icon: Icons.style_rounded,
          colors: const [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
          onTap: _openCards,
        ),
        const SizedBox(height: 10),
      ]);
    }
    if (showSpeak) {
      tiles.addAll([
        _ModeTile(
          title: '跟读测评',
          subtitle: '听示范，跟读打分',
          icon: Icons.mic_rounded,
          colors: const [Color(0xFFF5C0D4), Color(0xFFF07A9F)],
          onTap: _openSpeak,
        ),
        const SizedBox(height: 10),
      ]);
    }

    if (reviewKinds.isNotEmpty) {
      tiles.addAll([
        const SizedBox(height: 10),
        const Text(
          '复习模式',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 8),
      ]);
      for (final kind in reviewKinds) {
        tiles.addAll([
          _ModeTile(
            title: kind.title,
            subtitle: kind.subtitle,
            icon: kind.icon,
            colors: kind.colors,
            onTap: () => _openReview(kind),
          ),
          const SizedBox(height: 10),
        ]);
      }
    }

    if (tiles.isEmpty) {
      tiles.add(
        const CartoonCard(
          child: Text(
            '老师未开放任何练习模式，请联系老师。',
            style: TextStyle(color: AppTheme.muted, height: 1.45),
          ),
        ),
      );
    }

    return tiles;
  }

  @override
  Widget build(BuildContext context) {
    final wordSet = widget.wordSet;
    final words = wordSet.words;
    final progress = StudyProgressService.instance;
    final known = progress.countOf(wordSet.id, CardFamiliarity.known) +
        progress.countOf(wordSet.id, CardFamiliarity.mastered);
    final fuzzy = progress.countOf(wordSet.id, CardFamiliarity.fuzzy);
    final unknown = progress.countOf(wordSet.id, CardFamiliarity.unknown);
    final needCap = words.length > _previewLimit;
    final visibleCount =
        (!needCap || _showAllPreview) ? words.length : _previewLimit;

    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: Text(_categoryTitle)),
        body: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  CartoonCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEAF2FF),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  wordSet.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppTheme.primary,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                '${wordSet.wordCount} 条',
                                style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          wordSet.subtitle ?? '点开模式开始学习',
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 13,
                          ),
                        ),
                        if (known + fuzzy + unknown > 0) ...[
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              _StatChip(
                                label: '认识',
                                value: '$known',
                                color: const Color(0xFF4EBEB2),
                              ),
                              const SizedBox(width: 8),
                              _StatChip(
                                label: '模糊',
                                value: '$fuzzy',
                                color: const Color(0xFFF0A85C),
                              ),
                              const SizedBox(width: 8),
                              _StatChip(
                                label: '不认识',
                                value: '$unknown',
                                color: const Color(0xFFF07A9F),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (wordSet.source == WordSetSource.homework &&
                      wordSet.allowedModes != null) ...[
                    Text(
                      '老师开放：${homeworkModesSummary(wordSet.allowedModes!)}',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  ..._buildModeSections(wordSet),
                  const SizedBox(height: 8),
                  const Text(
                    '内容预览',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                ]),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _WordPreviewCard(
                        word: words[index],
                        wordSet: wordSet,
                      ),
                    );
                  },
                  childCount: visibleCount,
                  addAutomaticKeepAlives: false,
                ),
              ),
            ),
            if (needCap)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                sliver: SliverToBoxAdapter(
                  child: OutlinedButton(
                    onPressed: () =>
                        setState(() => _showAllPreview = !_showAllPreview),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 46),
                      foregroundColor: AppTheme.primary,
                      side: const BorderSide(color: Color(0xFFE6EAF5)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    child: Text(
                      _showAllPreview ? '收起' : '查看全部 ${words.length} 条',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              )
            else
              const SliverToBoxAdapter(child: SizedBox(height: 28)),
          ],
        ),
      ),
    );
  }
}

class _WordPreviewCard extends StatelessWidget {
  const _WordPreviewCard({
    required this.word,
    required this.wordSet,
  });

  final DemoWord word;
  final DemoWordSet wordSet;

  @override
  Widget build(BuildContext context) {
    final w = word;
    return CartoonCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2,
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
                    fontSize: 11,
                  ),
                ),
              ),
              const Spacer(),
              FavoriteStarButton(word: w, wordSet: wordSet, iconSize: 22),
            ],
          ),
          if (w.hasImage) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: WordFlashImage(url: w.imageUrl!, maxHeight: 72),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            w.en,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              height: 1.25,
            ),
          ),
          if (w.showIpa) ...[
            const SizedBox(height: 2),
            Text(
              w.displayIpa,
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 12,
              ),
            ),
          ],
          const SizedBox(height: 2),
          Align(
            alignment: Alignment.centerLeft,
            child: ZhMeaningRow(
              zh: w.zh,
              fontSize: 13,
              textAlign: TextAlign.left,
              compact: true,
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: EntryPronounceControl(
              text: w.en,
              kind: w.kind,
              compact: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: color,
                fontSize: 16,
              ),
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.colors,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(colors: colors),
            ),
            child: Icon(icon, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
        ],
      ),
    );
  }
}
