import 'package:flutter/material.dart';

import '../../data/demo_word_sets.dart';
import '../../services/study_progress_service.dart';
import '../../theme/app_theme.dart';

enum _SetFilter { all, inProgress, completed }

class WordSetListPage extends StatefulWidget {
  const WordSetListPage({
    super.key,
    required this.title,
    required this.sets,
    required this.onOpen,
    this.groupSets = true,
    this.useShortTitle = false,
    this.loadLatest,
  });

  final String title;
  final List<DemoWordSet> sets;
  final Future<void> Function(DemoWordSet set) onOpen;

  /// 作业等场景按状态分组；教材单元列表关闭。
  final bool groupSets;

  /// 教材单元页只显示 Unit 名，不带书名。
  final bool useShortTitle;

  /// 进页后静默拉取最新列表（先推页再拉，避免点「更多」卡顿）。
  final Future<List<DemoWordSet>> Function()? loadLatest;

  @override
  State<WordSetListPage> createState() => _WordSetListPageState();
}

class _WordSetListPageState extends State<WordSetListPage> {
  final _searchController = TextEditingController();
  String _keyword = '';
  _SetFilter _filter = _SetFilter.all;
  late List<DemoWordSet> _sets;
  var _refreshing = false;

  @override
  void initState() {
    super.initState();
    _sets = List<DemoWordSet>.from(widget.sets);
    if (widget.loadLatest != null) {
      _refreshing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _refreshLatest());
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refreshLatest() async {
    final loadLatest = widget.loadLatest;
    if (loadLatest == null) return;
    try {
      final latest = await loadLatest();
      if (!mounted) return;
      setState(() {
        _sets = List<DemoWordSet>.from(latest);
        _refreshing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _refreshing = false);
    }
  }

  String _setTitle(DemoWordSet set) =>
      widget.useShortTitle ? set.shortTitle : set.title;

  List<DemoWordSet> get _visibleSets {
    final progress = StudyProgressService.instance;
    final keyword = _keyword.trim().toLowerCase();
    final filtered = _sets.where((set) {
      final title = _setTitle(set).toLowerCase();
      final matchesKeyword = keyword.isEmpty ||
          title.contains(keyword) ||
          set.title.toLowerCase().contains(keyword) ||
          (set.subtitle?.toLowerCase().contains(keyword) ?? false);
      if (!matchesKeyword) return false;

      final ratio = progress.completionRatio(set.id, set.wordCount);
      return switch (_filter) {
        _SetFilter.all => true,
        _SetFilter.inProgress => ratio > 0 && ratio < 1,
        _SetFilter.completed => ratio >= 1,
      };
    }).toList();

    filtered.sort((a, b) {
      final aRecent = progress.recentIndex(a.id);
      final bRecent = progress.recentIndex(b.id);
      if (aRecent == -1 && bRecent == -1) return 0;
      if (aRecent == -1) return 1;
      if (bRecent == -1) return -1;
      return aRecent.compareTo(bRecent);
    });
    return filtered;
  }

  Map<String, List<DemoWordSet>> get _groupedSets {
    final groups = <String, List<DemoWordSet>>{};
    for (final set in _visibleSets) {
      (groups[_groupLabel(set)] ??= []).add(set);
    }
    return groups;
  }

  String _groupLabel(DemoWordSet set) {
    if (widget.title.contains('作业')) {
      final subtitle = set.subtitle ?? '';
      if (subtitle.contains('待完成')) return '待完成';
      if (subtitle.contains('已完成')) return '已完成';
      if (subtitle.contains('点评')) return '待点评';
      return '老师作业';
    }
    return set.sourceLabel;
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleSets;
    final groupedSets = widget.groupSets ? _groupedSets : null;
    final showEmptyLoading = _refreshing && _sets.isEmpty;
    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: Text(widget.title)),
        body: showEmptyLoading
            ? const Center(
                child: CircularProgressIndicator(color: AppTheme.primary),
              )
            : Stack(
                children: [
                  ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: [
                      TextField(
                        controller: _searchController,
                        onChanged: (value) => setState(() => _keyword = value),
                        decoration: InputDecoration(
                          hintText:
                              widget.useShortTitle ? '搜索单元名称' : '搜索词集名称',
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
                            selected: _filter == _SetFilter.all,
                            onTap: () =>
                                setState(() => _filter = _SetFilter.all),
                          ),
                          _FilterChip(
                            label: '学习中',
                            selected: _filter == _SetFilter.inProgress,
                            onTap: () => setState(
                              () => _filter = _SetFilter.inProgress,
                            ),
                          ),
                          _FilterChip(
                            label: '已完成',
                            selected: _filter == _SetFilter.completed,
                            onTap: () => setState(
                              () => _filter = _SetFilter.completed,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (visible.isEmpty)
                        const CartoonCard(
                          child: Text(
                            '没有符合条件的词集',
                            style: TextStyle(
                              color: AppTheme.muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      else if (groupedSets != null)
                        for (final entry in groupedSets.entries) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 4, bottom: 8),
                            child: Text(
                              entry.key,
                              style: const TextStyle(
                                color: AppTheme.muted,
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          for (final set in entry.value) ...[
                            _WordSetTile(
                              set: set,
                              title: _setTitle(set),
                              onTap: () async {
                                await widget.onOpen(set);
                                if (mounted) setState(() {});
                              },
                            ),
                            const SizedBox(height: 10),
                          ],
                        ]
                      else
                        for (final set in visible) ...[
                          _WordSetTile(
                            set: set,
                            title: _setTitle(set),
                            onTap: () async {
                              await widget.onOpen(set);
                              if (mounted) setState(() {});
                            },
                          ),
                          const SizedBox(height: 10),
                        ],
                    ],
                  ),
                  if (_refreshing && _sets.isNotEmpty)
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: LinearProgressIndicator(
                        minHeight: 2,
                        backgroundColor: Colors.transparent,
                        color: AppTheme.primary,
                      ),
                    ),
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

class _WordSetTile extends StatelessWidget {
  const _WordSetTile({
    required this.set,
    required this.title,
    required this.onTap,
  });

  final DemoWordSet set;
  final String title;
  final VoidCallback onTap;

  List<Color> get _colors => switch (set.source) {
        WordSetSource.homework => const [Color(0xFFF0B060), Color(0xFFF08A68)],
        WordSetSource.textbook => const [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
        WordSetSource.mine => const [Color(0xFFC4A8F0), Color(0xFF9B7AE8)],
        WordSetSource.demo => const [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
      };

  IconData get _icon => switch (set.source) {
        WordSetSource.homework => Icons.assignment_rounded,
        WordSetSource.textbook => Icons.auto_stories_rounded,
        WordSetSource.mine => Icons.bookmark_rounded,
        WordSetSource.demo => set.id == 'weak_words'
            ? Icons.auto_graph_rounded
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
                  title,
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
                const SizedBox(height: 6),
                Text(
                  statusText,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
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
