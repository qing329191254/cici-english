import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/teacher_review.dart';
import '../../services/teacher_review_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/count_format.dart';
import '../../widgets/profile_avatar.dart';
import 'review_detail_page.dart';

enum _ItemFilter { pending, done, all }

class TeacherReviewBatchPage extends StatefulWidget {
  const TeacherReviewBatchPage({super.key, required this.batchId});

  final String batchId;

  @override
  State<TeacherReviewBatchPage> createState() => _TeacherReviewBatchPageState();
}

class _TeacherReviewBatchPageState extends State<TeacherReviewBatchPage> {
  static const _pageSize = 20;

  final _scrollCtrl = ScrollController();
  late _ItemFilter _filter;
  /// 默认不展示「作业未完成」学生的零散待评
  var _includeIncomplete = false;
  var _visibleLimit = _pageSize;

  @override
  void initState() {
    super.initState();
    final batch = TeacherReviewService.instance.batchById(widget.batchId);
    _filter = (batch != null && batch.pendingCount == 0)
        ? _ItemFilter.done
        : _ItemFilter.pending;
    // 若没有已完成学生的待评、只有零散录音，自动打开「含进行中」
    if (batch != null &&
        batch.pendingFromCompleted == 0 &&
        batch.pendingFromIncomplete > 0) {
      _includeIncomplete = true;
    }
    _scrollCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scheduleFillViewport();
    });
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  TeacherReviewStatus? get _status => switch (_filter) {
        _ItemFilter.pending => TeacherReviewStatus.pending,
        _ItemFilter.done => TeacherReviewStatus.done,
        _ItemFilter.all => null,
      };

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 280) {
      _loadMoreIfNeeded();
    }
  }

  void _resetWindow() {
    _visibleLimit = _pageSize;
  }

  void _setFilter(_ItemFilter next) {
    if (next == _filter) return;
    setState(() {
      _filter = next;
      _resetWindow();
    });
    _scheduleFillViewport();
  }

  void _setIncludeIncomplete(bool value) {
    setState(() {
      _includeIncomplete = value;
      _resetWindow();
    });
    _scheduleFillViewport();
  }

  void _scheduleFillViewport() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      if (_scrollCtrl.position.maxScrollExtent <= 24) {
        _loadMoreIfNeeded();
      }
    });
  }

  void _loadMoreIfNeeded({int? total}) {
    final count = total ?? _currentTotalCount();
    if (_visibleLimit >= count) return;
    setState(() {
      _visibleLimit = (_visibleLimit + _pageSize).clamp(0, count);
    });
    _scheduleFillViewport();
  }

  int _currentTotalCount() {
    final includeIncomplete =
        _filter == _ItemFilter.pending ? _includeIncomplete : true;
    final groups = TeacherReviewService.instance.studentGroupsInBatch(
      widget.batchId,
      status: _status,
      includeIncompleteHomework: includeIncomplete,
    );
    if (_filter == _ItemFilter.pending) return groups.length;
    return groups.fold<int>(0, (sum, g) => sum + g.items.length);
  }

  List<_BatchBodyRow> _buildBodyRows({
    required List<TeacherReviewStudentGroup> groups,
    required bool includeIncomplete,
    required bool hiddenIncomplete,
  }) {
    if (groups.isEmpty) {
      return [
        _BatchBodyRow.empty(
          hiddenIncomplete
              ? '暂无已完成学生的待评\n可打开上方「含进行中的零散录音」'
              : (_filter == _ItemFilter.pending
                  ? '本批没有待点评录音'
                  : '本筛选下暂无录音'),
        ),
      ];
    }
    if (_filter == _ItemFilter.pending) {
      return [
        for (final group in groups.take(_visibleLimit))
          _BatchBodyRow.group(group),
      ];
    }
    final items = <TeacherReviewItem>[
      for (final group in groups) ...group.items,
    ];
    return [
      for (final item in items.take(_visibleLimit)) _BatchBodyRow.item(item),
    ];
  }

  Future<void> _openStudent(
    TeacherReviewStudentGroup group, {
    required bool includeIncompleteHomework,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _StudentReviewsPage(
          group: group,
          includeIncompleteHomework: includeIncompleteHomework,
        ),
      ),
    );
  }

  Future<void> _openDetail(
    TeacherReviewItem item, {
    required bool includeIncompleteHomework,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TeacherReviewDetailPage(
          reviewId: item.id,
          includeIncompleteHomework: includeIncompleteHomework,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TeacherReviewService.instance,
      builder: (context, _) {
        final service = TeacherReviewService.instance;
        final batch = service.batchById(widget.batchId);
        if (batch == null) {
          return CartoonBackground(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(title: const Text('批次点评')),
              body: const Center(child: Text('批次不存在')),
            ),
          );
        }

        final includeIncomplete =
            _filter == _ItemFilter.pending ? _includeIncomplete : true;
        final groups = service.studentGroupsInBatch(
          widget.batchId,
          status: _status,
          includeIncompleteHomework: includeIncomplete,
        );
        final hiddenIncomplete = _filter == _ItemFilter.pending &&
            !_includeIncomplete &&
            batch.pendingFromIncomplete > 0;
        final totalCount = _filter == _ItemFilter.pending
            ? groups.length
            : groups.fold<int>(0, (sum, g) => sum + g.items.length);
        final rows = _buildBodyRows(
          groups: groups,
          includeIncomplete: includeIncomplete,
          hiddenIncomplete: hiddenIncomplete,
        );
        final hasMore = groups.isNotEmpty && _visibleLimit < totalCount;

        return CartoonBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(title: Text(batch.title)),
            body: CustomScrollView(
              controller: _scrollCtrl,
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
                              children: [
                                Expanded(
                                  child: Text(
                                    batch.hasPending ? '本批待办' : '本批已完成',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${batch.doneCount}/${batch.totalCount}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: batch.progress,
                                minHeight: 7,
                                backgroundColor: const Color(0xFFEAF2FF),
                                color: batch.hasPending
                                    ? const Color(0xFFF07A9F)
                                    : const Color(0xFF4EBEB2),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              batch.hasPending
                                  ? '默认先看作业已完成学生；未完成学生的零散录音可手动打开'
                                  : '本批录音已全部点评，可回看历史评语',
                              style: const TextStyle(
                                color: AppTheme.muted,
                                fontSize: 12,
                                height: 1.35,
                              ),
                            ),
                            if (batch.hasPending) ...[
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Flexible(
                                    child: _MiniTag(
                                      text:
                                          '已完成待评 ${formatCount(batch.pendingFromCompleted)}',
                                      fg: const Color(0xFF4EBEB2),
                                      bg: const Color(0xFFE8F8F0),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: _MiniTag(
                                      text:
                                          '进行中待评 ${formatCount(batch.pendingFromIncomplete)}',
                                      fg: const Color(0xFFF0A85C),
                                      bg: const Color(0xFFFFEDE0),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _FilterChip(
                            label: '待点评 ${formatCount(batch.pendingCount)}',
                            selected: _filter == _ItemFilter.pending,
                            onTap: () => _setFilter(_ItemFilter.pending),
                          ),
                          _FilterChip(
                            label: '已点评 ${formatCount(batch.doneCount)}',
                            selected: _filter == _ItemFilter.done,
                            onTap: () => _setFilter(_ItemFilter.done),
                          ),
                          _FilterChip(
                            label: '全部',
                            selected: _filter == _ItemFilter.all,
                            onTap: () => _setFilter(_ItemFilter.all),
                          ),
                        ],
                      ),
                      if (_filter == _ItemFilter.pending) ...[
                        const SizedBox(height: 12),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            '含进行中的零散录音',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Text(
                            batch.pendingFromIncomplete == 0
                                ? '当前没有未完成学生的待评'
                                : '另有 ${formatCount(batch.pendingFromIncomplete)} 条来自未完成作业',
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontSize: 12,
                            ),
                          ),
                          value: _includeIncomplete,
                          activeThumbColor: const Color(0xFFF07A9F),
                          onChanged: batch.pendingFromIncomplete == 0
                              ? null
                              : _setIncludeIncomplete,
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        _filter == _ItemFilter.pending ? '按学生聚合' : '录音列表',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ]),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        if (index >= rows.length) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Center(
                              child: Text(
                                hasMore ? '上滑加载更多' : '已显示全部',
                                style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          );
                        }
                        final row = rows[index];
                        final emptyText = row.emptyText;
                        if (emptyText != null) {
                          return CartoonCard(
                            padding:
                                const EdgeInsets.fromLTRB(20, 28, 20, 28),
                            child: Text(
                              emptyText,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: AppTheme.muted,
                                height: 1.4,
                              ),
                            ),
                          );
                        }
                        final group = row.group;
                        if (group != null) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _StudentGroupTile(
                              group: group,
                              onTap: () => _openStudent(
                                group,
                                includeIncompleteHomework: includeIncomplete,
                              ),
                            ),
                          );
                        }
                        final item = row.item!;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _ReviewTile(
                            item: item,
                            onTap: () => _openDetail(
                              item,
                              includeIncompleteHomework: includeIncomplete,
                            ),
                          ),
                        );
                      },
                      childCount: rows.length + (groups.isEmpty ? 0 : 1),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BatchBodyRow {
  const _BatchBodyRow._({this.group, this.item, this.emptyText});

  const _BatchBodyRow.group(TeacherReviewStudentGroup value)
      : this._(group: value);

  const _BatchBodyRow.item(TeacherReviewItem value) : this._(item: value);

  const _BatchBodyRow.empty(String text) : this._(emptyText: text);

  final TeacherReviewStudentGroup? group;
  final TeacherReviewItem? item;
  final String? emptyText;
}

class _StudentReviewsPage extends StatefulWidget {
  const _StudentReviewsPage({
    required this.group,
    required this.includeIncompleteHomework,
  });

  final TeacherReviewStudentGroup group;
  final bool includeIncompleteHomework;

  @override
  State<_StudentReviewsPage> createState() => _StudentReviewsPageState();
}

class _StudentReviewsPageState extends State<_StudentReviewsPage> {
  static const _pageSize = 20;

  final _scrollCtrl = ScrollController();
  var _visibleLimit = _pageSize;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scheduleFillViewport();
    });
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  List<TeacherReviewItem> _resolveList() {
    final items = TeacherReviewService.instance.itemsInBatch(
      widget.group.batchId,
      studentId: widget.group.studentId,
      status: TeacherReviewStatus.pending,
      includeIncompleteHomework: widget.includeIncompleteHomework,
    );
    if (items.isNotEmpty) return items;
    return TeacherReviewService.instance.itemsInBatch(
      widget.group.batchId,
      studentId: widget.group.studentId,
      includeIncompleteHomework: widget.includeIncompleteHomework,
    );
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 280) {
      _loadMoreIfNeeded();
    }
  }

  void _scheduleFillViewport() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      if (_scrollCtrl.position.maxScrollExtent <= 24) {
        _loadMoreIfNeeded();
      }
    });
  }

  void _loadMoreIfNeeded() {
    final count = _resolveList().length;
    if (_visibleLimit >= count) return;
    setState(() {
      _visibleLimit = (_visibleLimit + _pageSize).clamp(0, count);
    });
    _scheduleFillViewport();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TeacherReviewService.instance,
      builder: (context, _) {
        final list = _resolveList();
        final latest =
            list.isNotEmpty ? list.first : widget.group.items.first;
        final visible = list.take(_visibleLimit).toList();
        final hasMore = _visibleLimit < list.length;

        return CartoonBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(title: Text('${latest.studentName} 的录音')),
            body: CustomScrollView(
              controller: _scrollCtrl,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  sliver: SliverToBoxAdapter(
                    child: CartoonCard(
                      child: Row(
                        children: [
                          ProfileAvatar(
                            avatarId: latest.studentAvatarId,
                            avatarUrl: latest.studentAvatarUrl,
                            size: 52,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  latest.studentName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 17,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${latest.homeworkLabel} · ${latest.progressLabel}',
                                  style: const TextStyle(
                                    color: AppTheme.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        if (index >= visible.length) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Center(
                              child: Text(
                                hasMore ? '上滑加载更多' : '已显示全部',
                                style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          );
                        }
                        final item = visible[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _ReviewTile(
                            item: item,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => TeacherReviewDetailPage(
                                  reviewId: item.id,
                                  includeIncompleteHomework:
                                      widget.includeIncompleteHomework,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                      childCount: visible.length + (list.isEmpty ? 0 : 1),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StudentGroupTile extends StatelessWidget {
  const _StudentGroupTile({required this.group, required this.onTap});

  final TeacherReviewStudentGroup group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      onTap: onTap,
      child: Row(
        children: [
          ProfileAvatar(
            avatarId: group.studentAvatarId,
            avatarUrl: group.studentAvatarUrl,
            size: 48,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        group.studentName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    _MiniTag(
                      text: '${group.pendingCount} 条待听',
                      fg: const Color(0xFFF07A9F),
                      bg: const Color(0xFFFFE8F2),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${group.homeworkLabel} · ${group.progressLabel}',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                  ),
                ),
                if (!group.homeworkCompleted) ...[
                  const SizedBox(height: 6),
                  const Text(
                    '零散录音 · 整份作业尚未交齐',
                    style: TextStyle(
                      color: Color(0xFFF0A85C),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
        ],
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({
    required this.text,
    required this.fg,
    required this.bg,
  });

  final String text;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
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
    return Material(
      color: selected ? AppTheme.button : Colors.white,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? AppTheme.button : const Color(0xFFE6EAF5),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : AppTheme.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile({required this.item, required this.onTap});

  final TeacherReviewItem item;
  final VoidCallback onTap;

  Color get _scoreColor {
    if (item.aiScore >= 85) return const Color(0xFF4EBEB2);
    if (item.aiScore >= 75) return const Color(0xFFF0A85C);
    return const Color(0xFFF07A9F);
  }

  String get _timeLabel {
    final diff = DateTime.now().difference(item.submittedAt);
    if (diff.inMinutes < 60) return '${diff.inMinutes.clamp(1, 59)} 分钟前';
    if (diff.inHours < 24) return '${diff.inHours} 小时前';
    if (diff.inDays == 1) return '昨天';
    return '${diff.inDays} 天前';
  }

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      onTap: onTap,
      child: Row(
        children: [
          ProfileAvatar(
            avatarId: item.studentAvatarId,
            avatarUrl: item.studentAvatarUrl,
            size: 48,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.studentName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: item.isPending
                            ? const Color(0xFFFFE8F2)
                            : const Color(0xFFE8F8F0),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        item.isPending ? '待听' : '已评',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: item.isPending
                              ? const Color(0xFFF07A9F)
                              : const Color(0xFF4EBEB2),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${item.word} · ${item.wordZh}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${item.homeworkLabel} · ${item.progressLabel}',
                  style: TextStyle(
                    color: item.homeworkCompleted
                        ? AppTheme.muted
                        : const Color(0xFFF0A85C),
                    fontSize: 12,
                    fontWeight: item.homeworkCompleted
                        ? FontWeight.w400
                        : FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$_timeLabel · AI ${item.aiScore} 分',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            children: [
              Text(
                '${item.aiScore}',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: _scoreColor,
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
            ],
          ),
        ],
      ),
    );
  }
}
