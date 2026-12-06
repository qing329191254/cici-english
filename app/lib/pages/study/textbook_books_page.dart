import 'package:flutter/material.dart';

import '../../data/demo_word_sets.dart';
import '../../services/study_progress_service.dart';
import '../../theme/app_theme.dart';
import 'word_set_list_page.dart';

class TextbookBooksPage extends StatefulWidget {
  const TextbookBooksPage({
    super.key,
    required this.books,
    required this.onOpenUnit,
  });

  final List<TextbookBook> books;
  final Future<void> Function(DemoWordSet set) onOpenUnit;

  @override
  State<TextbookBooksPage> createState() => _TextbookBooksPageState();
}

enum _BookFilter { all, inProgress, completed }

class _TextbookBooksPageState extends State<TextbookBooksPage> {
  final _searchController = TextEditingController();
  String _keyword = '';
  _BookFilter _filter = _BookFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  double _bookRatio(TextbookBook book) {
    final progress = StudyProgressService.instance;
    final total = book.wordCount;
    if (total <= 0) return 0;
    var rated = 0;
    for (final unit in book.units) {
      rated += progress.ratedCount(unit.id);
    }
    return (rated / total).clamp(0.0, 1.0);
  }

  bool _bookOpenedRecently(TextbookBook book) {
    final progress = StudyProgressService.instance;
    return book.units.any((u) => progress.wasOpenedRecently(u.id));
  }

  int _bookRecentRank(TextbookBook book) {
    final progress = StudyProgressService.instance;
    var best = -1;
    for (final unit in book.units) {
      final index = progress.recentIndex(unit.id);
      if (index == -1) continue;
      if (best == -1 || index < best) best = index;
    }
    return best;
  }

  List<TextbookBook> get _visibleBooks {
    final keyword = _keyword.trim().toLowerCase();
    final filtered = widget.books.where((book) {
      final matchesKeyword =
          keyword.isEmpty || book.title.toLowerCase().contains(keyword);
      if (!matchesKeyword) return false;
      final ratio = _bookRatio(book);
      return switch (_filter) {
        _BookFilter.all => true,
        _BookFilter.inProgress => ratio > 0 && ratio < 1,
        _BookFilter.completed => ratio >= 1,
      };
    }).toList();

    filtered.sort((a, b) {
      final aRecent = _bookRecentRank(a);
      final bRecent = _bookRecentRank(b);
      if (aRecent == -1 && bRecent == -1) return 0;
      if (aRecent == -1) return 1;
      if (bRecent == -1) return -1;
      return aRecent.compareTo(bRecent);
    });
    return filtered;
  }

  Future<void> _openBook(TextbookBook book) async {
    if (book.units.length == 1) {
      await widget.onOpenUnit(book.units.first);
      if (mounted) setState(() {});
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WordSetListPage(
          title: book.title,
          sets: book.units,
          onOpen: widget.onOpenUnit,
          groupSets: false,
          useShortTitle: true,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final books = _visibleBooks;
    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('课本 / 词库')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _keyword = value),
              decoration: InputDecoration(
                hintText: '搜索教材名称',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _keyword.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _keyword = '');
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _FilterChip(
                  label: '全部',
                  selected: _filter == _BookFilter.all,
                  onTap: () => setState(() => _filter = _BookFilter.all),
                ),
                _FilterChip(
                  label: '学习中',
                  selected: _filter == _BookFilter.inProgress,
                  onTap: () => setState(() => _filter = _BookFilter.inProgress),
                ),
                _FilterChip(
                  label: '已完成',
                  selected: _filter == _BookFilter.completed,
                  onTap: () => setState(() => _filter = _BookFilter.completed),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (books.isEmpty)
              const CartoonCard(
                child: Text(
                  '没有符合条件的教材',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            for (final book in books) ...[
              _BookTile(
                book: book,
                ratio: _bookRatio(book),
                recent: _bookOpenedRecently(book),
                onTap: () => _openBook(book),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      selectedColor: const Color(0xFFEAF2FF),
      side: BorderSide(
        color: selected ? AppTheme.primary : const Color(0xFFE6EAF5),
      ),
      labelStyle: TextStyle(
        color: selected ? AppTheme.primary : AppTheme.ink,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _BookTile extends StatelessWidget {
  const _BookTile({
    required this.book,
    required this.ratio,
    required this.recent,
    required this.onTap,
  });

  final TextbookBook book;
  final double ratio;
  final bool recent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final statusText = ratio >= 1
        ? '已完成'
        : ratio > 0
            ? '学习中'
            : '未开始';
    final statusColor = ratio >= 1
        ? const Color(0xFF4EBEB2)
        : ratio > 0
            ? const Color(0xFFF0A85C)
            : AppTheme.muted;

    return CartoonCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: const LinearGradient(
                colors: [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
              ),
            ),
            child: const Icon(Icons.menu_book_rounded, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  book.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${book.unitCount} 个单元 · ${book.wordCount} 词'
                  '${recent ? ' · 最近学过' : ''}',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  statusText,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (ratio > 0) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 5,
                      backgroundColor: const Color(0xFFEAF2FF),
                      color: const Color(0xFF5B84EA),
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
