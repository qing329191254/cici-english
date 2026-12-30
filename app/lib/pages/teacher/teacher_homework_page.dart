import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/demo_teacher_homework.dart';
import '../../data/demo_word_sets.dart';
import '../../data/homework_modes.dart';
import '../../models/online_user.dart';
import '../../services/teacher_groups_api_service.dart';
import '../../services/teacher_homework_service.dart';
import '../../services/user_directory_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/count_format.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/profile_avatar.dart';
import '../../widgets/word_set_picker_sheet.dart';

class TeacherHomeworkPage extends StatefulWidget {
  const TeacherHomeworkPage({super.key});

  @override
  State<TeacherHomeworkPage> createState() => _TeacherHomeworkPageState();
}

class _TeacherHomeworkPageState extends State<TeacherHomeworkPage> {
  static const _preview = TeacherHomeworkService.homePreviewCount;
  var _tab = TeacherHomeworkListKind.active;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // 首页始终看未筛选总览。
      final err = await TeacherHomeworkService.instance.clearFilters();
      if (err != null && mounted) {
        AppToast.show(context, err);
      }
    });
  }

  Future<void> _refresh({bool showError = true}) async {
    final service = TeacherHomeworkService.instance;
    final err = service.hasFilters
        ? await service.clearFilters()
        : await service.loadFromApi();
    if (err != null && showError && mounted) AppToast.show(context, err);
  }

  Future<void> _openAssign() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const AssignHomeworkPage(),
      ),
    );
    if (!mounted) return;
    await _refresh(showError: false);
  }

  Future<void> _openDetail(String batchId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HomeworkDetailPage(batchId: batchId),
      ),
    );
    if (!mounted) return;
    await _refresh(showError: false);
  }

  Future<void> _openList(TeacherHomeworkListKind kind) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TeacherHomeworkListPage(kind: kind),
      ),
    );
    if (!mounted) return;
    // 子页筛选不带回首页。
    await _refresh(showError: false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TeacherHomeworkService.instance,
      builder: (context, _) {
        final service = TeacherHomeworkService.instance;
        final counts = service.counts;
        if (service.isLoading &&
            service.activeBatches.isEmpty &&
            service.donePage.items.isEmpty) {
          return const CartoonBackground(
            child: SafeArea(
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        final active = service.activeBatches;
        final donePage = service.donePage;
        final doneTotal = donePage.recentTotal + donePage.olderTotal;
        final isActive = _tab == TeacherHomeworkListKind.active;
        final previewBatches = isActive
            ? active.take(_preview).toList()
            : donePage.items.take(_preview).toList();
        final truncated = isActive
            ? (active.length > _preview ||
                service.activeHasMore ||
                counts.active > previewBatches.length)
            : (donePage.items.length > _preview ||
                donePage.hasMore ||
                doneTotal > previewBatches.length);

        return CartoonBackground(
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 16, 0),
                  child: Row(
                    children: [
                      const Expanded(child: PageLogoHeader('Tasks')),
                      FilledButton.tonalIcon(
                        onPressed: _openAssign,
                        icon: const Icon(Icons.add_rounded, size: 20),
                        label: const Text('布置'),
                        style: FilledButton.styleFrom(
                          foregroundColor: AppTheme.buttonPink,
                          backgroundColor: const Color(0xFFF6E8EE),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () => _refresh(),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      children: [
                        _SummaryCard(
                          activeCount: counts.active,
                          recentDone: counts.doneRecent,
                          olderDone: counts.doneOlder,
                          pendingReview: counts.pendingReview,
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: _TabChip(
                                label:
                                    '进行中 ${formatCount(counts.active)}',
                                selected: isActive,
                                onTap: () => setState(
                                  () =>
                                      _tab = TeacherHomeworkListKind.active,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _TabChip(
                                label: '已完成 ${formatCount(doneTotal)}',
                                selected: !isActive,
                                onTap: () => setState(
                                  () => _tab = TeacherHomeworkListKind.done,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _SectionLabel(
                          title: isActive ? '进行中批次' : '已完成批次',
                          hint: isActive
                              ? '未全部完成 · ${formatCount(counts.active)}'
                              : (donePage.olderTotal == 0
                                  ? '近30天 ${formatCount(donePage.recentTotal)}'
                                  : '近30天 ${formatCount(donePage.recentTotal)} · 更早 ${formatCount(donePage.olderTotal)}'),
                        ),
                        const SizedBox(height: 8),
                        if (isActive) ...[
                          if (active.isEmpty)
                            const _EmptyHint('暂无进行中的作业，点右上角布置一份吧')
                          else
                            for (final batch in previewBatches) ...[
                              _HomeworkBatchCard(
                                batch: batch,
                                onTap: () => _openDetail(batch.id),
                              ),
                              const SizedBox(height: 10),
                            ],
                        ] else ...[
                          if (doneTotal == 0)
                            const _EmptyHint('近 30 天还没有全部交齐的批次')
                          else if (previewBatches.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(bottom: 10),
                              child: Text(
                                '近 30 天暂无批次，可查看更早记录',
                                style: TextStyle(
                                  color: AppTheme.muted,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                  height: 1.4,
                                ),
                              ),
                            )
                          else
                            for (final batch in previewBatches) ...[
                              _HomeworkBatchCard(
                                batch: batch,
                                onTap: () => _openDetail(batch.id),
                              ),
                              const SizedBox(height: 10),
                            ],
                        ],
                        if (isActive
                            ? active.isNotEmpty || truncated
                            : doneTotal > 0 || truncated)
                          _OpenAllButton(
                            label: isActive
                                ? (truncated ? '查看更多进行中' : '查看全部进行中')
                                : (truncated ? '查看更多已完成' : '查看全部已完成'),
                            onTap: () => _openList(_tab),
                          ),
                      ],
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

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.activeCount,
    required this.recentDone,
    required this.olderDone,
    required this.pendingReview,
  });

  final int activeCount;
  final int recentDone;
  final int olderDone;
  final int pendingReview;

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '作业批次总览',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
          ),
          const SizedBox(height: 4),
          Text(
            pendingReview == 0
                ? '下方切换进行中 / 已完成；历史默认只看近 30 天'
                : '有待点评录音时可去「点评」Tab 处理',
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 12,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _MiniStat(
                  value: formatCount(activeCount),
                  label: '进行中',
                  color: const Color(0xFFF08A68),
                  bg: const Color(0xFFFFEDE0),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MiniStat(
                  value: formatCount(recentDone),
                  label: olderDone > 0 ? '近30天' : '已完成',
                  color: const Color(0xFF4EBEB2),
                  bg: const Color(0xFFE8F8F0),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MiniStat(
                  value: formatCount(pendingReview),
                  label: '待点评',
                  color: const Color(0xFFF07A9F),
                  bg: const Color(0xFFFFE8F2),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.value,
    required this.label,
    required this.color,
    required this.bg,
  });

  final String value;
  final String label;
  final Color color;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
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
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppTheme.button : const Color(0xFFE6EAF5),
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : AppTheme.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _OpenAllButton extends StatelessWidget {
  const _OpenAllButton({
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        foregroundColor: AppTheme.button,
        side: const BorderSide(color: Color(0xFFE6EAF5)),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 14,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right_rounded, size: 20),
        ],
      ),
    );
  }
}

enum TeacherHomeworkListKind { active, done }

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({
    required this.title,
    required this.hint,
  });

  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            hint,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppTheme.muted,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      child: Text(
        text,
        style: const TextStyle(color: AppTheme.muted, height: 1.4),
      ),
    );
  }
}

/// 进行中 / 已完成作业完整列表（含搜索与分组/学生筛选）。
class TeacherHomeworkListPage extends StatefulWidget {
  const TeacherHomeworkListPage({super.key, required this.kind});

  final TeacherHomeworkListKind kind;

  @override
  State<TeacherHomeworkListPage> createState() =>
      _TeacherHomeworkListPageState();
}

class _TeacherHomeworkListPageState extends State<TeacherHomeworkListPage> {
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  Timer? _searchDebounce;
  var _refreshing = false;
  List<OnlineUser> _students = const [];
  List<TeacherGroup> _groups = const [];
  OnlineUser? _selectedStudent;
  TeacherGroup? _selectedGroup;

  @override
  void initState() {
    super.initState();
    final service = TeacherHomeworkService.instance;
    _searchCtrl.text = service.query;
    _refreshing = true;
    _scrollCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_loadFilterOptions());
      unawaited(_refreshLatest());
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 280) {
      unawaited(_maybeLoadMore());
    }
  }

  bool get _canLoadMore {
    final service = TeacherHomeworkService.instance;
    if (service.isLoading) return false;
    if (widget.kind == TeacherHomeworkListKind.active) {
      return service.activeHasMore && !service.isLoadingMoreActive;
    }
    return service.donePage.hasMore && !service.isLoadingMoreDone;
  }

  Future<void> _maybeLoadMore() async {
    if (!_canLoadMore) return;
    await _loadMore();
    _scheduleFillViewport();
  }

  /// 首屏内容不够一屏但仍有下一页时，继续自动补页。
  void _scheduleFillViewport() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      if (_scrollCtrl.position.maxScrollExtent <= 24) {
        unawaited(_maybeLoadMore());
      }
    });
  }

  Future<void> _loadFilterOptions() async {
    try {
      final results = await Future.wait([
        UserDirectoryService.instance.fetchDirectory(),
        TeacherGroupsApiService.instance.listGroups(),
      ]);
      final directory = results[0] as List<OnlineUser>;
      final groups = results[1] as List<TeacherGroup>;
      final students = directory.where((u) => u.isStudent).toList()
        ..sort((a, b) => a.displayName.compareTo(b.displayName));
      if (!mounted) return;
      final service = TeacherHomeworkService.instance;
      OnlineUser? selectedStudent;
      TeacherGroup? selectedGroup;
      final sid = service.studentIdFilter;
      if (sid != null) {
        for (final s in students) {
          if (s.id == '$sid') {
            selectedStudent = s;
            break;
          }
        }
      }
      final gid = service.groupIdFilter;
      if (gid != null) {
        for (final g in groups) {
          if (g.id == '$gid') {
            selectedGroup = g;
            break;
          }
        }
      }
      setState(() {
        _students = students;
        _groups = groups;
        _selectedStudent = selectedStudent;
        _selectedGroup = selectedGroup;
      });
    } catch (_) {
      // 筛选选项失败时仍可搜索标题
    }
  }

  Future<void> _refreshLatest() async {
    final err = await TeacherHomeworkService.instance.loadFromApi();
    if (!mounted) return;
    setState(() => _refreshing = false);
    if (err != null) AppToast.show(context, err);
    _scheduleFillViewport();
  }

  Future<void> _pullRefresh() async {
    final err = await TeacherHomeworkService.instance.loadFromApi();
    if (err != null && mounted) AppToast.show(context, err);
    if (mounted) _scheduleFillViewport();
  }

  void _onSearchChanged(String value) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () async {
      final err = await TeacherHomeworkService.instance.applyFilters(
        query: value,
      );
      if (err != null && mounted) AppToast.show(context, err);
      if (mounted) _scheduleFillViewport();
    });
  }

  Future<void> _applyScopeFilter(_HomeworkScopeFilterResult result) async {
    setState(() {
      _selectedStudent = result.student;
      _selectedGroup = result.group;
    });
    final String? err;
    if (result.group != null) {
      final gid = int.tryParse(result.group!.id);
      if (gid == null) {
        if (mounted) AppToast.show(context, '无效的分组');
        return;
      }
      err = await TeacherHomeworkService.instance.applyFilters(
        groupId: gid,
        clearStudent: true,
      );
    } else if (result.student != null) {
      final sid = int.tryParse(result.student!.id);
      if (sid == null) {
        if (mounted) AppToast.show(context, '无效的学生');
        return;
      }
      err = await TeacherHomeworkService.instance.applyFilters(
        studentId: sid,
        clearGroup: true,
      );
    } else {
      err = await TeacherHomeworkService.instance.applyFilters(
        clearStudent: true,
        clearGroup: true,
      );
    }
    if (err != null && mounted) AppToast.show(context, err);
    if (mounted) _scheduleFillViewport();
  }

  Future<void> _clearAllFilters() async {
    _searchCtrl.clear();
    setState(() {
      _selectedStudent = null;
      _selectedGroup = null;
    });
    final err = await TeacherHomeworkService.instance.clearFilters();
    if (err != null && mounted) AppToast.show(context, err);
    if (mounted) _scheduleFillViewport();
  }

  Future<void> _openScopeFilter() async {
    if (_students.isEmpty && _groups.isEmpty) {
      await _loadFilterOptions();
      if (!mounted) return;
    }
    final result = await showModalBottomSheet<_HomeworkScopeFilterResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _HomeworkScopeFilterSheet(
        groups: _groups,
        students: _students,
        selectedGroupId: _selectedGroup?.id,
        selectedStudentId: _selectedStudent?.id,
      ),
    );
    if (!mounted || result == null) return;
    await _applyScopeFilter(result);
  }

  Future<void> _openDetail(String batchId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HomeworkDetailPage(batchId: batchId),
      ),
    );
    if (!mounted) return;
    await TeacherHomeworkService.instance.loadFromApi();
  }

  Future<void> _loadMore() async {
    final service = TeacherHomeworkService.instance;
    final err = widget.kind == TeacherHomeworkListKind.active
        ? await service.loadMoreActive()
        : await service.loadMoreDone();
    if (err != null && mounted) AppToast.show(context, err);
  }

  String get _title =>
      widget.kind == TeacherHomeworkListKind.active ? '进行中' : '已完成';

  String get _scopeLabel {
    if (_selectedGroup != null) return '分组：${_selectedGroup!.name}';
    if (_selectedStudent != null) {
      return '学生：${_selectedStudent!.displayName}';
    }
    return '按分组 / 学生';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TeacherHomeworkService.instance,
      builder: (context, _) {
        final service = TeacherHomeworkService.instance;
        final filtering = service.hasFilters;
        final isActive = widget.kind == TeacherHomeworkListKind.active;
        final items =
            isActive ? service.activeBatches : service.donePage.items;
        final donePage = service.donePage;
        final hasMore = isActive ? service.activeHasMore : donePage.hasMore;
        final loadingMore = isActive
            ? service.isLoadingMoreActive
            : service.isLoadingMoreDone;
        final scopeActive =
            _selectedGroup != null || _selectedStudent != null;

        return CartoonBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              title: Text(_title),
              actions: [
                if (_refreshing)
                  const Padding(
                    padding: EdgeInsets.only(right: 16),
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
              ],
            ),
            body: RefreshIndicator(
              onRefresh: _pullRefresh,
              child: ListView(
                controller: _scrollCtrl,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  TextField(
                    controller: _searchCtrl,
                    onChanged: _onSearchChanged,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: '搜索作业标题',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchCtrl.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清除',
                              onPressed: () {
                                _searchCtrl.clear();
                                _onSearchChanged('');
                              },
                              icon: const Icon(Icons.close_rounded),
                            ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _openScopeFilter,
                          icon: Icon(
                            scopeActive
                                ? Icons.filter_alt_rounded
                                : Icons.groups_rounded,
                            size: 18,
                          ),
                          label: Text(
                            _scopeLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.button,
                            side: const BorderSide(color: Color(0xFFD9D4CE)),
                            minimumSize: const Size.fromHeight(44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                      ),
                      if (filtering) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: _clearAllFilters,
                          child: const Text('清除'),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    filtering
                        ? (service.isLoading
                            ? '筛选中…'
                            : '筛选结果 · 已加载 ${formatCount(items.length)}'
                                '${hasMore ? '+' : ''}')
                        : isActive
                            ? '未全部完成 · ${formatCount(service.counts.active)}'
                            : (donePage.olderTotal == 0
                                ? '近30天 ${formatCount(donePage.recentTotal)}'
                                : '近30天 ${formatCount(donePage.recentTotal)} · 更早 ${formatCount(donePage.olderTotal)}'),
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (items.isEmpty && !hasMore)
                    _EmptyHint(
                      filtering
                          ? '没有符合筛选条件的作业'
                          : (isActive
                              ? '暂无进行中的作业'
                              : '近 30 天还没有全部交齐的批次'),
                    )
                  else if (items.isEmpty)
                    _EmptyHint(
                      loadingMore
                          ? '正在加载更早记录…'
                          : '近 30 天暂无已完成批次，下滑可加载更早记录',
                    )
                  else ...[
                    for (var i = 0; i < items.length; i++) ...[
                      if (!isActive &&
                          donePage.olderShown > 0 &&
                          i == donePage.recentShown) ...[
                        const Padding(
                          padding: EdgeInsets.fromLTRB(2, 6, 2, 12),
                          child: Text(
                            '更早记录',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              color: AppTheme.muted,
                            ),
                          ),
                        ),
                      ],
                      _HomeworkBatchCard(
                        batch: items[i],
                        onTap: () => _openDetail(items[i].id),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                  if (loadingMore) ...[
                    const SizedBox(height: 8),
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.4),
                        ),
                      ),
                    ),
                  ] else if (hasMore && items.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Center(
                      child: Text(
                        isActive
                            ? '上滑加载更多'
                            : donePage.hasMoreRecent
                                ? '上滑加载更多'
                                : '上滑加载更早记录',
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ] else if (items.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    const Center(
                      child: Text(
                        '已显示全部',
                        style: TextStyle(
                          color: AppTheme.muted,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HomeworkBatchCard extends StatelessWidget {
  const _HomeworkBatchCard({
    required this.batch,
    required this.onTap,
  });

  final TeacherHomeworkBatch batch;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rate = batch.completionRate;
    final accuracy = batch.avgAccuracy;
    final speak = batch.avgSpeakScore;
    final isDone = batch.status == TeacherHomeworkStatus.done;

    return CartoonCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    colors: isDone
                        ? const [Color(0xFF9EE4DC), Color(0xFF4EBEB2)]
                        : const [Color(0xFFF0B060), Color(0xFFF08A68)],
                  ),
                ),
                child: Icon(
                  isDone
                      ? Icons.check_circle_rounded
                      : Icons.assignment_rounded,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      batch.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      batch.recipientCount > 0
                          ? '${batch.sentAtLabel} · ${batch.wordCount} 词 · '
                              '${batch.completedCount}/${batch.recipientCount} 人完成'
                          : '${batch.sentAtLabel} · ${batch.wordCount} 词 · '
                              '${batch.audienceSummary}',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                      ),
                    ),
                    if (batch.modesSummary.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '模式：${homeworkModesSummary(batch.modesSummary)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: rate,
              minHeight: 6,
              backgroundColor: const Color(0xFFEAF2FF),
              color: isDone
                  ? const Color(0xFF4EBEB2)
                  : const Color(0xFFF07A9F),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _MiniMetric(
                label: '完成率',
                value: '${(rate * 100).round()}%',
              ),
              const SizedBox(width: 14),
              _MiniMetric(
                label: '正确率',
                value: accuracy == null
                    ? '—'
                    : '${(accuracy * 100).round()}%',
              ),
              const SizedBox(width: 14),
              _MiniMetric(
                label: '跟读分',
                value: speak == null ? '—' : speak.round().toString(),
              ),
              if (batch.pendingReviewCount > 0) ...[
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFE8F2),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '待评 ${batch.pendingReviewCount}',
                    style: const TextStyle(
                      color: Color(0xFFF07A9F),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppTheme.muted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13,
          ),
        ),
      ],
    );
  }
}

// ─── 布置作业 ───────────────────────────────────────────────

class AssignHomeworkPage extends StatefulWidget {
  const AssignHomeworkPage({
    super.key,
    this.initialSelectedIds = const {},
  });

  /// 从「用户」Tab 勾人选人后带入
  final Set<String> initialSelectedIds;

  @override
  State<AssignHomeworkPage> createState() => _AssignHomeworkPageState();
}

class _AssignHomeworkPageState extends State<AssignHomeworkPage> {
  DemoWordSet? _wordSet;
  List<DemoWordSet> _sets = const [];
  var _loadingSets = true;
  var _setsLoadFailed = false;
  var _sending = false;

  final _titleCtrl = TextEditingController();
  late Set<String> _selectedStudentIds;
  List<OnlineUser> _students = const [];
  List<(String, List<OnlineUser>)> _studentSections = const [];
  var _loadingStudents = true;
  String? _studentLoadError;
  var _expandPerStudentModes = false;

  /// 全局默认模式；新选中的学生会拷贝这份。
  late Set<HomeworkMode> _defaultModes;

  /// 每人实际开放的模式（可单独改）。
  final Map<String, Set<HomeworkMode>> _modesByStudentId = {};

  @override
  void initState() {
    super.initState();
    _selectedStudentIds = Set<String>.from(widget.initialSelectedIds);
    _defaultModes = Set<HomeworkMode>.from(kAllHomeworkModes);
    for (final id in _selectedStudentIds) {
      _modesByStudentId[id] = Set<HomeworkMode>.from(_defaultModes);
    }
    _sets = TeacherHomeworkService.instance.assignableWordSets();
    final cachedDirectory = UserDirectoryService.instance.cachedDirectory;
    final cachedGroups = TeacherGroupsApiService.instance.cachedGroups;
    if (cachedDirectory != null && cachedGroups != null) {
      _applyStudents(cachedDirectory, cachedGroups);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_loadWordSets());
      unawaited(_loadStudents(silent: !_loadingStudents));
    });
  }

  Future<void> _loadWordSets() async {
    if (!mounted) return;
    setState(() {
      _loadingSets = true;
      _setsLoadFailed = false;
    });
    final service = TeacherHomeworkService.instance;
    final ok = await service.loadAssignableWordSets();
    if (!mounted) return;
    setState(() {
      _sets = service.assignableWordSets();
      _loadingSets = false;
      _setsLoadFailed = !ok;
    });
  }

  bool get _showSetsError => _sets.isEmpty && _setsLoadFailed;

  (String, String) get _setsPlaceholder {
    if (_sets.isNotEmpty) return ('点此选择词集', '教材单元 / 我的词集（来自服务端）');
    if (_loadingSets) return ('正在加载词集…', '教材单元 / 我的词集（来自服务端）');
    if (_setsLoadFailed) return ('词集加载失败', '请检查网络后重试');
    return ('暂无可用词集', '可先在「我的 → 词集管理」里新建词集');
  }

  /// [silent] 时已有缓存在显示：不转圈，刷新失败也保留缓存。
  Future<void> _loadStudents({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loadingStudents = true;
        _studentLoadError = null;
      });
    }
    final groupsApi = TeacherGroupsApiService.instance;
    final groupsFuture = groupsApi.listGroups().catchError(
      (_) => groupsApi.cachedGroups ?? const <TeacherGroup>[],
    );
    try {
      final list = await UserDirectoryService.instance.fetchDirectory();
      final groups = await groupsFuture;
      if (!mounted) return;
      setState(() => _applyStudents(list, groups));
    } catch (e) {
      if (!mounted || silent) return;
      setState(() {
        _students = const [];
        _studentSections = const [];
        _loadingStudents = false;
        _studentLoadError = e.toString();
      });
    }
  }

  void _applyStudents(List<OnlineUser> directory, List<TeacherGroup> groups) {
    final students = directory.where((u) => u.isStudent).toList()
      ..sort((a, b) => a.displayName.compareTo(b.displayName));
    final ids = {for (final s in students) s.id};
    _students = students;
    _studentSections = _buildStudentSections(students, groups);
    _loadingStudents = false;
    _studentLoadError = null;
    _selectedStudentIds.removeWhere((id) => !ids.contains(id));
    _modesByStudentId.removeWhere((id, _) => !_selectedStudentIds.contains(id));
    for (final id in _selectedStudentIds) {
      _modesByStudentId.putIfAbsent(
        id,
        () => Set<HomeworkMode>.from(_defaultModes),
      );
    }
  }

  void _toggleStudent(String id) {
    setState(() {
      if (_selectedStudentIds.contains(id)) {
        _selectedStudentIds.remove(id);
        _modesByStudentId.remove(id);
      } else {
        _selectedStudentIds.add(id);
        _modesByStudentId[id] = Set<HomeworkMode>.from(_defaultModes);
      }
    });
  }

  void _selectGroupMembers(Iterable<String> ids) {
    final valid = {
      for (final id in ids)
        if (_students.any((s) => s.id == id)) id,
    };
    if (valid.isEmpty) return;
    setState(() {
      for (final id in valid) {
        if (_selectedStudentIds.add(id)) {
          _modesByStudentId[id] = Set<HomeworkMode>.from(_defaultModes);
        }
      }
    });
  }

  static List<(String, List<OnlineUser>)> _buildStudentSections(
    List<OnlineUser> students,
    List<TeacherGroup> groups,
  ) {
    final byId = {for (final s in students) s.id: s};
    final grouped = <String>{};
    final sections = <(String, List<OnlineUser>)>[];
    for (final g in groups) {
      final members = <OnlineUser>[];
      for (final id in g.memberIds) {
        final s = byId[id];
        if (s == null) continue;
        members.add(s);
        grouped.add(id);
      }
      members.sort((a, b) => a.displayName.compareTo(b.displayName));
      sections.add((g.name, members));
    }
    final ungrouped = [
      for (final s in students)
        if (!grouped.contains(s.id)) s,
    ];
    if (ungrouped.isNotEmpty || groups.isEmpty) {
      sections.add(('未分组', ungrouped));
    }
    return sections;
  }

  List<OnlineUser> get _selectedStudentsOrdered {
    final selected = _selectedStudentIds;
    return [
      for (final s in _students)
        if (selected.contains(s.id)) s,
    ];
  }

  void _selectAllStudents() {
    setState(() {
      _selectedStudentIds = {for (final s in _students) s.id};
      for (final id in _selectedStudentIds) {
        _modesByStudentId.putIfAbsent(
          id,
          () => Set<HomeworkMode>.from(_defaultModes),
        );
      }
    });
  }

  void _clearStudents() => setState(() {
        _selectedStudentIds.clear();
        _modesByStudentId.clear();
        _expandPerStudentModes = false;
      });

  void _toggleDefaultMode(HomeworkMode mode) {
    setState(() {
      if (_defaultModes.contains(mode)) {
        if (_defaultModes.length <= 1) return;
        _defaultModes.remove(mode);
      } else {
        _defaultModes.add(mode);
      }
      // 同步到尚未单独改过的：简单起见，默认变更同步到所有已选学生
      for (final id in _selectedStudentIds) {
        _modesByStudentId[id] = Set<HomeworkMode>.from(_defaultModes);
      }
    });
  }

  bool _isCustomModes(String studentId) {
    final modes = _modesByStudentId[studentId];
    if (modes == null) return false;
    return modes.length != _defaultModes.length ||
        !modes.containsAll(_defaultModes);
  }

  Future<void> _editStudentModes(OnlineUser student) async {
    final initial = Set<HomeworkMode>.from(
      _modesByStudentId[student.id] ?? _defaultModes,
    );
    final next = await showModalBottomSheet<Set<HomeworkMode>>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _StudentModesSheet(
        studentName: student.displayName,
        initial: initial,
      ),
    );
    if (!mounted || next == null) return;
    setState(() {
      _modesByStudentId[student.id] = next;
    });
  }

  List<int> get _resolvedStudentIds {
    final ids = <int>[];
    for (final id in _selectedStudentIds) {
      final n = int.tryParse(id);
      if (n != null) ids.add(n);
    }
    return ids;
  }

  Map<int, List<String>> get _modesPayload {
    final out = <int, List<String>>{};
    for (final id in _selectedStudentIds) {
      final n = int.tryParse(id);
      if (n == null) continue;
      final modes = _modesByStudentId[id] ?? _defaultModes;
      out[n] = [
        for (final m in kAllHomeworkModes)
          if (modes.contains(m)) m.apiValue,
      ];
    }
    return out;
  }

  bool get _modesOk {
    if (_selectedStudentIds.isEmpty) return false;
    for (final id in _selectedStudentIds) {
      final modes = _modesByStudentId[id] ?? _defaultModes;
      if (modes.isEmpty) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  bool get _canSend =>
      !_sending &&
      _wordSet != null &&
      (_wordSet?.wordCount ?? 0) > 0 &&
      _resolvedStudentIds.isNotEmpty &&
      _modesOk;

  Future<void> _pickWordSet() async {
    final picked = await showModalBottomSheet<DemoWordSet>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => WordSetPickerSheet(
        sets: _sets,
        selectedId: _wordSet?.id,
        subtitle: '发词集即布置作业',
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _wordSet = picked;
      if (_titleCtrl.text.trim().isEmpty ||
          _sets.any((s) => s.title == _titleCtrl.text.trim())) {
        _titleCtrl.text = picked.title;
      }
    });
  }

  Future<void> _send() async {
    final set = _wordSet;
    if (set == null) return;
    setState(() => _sending = true);
    try {
      final batch = await TeacherHomeworkService.instance.assign(
        wordSet: set,
        title: _titleCtrl.text,
        studentIds: _resolvedStudentIds,
        modesByStudent: _modesPayload,
      );
      if (!mounted) return;
      AppToast.show(
        context,
        '已布置「${batch.title}」· ${batch.audienceSummary}',
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('布置作业'),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
          children: [
            const _StepTitle(index: 1, title: '选择词集'),
            const SizedBox(height: 8),
            CartoonCard(
              onTap: _sets.isEmpty ? null : _pickWordSet,
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: const LinearGradient(
                        colors: [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
                      ),
                    ),
                    child: const Icon(
                      Icons.menu_book_rounded,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _wordSet == null
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _setsPlaceholder.$1,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: _showSetsError
                                      ? Colors.red.shade700
                                      : null,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _setsPlaceholder.$2,
                                style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _wordSet!.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${_wordSet!.sourceLabel} · ${_wordSet!.wordCount} 词',
                                style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                  ),
                  if (_showSetsError)
                    TextButton(
                      key: const ValueKey('assign-word-sets-retry'),
                      onPressed: _loadWordSets,
                      child: const Text('重试'),
                    )
                  else if (_sets.isNotEmpty)
                    const Icon(
                      Icons.unfold_more_rounded,
                      color: AppTheme.muted,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _titleCtrl,
              decoration: const InputDecoration(
                labelText: '作业标题（可选）',
                hintText: '默认用词集名称',
              ),
            ),
            const SizedBox(height: 22),
            const _StepTitle(index: 2, title: '选择学生'),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '已选 ${_selectedStudentIds.length} 人'
                    '${_students.isNotEmpty ? ' · 共 ${_students.length} 名学生' : ''}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
                if (_students.isNotEmpty) ...[
                  TextButton(
                    onPressed: _selectAllStudents,
                    child: const Text('全选'),
                  ),
                  TextButton(
                    onPressed:
                        _selectedStudentIds.isEmpty ? null : _clearStudents,
                    child: const Text('清空'),
                  ),
                ],
              ],
            ),
            if (_loadingStudents)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_studentLoadError != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '学生列表加载失败',
                      style: TextStyle(color: Colors.red.shade700, fontSize: 13),
                    ),
                    TextButton(
                      onPressed: _loadStudents,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              )
            else if (_students.isEmpty)
              const Text(
                '暂无可选学生，请稍后在「用户」页刷新后重试。',
                style: TextStyle(color: AppTheme.muted, fontSize: 12, height: 1.4),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final section in _studentSections) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${section.$1} · ${section.$2.length}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        if (section.$2.isNotEmpty)
                          TextButton(
                            onPressed: () => _selectGroupMembers(
                              section.$2.map((s) => s.id),
                            ),
                            child: const Text('选本组'),
                          ),
                      ],
                    ),
                    if (section.$2.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          '暂无成员',
                          style: TextStyle(
                            color: AppTheme.muted,
                            fontSize: 12,
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _StudentPickGrid(
                          students: section.$2,
                          selectedIds: _selectedStudentIds,
                          onToggle: _toggleStudent,
                        ),
                      ),
                  ],
                ],
              ),
            const SizedBox(height: 8),
            const Text(
              '作业将仅发送给所选学生，他们会在「我的作业」中看到该任务。可在「用户」页管理分组。',
              style: TextStyle(color: AppTheme.muted, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 22),
            const _StepTitle(index: 3, title: '练习模式'),
            const SizedBox(height: 8),
            const Text(
              '默认对所有已选学生生效。人多时建议只用默认模式；确需个别调整再展开。',
              style: TextStyle(color: AppTheme.muted, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 10),
            CartoonCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '默认模式',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                  const SizedBox(height: 10),
                  _HomeworkModeChipWrap(
                    selected: _defaultModes,
                    onToggle: _toggleDefaultMode,
                  ),
                ],
              ),
            ),
            if (_selectedStudentIds.isNotEmpty) ...[
              const SizedBox(height: 10),
              Material(
                color: const Color(0xFFF7F9FF),
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  onTap: () => setState(
                    () => _expandPerStudentModes = !_expandPerStudentModes,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _expandPerStudentModes
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: AppTheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _expandPerStudentModes
                                ? '收起按人调整'
                                : '按人单独调整（已选 ${_selectedStudentIds.length} 人，可选）',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              color: AppTheme.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_expandPerStudentModes) ...[
                const SizedBox(height: 10),
                // 紧凑行进主列表滚动；点人再弹层调模式，避免小窗口里硬滑
                for (final student in _selectedStudentsOrdered) ...[
                  Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      onTap: () => _editStudentModes(student),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE6EAF5)),
                        ),
                        child: Row(
                          children: [
                            ProfileAvatar(
                              avatarId: student.avatarId,
                              avatarUrl: student.avatarUrl,
                              size: 40,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    student.displayName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _isCustomModes(student.id)
                                        ? homeworkModesSummary(
                                            _modesByStudentId[student.id]!,
                                          )
                                        : '使用默认模式',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: _isCustomModes(student.id)
                                          ? AppTheme.accentOrange
                                          : AppTheme.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.tune_rounded,
                              size: 20,
                              color: AppTheme.primary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ],
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton(
              onPressed: _canSend ? _send : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.buttonPink,
                disabledBackgroundColor: const Color(0xFFE6EAF5),
              ),
              child: Text(
                _sending
                    ? '提交中…'
                    : (_canSend
                        ? '布置作业'
                        : (_wordSet == null
                            ? '请选择词集'
                            : (_resolvedStudentIds.isEmpty
                                ? '请至少选择一名学生'
                                : '请至少勾选一种模式'))),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StudentModesSheet extends StatefulWidget {
  const _StudentModesSheet({
    required this.studentName,
    required this.initial,
  });

  final String studentName;
  final Set<HomeworkMode> initial;

  @override
  State<_StudentModesSheet> createState() => _StudentModesSheetState();
}

class _StudentModesSheetState extends State<_StudentModesSheet> {
  late Set<HomeworkMode> _selected;

  @override
  void initState() {
    super.initState();
    _selected = Set<HomeworkMode>.from(widget.initial);
  }

  void _toggle(HomeworkMode mode) {
    setState(() {
      if (_selected.contains(mode)) {
        if (_selected.length <= 1) return;
        _selected.remove(mode);
      } else {
        _selected.add(mode);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE6EAF5),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '调整 ${widget.studentName} 的模式',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  '至少保留一种模式',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 16),
                _HomeworkModeChipWrap(
                  selected: _selected,
                  onToggle: _toggle,
                ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(
                      context,
                      Set<HomeworkMode>.from(_selected),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.button,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    child: const Text('保存'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 等宽网格：名字长短不一也每行同样列数，长名省略。
class _StudentPickGrid extends StatelessWidget {
  const _StudentPickGrid({
    required this.students,
    required this.selectedIds,
    required this.onToggle,
  });

  final List<OnlineUser> students;
  final Set<String> selectedIds;
  final ValueChanged<String> onToggle;

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 300 ? 2 : 3;
        // 向下取整：浮点误差让三格之和略超宽度时，Wrap 会掉成一行两个。
        final cellWidth =
            ((constraints.maxWidth - _gap * (columns - 1)) / columns)
                .floorToDouble();
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final student in students)
              SizedBox(
                key: ValueKey('assign-student-${student.id}'),
                width: cellWidth,
                child: _StudentPickCell(
                  student: student,
                  selected: selectedIds.contains(student.id),
                  onTap: () => onToggle(student.id),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StudentPickCell extends StatelessWidget {
  const _StudentPickCell({
    required this.student,
    required this.selected,
    required this.onTap,
  });

  final OnlineUser student;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? const Color(0xFFE6EDFC) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? AppTheme.primary : const Color(0xFFE3E7EF),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                ProfileAvatar(
                  avatarId: student.avatarId,
                  avatarUrl: student.avatarUrl,
                  size: 28,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    student.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: selected ? AppTheme.primary : AppTheme.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeworkModeChipWrap extends StatelessWidget {
  const _HomeworkModeChipWrap({
    required this.selected,
    required this.onToggle,
  });

  final Set<HomeworkMode> selected;
  final ValueChanged<HomeworkMode> onToggle;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final mode in kAllHomeworkModes)
          FilterChip(
            showCheckmark: false,
            selected: selected.contains(mode),
            label: Text(mode.label),
            onSelected: (_) => onToggle(mode),
          ),
      ],
    );
  }
}

class _StepTitle extends StatelessWidget {
  const _StepTitle({required this.index, required this.title});

  final int index;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Color(0xFFF07A9F),
            shape: BoxShape.circle,
          ),
          child: Text(
            '$index',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
      ],
    );
  }
}

// ─── 作业详情 / 完成情况 ───────────────────────────────────

class HomeworkDetailPage extends StatefulWidget {
  const HomeworkDetailPage({super.key, required this.batchId});

  final String batchId;

  @override
  State<HomeworkDetailPage> createState() => _HomeworkDetailPageState();
}

class _HomeworkDetailPageState extends State<HomeworkDetailPage> {
  var _loadingDetail = true;
  String? _detailError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDetail());
  }

  Future<void> _loadDetail() async {
    setState(() {
      _loadingDetail = true;
      _detailError = null;
    });
    try {
      await TeacherHomeworkService.instance.fetchDetail(widget.batchId);
      if (!mounted) return;
      setState(() => _loadingDetail = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingDetail = false;
        _detailError = e.toString();
      });
    }
  }

  Future<void> _confirmDelete(TeacherHomeworkBatch batch) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _DeleteHomeworkConfirmDialog(title: batch.title),
    );
    if (ok != true) return;
    try {
      await TeacherHomeworkService.instance.deleteBatch(batch);
      if (!mounted) return;
      AppToast.show(context, '已删除');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TeacherHomeworkService.instance,
      builder: (context, _) {
        final batch = TeacherHomeworkService.instance.findById(widget.batchId);
        if (batch == null && _loadingDetail) {
          return CartoonBackground(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(title: const Text('作业详情')),
              body: const Center(child: CircularProgressIndicator()),
            ),
          );
        }
        if (batch == null) {
          return CartoonBackground(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(title: const Text('作业详情')),
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _detailError ?? '作业不存在或已删除',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppTheme.muted),
                  ),
                ),
              ),
            ),
          );
        }

        final students = [...batch.students]
          ..sort((a, b) {
            if (a.completed != b.completed) {
              return a.completed ? 1 : -1;
            }
            return a.displayName.compareTo(b.displayName);
          });
        final waitingStudents = _loadingDetail && students.isEmpty;

        return CartoonBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              title: Text(batch.title),
              actions: [
                IconButton(
                  tooltip: '删除',
                  onPressed: () => _confirmDelete(batch),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                CartoonCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        batch.wordSetTitle,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${batch.sentAtLabel} 布置 · ${batch.wordCount} 词 · '
                        '${batch.audienceSummary}',
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: _DetailStat(
                              label: '完成率',
                              value:
                                  '${(batch.completionRate * 100).round()}%',
                              color: const Color(0xFFF07A9F),
                            ),
                          ),
                          Expanded(
                            child: _DetailStat(
                              label: '正确率',
                              value: batch.avgAccuracy == null
                                  ? '—'
                                  : '${(batch.avgAccuracy! * 100).round()}%',
                              color: const Color(0xFF5B84EA),
                            ),
                          ),
                          Expanded(
                            child: _DetailStat(
                              label: '跟读分',
                              value: batch.avgSpeakScore == null
                                  ? '—'
                                  : batch.avgSpeakScore!.round().toString(),
                              color: const Color(0xFF4EBEB2),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _SectionLabel(
                  title: '学生进度',
                  hint: batch.recipientCount > 0
                      ? '${batch.completedCount}/${batch.recipientCount}'
                      : '暂无收件人',
                ),
                const SizedBox(height: 8),
                if (_detailError != null && students.isEmpty)
                  CartoonCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _detailError!,
                          style: const TextStyle(
                            color: AppTheme.muted,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: _loadDetail,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  )
                else if (waitingStudents)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (students.isEmpty)
                  const CartoonCard(
                    child: Text(
                      '暂无按学生的完成进度数据。',
                      style: TextStyle(color: AppTheme.muted, height: 1.45),
                    ),
                  )
                else
                  for (final student in students) ...[
                    _StudentProgressCard(
                      student: student,
                      onWaiveSpeak: student.speakUnpassedCount > 0
                          ? () => _confirmWaiveSpeak(batch, student)
                          : null,
                    ),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmWaiveSpeak(
    TeacherHomeworkBatch batch,
    HomeworkStudentProgress student,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _WaiveSpeakConfirmDialog(
        name: student.displayName,
        passScore: batch.speakPassScore,
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await TeacherHomeworkService.instance.waiveStudentSpeak(
        batchId: batch.id,
        studentId: student.userId,
      );
      if (!mounted) return;
      AppToast.show(context, '已放行该生未过关的跟读');
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    }
  }
}

class _WaiveSpeakConfirmDialog extends StatelessWidget {
  const _WaiveSpeakConfirmDialog({required this.name, required this.passScore});

  final String name;
  final int passScore;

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
            const Text(
              '放行跟读',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '确认放行「$name」尚未达到 $passScore 分的跟读？放行后这些词的跟读算过关，选择和拼写仍要自己完成。',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 28),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.primary,
                        side: const BorderSide(color: Color(0xFFE6EAF5)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: const Text('确认放行'),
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
                        backgroundColor: AppTheme.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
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

class _DeleteHomeworkConfirmDialog extends StatelessWidget {
  const _DeleteHomeworkConfirmDialog({required this.title});

  final String title;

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
            const Text(
              '删除作业',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '确定删除「$title」吗？删除后不可恢复。',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 28),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFF07A9F),
                        side: const BorderSide(
                          color: Color(0xFFF07A9F),
                          width: 1.2,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('删除'),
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

class _DetailStat extends StatelessWidget {
  const _DetailStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 20,
            color: color,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            color: AppTheme.muted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _StudentProgressCard extends StatelessWidget {
  const _StudentProgressCard({
    required this.student,
    this.onWaiveSpeak,
  });

  final HomeworkStudentProgress student;
  final VoidCallback? onWaiveSpeak;

  @override
  Widget build(BuildContext context) {
    final done = student.completed;
    final total = student.masteryWordCount;
    return CartoonCard(
      child: Row(
        children: [
          ProfileAvatar(
            avatarId: student.avatarId,
            avatarUrl: student.avatarUrl,
            size: 44,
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
                        student.displayName,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: done
                            ? const Color(0xFFE6F8EF)
                            : const Color(0xFFFFEDE0),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        done ? '已完成' : '未完成',
                        style: TextStyle(
                          color: done
                              ? const Color(0xFF4EBEB2)
                              : const Color(0xFFF07A9F),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    if (total > 0) '已过关 ${student.masteredCount}/$total',
                    if (student.accuracy != null)
                      '正确率 ${(student.accuracy! * 100).round()}%'
                    else if (total > 0 &&
                        homeworkModesHaveAccuracy(student.allowedModes))
                      '正确率 —',
                    if (student.speakScore != null)
                      '跟读 ${student.speakScore!.round()}',
                    if (student.recordingCount > 0)
                      '录音 ${student.recordingCount}',
                    if (student.pendingReviewCount > 0)
                      '待评 ${student.pendingReviewCount}',
                    if (total == 0 &&
                        student.accuracy == null &&
                        student.speakScore == null &&
                        student.recordingCount == 0)
                      '尚未开始',
                  ].join(' · '),
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                  ),
                ),
                if (onWaiveSpeak != null) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: onWaiveSpeak,
                      child: Text('放行跟读（还剩 ${student.speakUnpassedCount} 词）'),
                    ),
                  ),
                ],
                if (student.allowedModes.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '模式：${homeworkModesSummary(student.allowedModes)}',
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeworkScopeFilterResult {
  const _HomeworkScopeFilterResult({this.group, this.student});

  final TeacherGroup? group;
  final OnlineUser? student;
}

class _HomeworkScopeFilterSheet extends StatefulWidget {
  const _HomeworkScopeFilterSheet({
    required this.groups,
    required this.students,
    this.selectedGroupId,
    this.selectedStudentId,
  });

  final List<TeacherGroup> groups;
  final List<OnlineUser> students;
  final String? selectedGroupId;
  final String? selectedStudentId;

  @override
  State<_HomeworkScopeFilterSheet> createState() =>
      _HomeworkScopeFilterSheetState();
}

class _HomeworkScopeFilterSheetState extends State<_HomeworkScopeFilterSheet> {
  final _queryCtrl = TextEditingController();
  var _keyword = '';
  Timer? _filterDebounce;

  @override
  void dispose() {
    _filterDebounce?.cancel();
    _queryCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _filterDebounce?.cancel();
    // 人多时避免每个按键都全量过滤 + rebuild。
    _filterDebounce = Timer(const Duration(milliseconds: 160), () {
      if (!mounted) return;
      setState(() => _keyword = value.trim().toLowerCase());
    });
  }

  List<TeacherGroup> get _filteredGroups {
    if (_keyword.isEmpty) return widget.groups;
    return [
      for (final g in widget.groups)
        if (g.name.toLowerCase().contains(_keyword)) g,
    ];
  }

  List<OnlineUser> get _filteredStudents {
    if (_keyword.isEmpty) return widget.students;
    return [
      for (final s in widget.students)
        if (s.displayName.toLowerCase().contains(_keyword)) s,
    ];
  }

  List<_ScopeFilterRow> _buildRows(
    List<TeacherGroup> groups,
    List<OnlineUser> students,
  ) {
    final rows = <_ScopeFilterRow>[];
    if (groups.isNotEmpty) {
      rows.add(const _ScopeFilterRow.header('分组'));
      for (final g in groups) {
        rows.add(_ScopeFilterRow.group(g));
      }
    }
    if (students.isNotEmpty) {
      rows.add(const _ScopeFilterRow.header('学生'));
      for (final s in students) {
        rows.add(_ScopeFilterRow.student(s));
      }
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final groups = _filteredGroups;
    final students = _filteredStudents;
    final rows = _buildRows(groups, students);
    return Container(
      height: media.size.height * 0.72,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD9D4CE),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '按分组 / 学生',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(
                      context,
                      const _HomeworkScopeFilterResult(),
                    ),
                    child: const Text('不限'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                '分组优先：只看布置给该组成员的作业；也可选单个学生',
                style: TextStyle(color: AppTheme.muted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _queryCtrl,
                onChanged: _onQueryChanged,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: '搜索分组或学生',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _queryCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清除',
                          onPressed: () {
                            _filterDebounce?.cancel();
                            _queryCtrl.clear();
                            setState(() => _keyword = '');
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: widget.groups.isEmpty && widget.students.isEmpty
                    ? const Center(
                        child: Text(
                          '暂无分组或学生',
                          style: TextStyle(color: AppTheme.muted),
                        ),
                      )
                    : rows.isEmpty
                        ? const Center(
                            child: Text(
                              '没有匹配结果',
                              style: TextStyle(color: AppTheme.muted),
                            ),
                          )
                        : ListView.builder(
                            itemCount: rows.length,
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            itemBuilder: (context, index) {
                              final row = rows[index];
                              final header = row.header;
                              if (header != null) {
                                return Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    2,
                                    index == 0 ? 4 : 10,
                                    2,
                                    8,
                                  ),
                                  child: Text(
                                    header,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                );
                              }
                              final group = row.group;
                              if (group != null) {
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _ScopeFilterTile(
                                    title: group.name,
                                    subtitle: '${group.memberIds.length} 人',
                                    selected:
                                        group.id == widget.selectedGroupId,
                                    leading: const SizedBox(
                                      width: 40,
                                      height: 40,
                                      child: Icon(
                                        Icons.groups_rounded,
                                        color: AppTheme.primary,
                                      ),
                                    ),
                                    onTap: () => Navigator.pop(
                                      context,
                                      _HomeworkScopeFilterResult(group: group),
                                    ),
                                  ),
                                );
                              }
                              final student = row.student!;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _ScopeFilterTile(
                                  title: student.displayName,
                                  selected:
                                      student.id == widget.selectedStudentId,
                                  leading: ProfileAvatar(
                                    avatarId: student.avatarId,
                                    avatarUrl: student.avatarUrl,
                                    size: 40,
                                  ),
                                  onTap: () => Navigator.pop(
                                    context,
                                    _HomeworkScopeFilterResult(
                                      student: student,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScopeFilterRow {
  const _ScopeFilterRow._({this.header, this.group, this.student});

  const _ScopeFilterRow.header(String title)
      : this._(header: title);

  const _ScopeFilterRow.group(TeacherGroup value)
      : this._(group: value);

  const _ScopeFilterRow.student(OnlineUser value)
      : this._(student: value);

  final String? header;
  final TeacherGroup? group;
  final OnlineUser? student;
}

class _ScopeFilterTile extends StatelessWidget {
  const _ScopeFilterTile({
    required this.title,
    required this.selected,
    required this.leading,
    required this.onTap,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final Widget leading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFEDE4DA) : const Color(0xFFEEEBE6),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (selected)
                const Icon(Icons.check_rounded, color: AppTheme.primary),
            ],
          ),
        ),
      ),
    );
  }
}
