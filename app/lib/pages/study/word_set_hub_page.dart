import 'package:flutter/material.dart';

import '../../data/demo_word_sets.dart';
import '../../data/demo_words.dart';
import '../../data/homework_modes.dart';
import '../../data/word_entry_adapter.dart';
import '../../services/auth_service.dart';
import '../../services/homework_api_service.dart';
import '../../services/points_mall_service.dart';
import '../../services/study_progress_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_toast.dart';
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
  late DemoWordSet _wordSet;
  var _submittingHomework = false;
  final _homeworkApi = HomeworkApiService();
  List<StudentSpeakReview> _reviews = const [];
  var _reviewsFailed = false;
  var _reviewsRequest = 0;

  @override
  void initState() {
    super.initState();
    _wordSet = widget.wordSet;
    if (_wordSet.source == WordSetSource.homework) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _reloadHomework();
        _loadReviews();
      });
    }
  }

  Future<void> _loadReviews() async {
    final hwId = _homeworkId;
    if (hwId == null || !mounted) return;
    final request = ++_reviewsRequest;
    if (_reviewsFailed) setState(() => _reviewsFailed = false);
    try {
      final items = await _homeworkApi.listSpeakReviews(hwId);
      if (!mounted || request != _reviewsRequest) return;
      setState(() => _reviews = items);
    } catch (_) {
      if (!mounted || request != _reviewsRequest) return;
      setState(() {
        _reviews = const [];
        _reviewsFailed = true;
      });
    }
  }

  List<Widget> _buildReviewsSection() {
    if (!_isHomework || (_reviews.isEmpty && !_reviewsFailed)) return const [];
    return [
      const SizedBox(height: 8),
      const Text(
        '老师点评',
        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
      ),
      const SizedBox(height: 8),
      if (_reviewsFailed)
        CartoonCard(
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '点评加载失败',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(onPressed: _loadReviews, child: const Text('重试')),
            ],
          ),
        )
      else
        for (final review in _reviews)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _SpeakReviewCard(review: review),
          ),
      const SizedBox(height: 8),
    ];
  }

  @override
  void didUpdateWidget(covariant WordSetHubPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.wordSet.id != widget.wordSet.id ||
        oldWidget.wordSet.homeworkDone != widget.wordSet.homeworkDone) {
      _wordSet = widget.wordSet;
    }
  }

  bool get _isHomework => _wordSet.source == WordSetSource.homework;

  int? get _homeworkId => parseHomeworkId(_wordSet.id);

  bool get _homeworkDone => _wordSet.homeworkDone == true;

  Future<bool> _confirmHomeworkAction({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _HomeworkSubmitConfirmDialog(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
      ),
    );
    return ok == true;
  }

  Future<void> _reloadHomework() async {
    final hwId = _homeworkId;
    if (hwId == null) return;
    try {
      final items = await _homeworkApi.listStudent();
      StudentHomeworkItem? match;
      for (final item in items) {
        if (item.homeworkId == hwId) {
          match = item;
          break;
        }
      }
      final loaded = match;
      if (loaded == null || !mounted) return;
      setState(() => _wordSet = loaded.wordSet);
    } catch (_) {}
  }

  Future<void> _submitHomework() async {
    final hwId = _homeworkId;
    if (hwId == null || _submittingHomework) return;
    if (_wordSet.homeworkMasteryReady != true) {
      final done = _wordSet.homeworkMasteredCount ?? 0;
      final total = _wordSet.homeworkMasteryWordCount ?? _wordSet.wordCount;
      AppToast.show(context, '还有单词未过关（$done/$total），请先完成作业练习');
      return;
    }
    final ok = await _confirmHomeworkAction(
      title: '交作业',
      message: '确认提交「${_wordSet.title}」？交了仍可继续练习。',
      confirmLabel: '确认交作业',
    );
    if (!ok || !mounted) return;
    setState(() => _submittingHomework = true);
    try {
      final result = await _homeworkApi.complete(hwId);
      if (!mounted) return;
      final points = result.points;
      if (points != null) {
        PointsMallService.instance.syncBalanceFromServer(points);
        final session = await AuthService().restoreSession();
        if (session != null) {
          await AuthService().saveSession(session.copyWith(points: points));
        }
      }
      if (!mounted) return;
      setState(() {
        _wordSet = _wordSet.copyWith(homeworkDone: true);
      });
      final delta = result.submitPointsDelta;
      AppToast.show(
        context,
        delta > 0 ? '已交作业，+$delta 积分' : '已交作业',
      );
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    } finally {
      if (mounted) setState(() => _submittingHomework = false);
    }
  }

  Future<void> _withdrawHomework() async {
    final hwId = _homeworkId;
    if (hwId == null || _submittingHomework) return;
    final ok = await _confirmHomeworkAction(
      title: '撤回交作业',
      message: '确认撤回「${_wordSet.title}」的提交？老师端会回到未完成。',
      confirmLabel: '确认撤回',
    );
    if (!ok || !mounted) return;
    setState(() => _submittingHomework = true);
    try {
      await _homeworkApi.uncomplete(hwId);
      if (!mounted) return;
      setState(() {
        _wordSet = _wordSet.copyWith(homeworkDone: false);
      });
      AppToast.show(context, '已撤回交作业');
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    } finally {
      if (mounted) setState(() => _submittingHomework = false);
    }
  }

  List<Widget> _buildHomeworkSubmitSection() {
    if (!_isHomework || _homeworkId == null) return const [];
    return [
      const SizedBox(height: 16),
      if (_homeworkDone) ...[
        const Text(
          '已交老师，仍可继续练习',
          style: TextStyle(
            color: AppTheme.muted,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: OutlinedButton(
            onPressed: _submittingHomework ? null : _withdrawHomework,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.primary,
              side: const BorderSide(color: Color(0xFFE6EAF5)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
              textStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: _submittingHomework
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('撤回交作业'),
          ),
        ),
      ] else ...[
        Text(
          _wordSet.homeworkMasteryReady == true
              ? '全部单词已过关，可以交作业'
              : '已掌握 ${_wordSet.homeworkMasteredCount ?? 0}/${_wordSet.homeworkMasteryWordCount ?? _wordSet.wordCount}，过关后才能交作业',
          style: const TextStyle(
            color: AppTheme.muted,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: FilledButton(
            onPressed: _submittingHomework ? null : _submitHomework,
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
            child: _submittingHomework
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('交作业'),
          ),
        ),
      ],
      const SizedBox(height: 12),
    ];
  }

  Future<void> _openFlow() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LearnFlowPage(wordSet: _wordSet),
      ),
    );
    if (!mounted) return;
    if (_isHomework) {
      _loadReviews();
      await _reloadHomework();
    } else {
      setState(() {});
    }
  }

  Future<void> _openCards() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CardStudyPage(wordSet: _wordSet),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openReview(ReviewKind kind) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReviewSessionPage(wordSet: _wordSet, kind: kind),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openSpeak() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SpeakStudyPage(wordSet: _wordSet),
      ),
    );
    if (mounted) setState(() {});
  }

  String get _categoryTitle {
    if (widget.categoryTitle != null && widget.categoryTitle!.trim().isNotEmpty) {
      return widget.categoryTitle!;
    }
    final set = _wordSet;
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

    if (isHomework) {
      tiles.addAll([
        const Text(
          '开始学习',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 8),
        _ModeTile(
          title: '开始作业',
          subtitle: '系统带练，不会的词会反复出现，全部过关后才能交',
          icon: Icons.auto_awesome_rounded,
          colors: const [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
          onTap: _openFlow,
        ),
        const SizedBox(height: 10),
      ]);
      return tiles;
    }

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
    final wordSet = _wordSet;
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
                  ..._buildHomeworkSubmitSection(),
                  ..._buildReviewsSection(),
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

class _SpeakReviewCard extends StatelessWidget {
  const _SpeakReviewCard({required this.review});

  final StudentSpeakReview review;

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  review.wordZh.isEmpty
                      ? review.word
                      : '${review.word} · ${review.wordZh}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF2FF),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '跟读 ${review.score} 分',
                  style: const TextStyle(
                    color: AppTheme.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            review.comment,
            style: const TextStyle(
              color: AppTheme.ink,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              height: 1.45,
            ),
          ),
        ],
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

class _HomeworkSubmitConfirmDialog extends StatelessWidget {
  const _HomeworkSubmitConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
  });

  final String title;
  final String message;
  final String confirmLabel;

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
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.ink,
                        side: const BorderSide(color: Color(0xFFE6EAF5)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: Text(confirmLabel),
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
