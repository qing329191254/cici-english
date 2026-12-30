import 'dart:async';

import 'package:flutter/material.dart';

import '../data/demo_word_sets.dart';
import '../services/favorite_words_service.dart';
import '../services/speak_pass_score.dart';
import '../services/study_catalog_service.dart';
import '../services/study_progress_service.dart';
import '../services/weak_words.dart';
import '../theme/app_theme.dart';
import '../widgets/app_toast.dart';
import 'study/favorites_page.dart';
import 'study/textbook_books_page.dart';
import 'study/word_set_hub_page.dart';
import 'study/word_set_list_page.dart';

class StudyPage extends StatefulWidget {
  const StudyPage({super.key});

  @override
  State<StudyPage> createState() => _StudyPageState();
}

class _StudyPageState extends State<StudyPage> {
  final _catalog = StudyCatalogService.instance;
  final _progress = StudyProgressService.instance;
  late bool _booting;

  @override
  void initState() {
    super.initState();
    _booting = !_catalog.isLoaded || !_progress.isReady;
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshCatalog());
  }

  Future<void> _refreshCatalog({bool force = false}) async {
    final needWait = !_catalog.isLoaded || !_progress.isReady;
    if (needWait && mounted) setState(() => _booting = true);
    unawaited(SpeakPassScore.instance.refresh());
    try {
      await Future.wait([
        _progress.ensureReady(),
        _catalog.ensureLoaded(force: force),
        FavoriteWordsService.instance.ensureLoaded(),
      ]);
    } catch (_) {
      // loadError 在下方统一提示
    }
    if (!mounted) return;
    if (_catalog.loadError != null) {
      AppToast.show(context, _catalog.loadError!);
    }
    setState(() => _booting = false);
  }

  List<DemoWordSet> _allWordSets(DemoWordSet weakSet) {
    return [
      ..._catalog.homeworkSets,
      ..._catalog.textbookSets,
      ..._catalog.mineSets,
      if (weakSet.wordCount > 0) weakSet,
    ];
  }

  List<DemoWordSet> _buildRecentSets(DemoWordSet weakSet) {
    final progress = StudyProgressService.instance;
    final all = _allWordSets(weakSet);
    all.sort((a, b) {
      final aIndex = progress.recentIndex(a.id);
      final bIndex = progress.recentIndex(b.id);
      if (aIndex == -1 && bIndex == -1) return 0;
      if (aIndex == -1) return 1;
      if (bIndex == -1) return -1;
      return aIndex.compareTo(bIndex);
    });
    return all.where((set) => progress.wasOpenedRecently(set.id)).take(3).toList();
  }

  Future<void> _openSetList(String title, List<DemoWordSet> sets) async {
    final isHomework = title == '老师作业';
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WordSetListPage(
          title: title,
          sets: sets,
          onOpen: (set) => _openSet(set, categoryTitle: title),
          // 先进页再静默刷新，避免点「更多」在首页卡住等网络。
          loadLatest: isHomework
              ? () async {
                  await _catalog.ensureLoaded(force: true);
                  return _catalog.homeworkSets;
                }
              : null,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openTextbookCatalog(List<DemoWordSet> textbooks) async {
    final books = groupTextbookBooks(textbooks);
    if (books.isEmpty) return;
    if (books.length == 1) {
      final book = books.first;
      if (book.units.length == 1) {
        await _openSet(book.units.first, categoryTitle: '课本 / 词库');
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => WordSetListPage(
            title: book.title,
            sets: book.units,
            onOpen: (set) => _openSet(set, categoryTitle: '课本 / 词库'),
            groupSets: false,
            useShortTitle: true,
          ),
        ),
      );
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TextbookBooksPage(
            books: books,
            onOpenUnit: (set) => _openSet(set, categoryTitle: '课本 / 词库'),
          ),
        ),
      );
    }
    if (mounted) setState(() {});
  }

  DemoWordSet? _textbookPreview(List<DemoWordSet> textbooks) {
    if (textbooks.isEmpty) return null;
    final progress = StudyProgressService.instance;
    DemoWordSet? best;
    var bestIndex = -1;
    for (final set in textbooks) {
      final index = progress.recentIndex(set.id);
      if (index == -1) continue;
      if (best == null || index < bestIndex) {
        best = set;
        bestIndex = index;
      }
    }
    return best ?? textbooks.first;
  }

  DemoWordSet _buildWeakWordSet() {
    return buildWeakWordSet(
      _allWordSets(
        const DemoWordSet(
          id: '_empty',
          title: '',
          source: WordSetSource.demo,
          words: [],
        ),
      ),
    );
  }

  Future<void> _openFavorites() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const FavoritesPage()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openSet(DemoWordSet set, {String? categoryTitle}) async {
    if (set.id == 'favorites') {
      await _openFavorites();
      return;
    }
    if (set.wordCount == 0) {
      AppToast.show(
        context,
        set.id == 'weak_words' ? '暂无薄弱词' : '暂无单词',
      );
      return;
    }
    StudyProgressService.instance.markOpened(set.id);
    unawaited(noteStudiedWordSet(set.id));
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WordSetHubPage(
          wordSet: set,
          categoryTitle: categoryTitle,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        FavoriteWordsService.instance,
        _catalog,
        SpeakPassScore.instance,
      ]),
      builder: (context, _) => _buildBody(),
    );
  }

  Widget _buildBody() {
    final homework = _catalog.homeworkSets;
    final textbooks = _catalog.textbookSets;
    final textbookBooks = groupTextbookBooks(textbooks);
    final mine = _catalog.mineSets;
    final weakSet = _buildWeakWordSet();
    final favoriteSet = FavoriteWordsService.instance.buildEntryWordSet();
    final recentSets = _buildRecentSets(weakSet);
    final homeworkPreview = homework.take(1).toList();
    final textbookPreview = _textbookPreview(textbooks);
    final textbookMoreCount = textbookBooks.fold<int>(
      0,
      (sum, book) => sum + book.unitCount,
    );
    final showTextbookMore = textbookMoreCount > 1;
    final showSkeleton = _booting && (!_catalog.isLoaded || !_progress.isReady);
    final recentSkeletonCount = _progress.recentPreviewCount;

    return CartoonBackground(
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PageLogoHeader('Study'),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => _refreshCatalog(force: true),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  children: [
                    if (showSkeleton) ...[
                    if (recentSkeletonCount > 0) ...[
                      _SectionTitle(
                        title: '最近学习',
                        hint: '$recentSkeletonCount 个',
                      ),
                      const SizedBox(height: 8),
                      for (var i = 0; i < recentSkeletonCount; i++) ...[
                        const _WordSetTileSkeleton(),
                        const SizedBox(height: 10),
                      ],
                      const SizedBox(height: 8),
                    ],
                    const _SectionTitle(title: '老师作业', hint: '加载中'),
                    const SizedBox(height: 8),
                    const _WordSetTileSkeleton(),
                    const SizedBox(height: 10),
                    const SizedBox(height: 10),
                    const _SectionTitle(title: '课本 / 词库', hint: '加载中'),
                    const SizedBox(height: 8),
                    const _WordSetTileSkeleton(),
                    const SizedBox(height: 10),
                    const SizedBox(height: 10),
                    const _SectionTitle(title: '我的 / 薄弱词', hint: '加载中'),
                    const SizedBox(height: 8),
                    const _WordSetTileSkeleton(),
                    const SizedBox(height: 10),
                    const _WordSetTileSkeleton(),
                  ] else ...[
                    if (recentSets.isNotEmpty) ...[
                      _SectionTitle(
                        title: '最近学习',
                        hint: '${recentSets.length} 个',
                      ),
                      const SizedBox(height: 8),
                      for (final set in recentSets) ...[
                        _WordSetTile(
                          set: set,
                          onTap: () => _openSet(set, categoryTitle: '最近学习'),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                    const SizedBox(height: 18),
                    _SectionTitle(
                      title: '老师作业',
                      hint: '${homework.length} 份',
                      onMore: homework.length > 1
                          ? () => _openSetList('老师作业', homework)
                          : null,
                    ),
                    const SizedBox(height: 8),
                    for (final set in homeworkPreview) ...[
                      _WordSetTile(
                        set: set,
                        onTap: () => _openSet(set, categoryTitle: '老师作业'),
                      ),
                      const SizedBox(height: 10),
                    ],
                    const SizedBox(height: 10),
                    _SectionTitle(
                      title: '课本 / 词库',
                      hint: textbookBooks.isEmpty
                          ? '0 册'
                          : '${textbookBooks.length} 册',
                      onMore: showTextbookMore
                          ? () => _openTextbookCatalog(textbooks)
                          : null,
                    ),
                    const SizedBox(height: 8),
                    if (textbookPreview != null) ...[
                      _WordSetTile(
                        set: textbookPreview,
                        onTap: () => _openSet(
                          textbookPreview,
                          categoryTitle: '课本 / 词库',
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    const SizedBox(height: 10),
                    _SectionTitle(
                      title: '我的 / 薄弱词',
                      hint: '${mine.length + 2} 个',
                    ),
                    const SizedBox(height: 8),
                    _WordSetTile(
                      set: weakSet,
                      onTap: () => _openSet(weakSet, categoryTitle: '薄弱词本'),
                    ),
                    const SizedBox(height: 10),
                    _WordSetTile(
                      set: favoriteSet,
                      onTap: _openFavorites,
                    ),
                    const SizedBox(height: 10),
                    for (final set in mine) ...[
                      _WordSetTile(
                        set: set,
                        onTap: () => _openSet(set, categoryTitle: '我的词集'),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.hint,
    this.onMore,
  });

  final String title;
  final String hint;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const Spacer(),
        Text(
          hint,
          style: const TextStyle(
            color: AppTheme.muted,
            fontWeight: FontWeight.w600,
            fontSize: 12,
          ),
        ),
        if (onMore != null) ...[
          const SizedBox(width: 10),
          InkWell(
            onTap: onMore,
            borderRadius: BorderRadius.circular(999),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Text(
                '更多',
                style: TextStyle(
                  color: AppTheme.primary,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _WordSetTileSkeleton extends StatelessWidget {
  const _WordSetTileSkeleton();

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: const Color(0xFFEAF2FF),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 14,
                  width: 140,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF2FF),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  height: 10,
                  width: 96,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF2FF),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WordSetTile extends StatelessWidget {
  const _WordSetTile({required this.set, required this.onTap});

  final DemoWordSet set;
  final VoidCallback onTap;

  List<Color> get _colors => switch (set.source) {
        WordSetSource.homework => const [Color(0xFFF0B060), Color(0xFFF08A68)],
        WordSetSource.textbook => const [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
        WordSetSource.mine => const [Color(0xFFC4A8F0), Color(0xFF9B7AE8)],
        WordSetSource.demo => const [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
      };

  IconData get _icon => switch (set.source) {
        WordSetSource.homework => Icons.assignment_rounded,
        WordSetSource.textbook => Icons.menu_book_rounded,
        WordSetSource.mine => Icons.bookmark_rounded,
        WordSetSource.demo => set.id == 'weak_words'
            ? Icons.auto_fix_high_rounded
            : set.id == 'favorites'
                ? Icons.star_rounded
                : Icons.fitness_center_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final progress = StudyProgressService.instance;
    final rated = progress.ratedCount(set.id);
    final ratio = progress.completionRatio(set.id, set.wordCount);
    final subtitle = set.subtitle ??
        '${set.sourceLabel} · ${set.wordCount} 词'
            '${rated > 0 ? ' · 已过 $rated' : ''}';

    return CartoonCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(colors: _colors),
            ),
            child: Icon(_icon, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  set.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                  ),
                ),
                if (rated > 0) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 5,
                      backgroundColor: const Color(0xFFEAF2FF),
                      color: _colors.last,
                    ),
                  ),
                ],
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
