import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/demo_teacher_homework.dart';
import '../../data/demo_word_sets.dart';
import '../../data/homework_modes.dart';
import '../../models/online_user.dart';
import '../../services/teacher_homework_service.dart';
import '../../services/user_directory_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/count_format.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/profile_avatar.dart';

class TeacherHomeworkPage extends StatefulWidget {
  const TeacherHomeworkPage({super.key});

  @override
  State<TeacherHomeworkPage> createState() => _TeacherHomeworkPageState();
}

class _TeacherHomeworkPageState extends State<TeacherHomeworkPage> {
  final _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  List<OnlineUser> _students = const [];
  OnlineUser? _selectedStudent;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final err = await TeacherHomeworkService.instance.loadFromApi();
      if (err != null && mounted) {
        AppToast.show(context, err);
      }
      await _loadStudents();
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStudents() async {
    try {
      final list = await UserDirectoryService.instance.fetchDirectory();
      final students = list.where((u) => u.isStudent).toList()
        ..sort((a, b) => a.displayName.compareTo(b.displayName));
      if (!mounted) return;
      setState(() => _students = students);
    } catch (_) {
      // 筛选下拉失败时仍可搜索标题
    }
  }

  void _onSearchChanged(String value) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () async {
      final err = await TeacherHomeworkService.instance.applyFilters(
        query: value,
      );
      if (err != null && mounted) AppToast.show(context, err);
    });
  }

  Future<void> _setStudentFilter(OnlineUser? student) async {
    setState(() => _selectedStudent = student);
    final String? err;
    if (student == null) {
      err = await TeacherHomeworkService.instance.applyFilters(
        clearStudent: true,
      );
    } else {
      final sid = int.tryParse(student.id);
      if (sid == null) {
        if (mounted) AppToast.show(context, '无效的学生');
        return;
      }
      err = await TeacherHomeworkService.instance.applyFilters(studentId: sid);
    }
    if (err != null && mounted) AppToast.show(context, err);
  }

  Future<void> _clearFilters() async {
    _searchCtrl.clear();
    setState(() => _selectedStudent = null);
    final err = await TeacherHomeworkService.instance.clearFilters();
    if (err != null && mounted) AppToast.show(context, err);
  }

  Future<void> _openStudentFilter() async {
    if (_students.isEmpty) {
      await _loadStudents();
      if (!mounted) return;
    }
    final result = await showModalBottomSheet<_StudentFilterResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _StudentFilterSheet(
        students: _students,
        selectedId: _selectedStudent?.id,
      ),
    );
    if (!mounted || result == null) return;
    await _setStudentFilter(result.student);
  }

  Future<void> _loadMoreActive() async {
    final err = await TeacherHomeworkService.instance.loadMoreActive();
    if (err != null && mounted) AppToast.show(context, err);
  }

  Future<void> _loadMoreDone() async {
    final err = await TeacherHomeworkService.instance.loadMoreDone();
    if (err != null && mounted) AppToast.show(context, err);
  }

  Future<void> _openAssign() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const AssignHomeworkPage(),
      ),
    );
  }

  Future<void> _openDetail(String batchId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HomeworkDetailPage(batchId: batchId),
      ),
    );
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
            service.donePage.items.isEmpty &&
            !service.hasFilters) {
          return const CartoonBackground(
            child: SafeArea(
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        final active = service.activeBatches;
        final donePage = service.donePage;
        final done = donePage.items;
        final filtering = service.hasFilters;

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
                          foregroundColor: const Color(0xFFF07A9F),
                          backgroundColor: const Color(0xFFFFEDE0),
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
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    children: [
                      _SummaryRow(
                        activeCount: counts.active,
                        recentDone: counts.doneRecent,
                        olderDone: counts.doneOlder,
                        pendingReview: counts.pendingReview,
                      ),
                      const SizedBox(height: 14),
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
                                    setState(() {});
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
                              onPressed: _openStudentFilter,
                              icon: const Icon(Icons.person_search_rounded, size: 18),
                              label: Text(
                                _selectedStudent == null
                                    ? '按学生筛选'
                                    : '学生：${_selectedStudent!.displayName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.primary,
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
                              onPressed: _clearFilters,
                              child: const Text('清除筛选'),
                            ),
                          ],
                        ],
                      ),
                      if (filtering) ...[
                        const SizedBox(height: 8),
                        Text(
                          service.isLoading
                              ? '筛选中…'
                              : '已筛选 · 进行中 ${active.length}'
                                  '${service.activeHasMore ? '+' : ''}'
                                  ' · 已完成 ${done.length}'
                                  '${donePage.hasMore ? '+' : ''}',
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      _SectionLabel(
                        title: '进行中',
                        hint: filtering
                            ? '筛选结果'
                            : '未全部完成 · ${formatCount(counts.active)}',
                      ),
                      const SizedBox(height: 8),
                      if (active.isEmpty)
                        _EmptyHint(
                          filtering
                              ? '没有符合筛选条件的进行中作业'
                              : '暂无进行中的作业，点右上角布置一份吧',
                        )
                      else ...[
                        for (final batch in active) ...[
                          _HomeworkBatchCard(
                            batch: batch,
                            onTap: () => _openDetail(batch.id),
                          ),
                          const SizedBox(height: 10),
                        ],
                        if (service.activeHasMore) ...[
                          OutlinedButton(
                            onPressed: service.isLoadingMoreActive
                                ? null
                                : _loadMoreActive,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(46),
                              foregroundColor: AppTheme.primary,
                              side: const BorderSide(color: Color(0xFFE6EAF5)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              service.isLoadingMoreActive ? '加载中…' : '加载更多进行中',
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                      ],
                      const SizedBox(height: 12),
                      _SectionLabel(
                        title: '已完成',
                        hint: donePage.olderTotal == 0
                            ? '近30天 ${formatCount(donePage.recentTotal)}'
                            : '近30天 ${formatCount(donePage.recentTotal)} · 更早 ${formatCount(donePage.olderTotal)}',
                      ),
                      const SizedBox(height: 8),
                      if (done.isEmpty && !donePage.hasMore)
                        _EmptyHint(
                          filtering
                              ? '没有符合筛选条件的已完成作业'
                              : '近 30 天还没有全部交齐的批次',
                        )
                      else ...[
                        if (done.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 12),
                            child: Text(
                              '近 30 天暂无已完成批次，可加载更早记录',
                              style: TextStyle(
                                color: AppTheme.muted,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        for (var i = 0; i < done.length; i++) ...[
                          if (donePage.olderShown > 0 &&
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
                            batch: done[i],
                            onTap: () => _openDetail(done[i].id),
                          ),
                          const SizedBox(height: 10),
                        ],
                        if (donePage.hasMore) ...[
                          const SizedBox(height: 4),
                          OutlinedButton(
                            onPressed:
                                service.isLoadingMoreDone ? null : _loadMoreDone,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(46),
                              foregroundColor: AppTheme.primary,
                              side: const BorderSide(color: Color(0xFFE6EAF5)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              service.isLoadingMoreDone
                                  ? '加载中…'
                                  : donePage.hasMoreRecent
                                      ? '加载更多'
                                      : '加载更早 · 剩余 ${formatCount(donePage.remainingOlder)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ] else if (donePage.total > 0) ...[
                          const SizedBox(height: 8),
                          const Center(
                            child: Text(
                              '已显示全部已完成批次',
                              style: TextStyle(
                                color: AppTheme.muted,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ],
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

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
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
    return Row(
      children: [
        Expanded(
          child: _StatChip(
            label: '进行中',
            value: formatCount(activeCount),
            colors: const [Color(0xFFF0B060), Color(0xFFF08A68)],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatChip(
            label: olderDone > 0 ? '近30天完成' : '已完成',
            value: formatCount(recentDone),
            colors: const [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatChip(
            label: '待点评',
            value: formatCount(pendingReview),
            colors: const [Color(0xFFF5C0D4), Color(0xFFF07A9F)],
          ),
        ),
      ],
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.label,
    required this.value,
    required this.colors,
  });

  final String label;
  final String value;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
          const SizedBox(height: 4),
          ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) => LinearGradient(
              colors: colors,
            ).createShader(bounds),
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title, required this.hint});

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
  var _sending = false;

  final _titleCtrl = TextEditingController();
  late Set<String> _selectedStudentIds;
  List<OnlineUser> _students = const [];
  var _loadingStudents = true;
  String? _studentLoadError;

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
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await TeacherHomeworkService.instance.loadAssignableWordSets();
      await _loadStudents();
      if (!mounted) return;
      setState(() {
        _sets = TeacherHomeworkService.instance.assignableWordSets();
      });
    });
  }

  Future<void> _loadStudents() async {
    setState(() {
      _loadingStudents = true;
      _studentLoadError = null;
    });
    try {
      final list = await UserDirectoryService.instance.fetchDirectory();
      final students = list.where((u) => u.isStudent).toList();
      students.sort((a, b) => a.displayName.compareTo(b.displayName));
      if (!mounted) return;
      setState(() {
        _students = students;
        _loadingStudents = false;
        _selectedStudentIds.removeWhere(
          (id) => !students.any((s) => s.id == id),
        );
        _modesByStudentId.removeWhere(
          (id, _) => !_selectedStudentIds.contains(id),
        );
        for (final id in _selectedStudentIds) {
          _modesByStudentId.putIfAbsent(
            id,
            () => Set<HomeworkMode>.from(_defaultModes),
          );
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _students = const [];
        _loadingStudents = false;
        _studentLoadError = e.toString();
      });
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

  void _toggleStudentMode(String studentId, HomeworkMode mode) {
    setState(() {
      final current = _modesByStudentId.putIfAbsent(
        studentId,
        () => Set<HomeworkMode>.from(_defaultModes),
      );
      if (current.contains(mode)) {
        if (current.length <= 1) return;
        current.remove(mode);
      } else {
        current.add(mode);
      }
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
      backgroundColor: Colors.transparent,
      builder: (ctx) => _WordSetPickerSheet(
        sets: _sets,
        selectedId: _wordSet?.id,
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
                                _sets.isEmpty ? '正在加载词集…' : '点此选择词集',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                '教材单元 / 我的词集（来自服务端）',
                                style: TextStyle(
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
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final student in _students)
                    FilterChip(
                      showCheckmark: false,
                      selected: _selectedStudentIds.contains(student.id),
                      label: Text(student.displayName),
                      avatar: ProfileAvatar(
                        avatarId: student.avatarId,
                        avatarUrl: student.avatarUrl,
                        size: 28,
                      ),
                      onSelected: (_) => _toggleStudent(student.id),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            const Text(
              '作业将仅发送给所选学生，他们会在「我的作业」中看到该任务。',
              style: TextStyle(color: AppTheme.muted, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 22),
            const _StepTitle(index: 3, title: '练习模式'),
            const SizedBox(height: 8),
            const Text(
              '默认对所有已选学生生效；也可在下方按人单独调整。未勾选的模式学生端不会显示。',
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
              const SizedBox(height: 12),
              for (final student in _students)
                if (_selectedStudentIds.contains(student.id)) ...[
                  CartoonCard(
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
                        const SizedBox(height: 10),
                        _HomeworkModeChipWrap(
                          selected: _modesByStudentId[student.id] ??
                              _defaultModes,
                          onToggle: (mode) =>
                              _toggleStudentMode(student.id, mode),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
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

class _WordSetPickerSheet extends StatelessWidget {
  const _WordSetPickerSheet({
    required this.sets,
    this.selectedId,
  });

  final List<DemoWordSet> sets;
  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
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
                    color: const Color(0xFFE6EAF5),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '选择词集',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
              const SizedBox(height: 4),
              const Text(
                '发词集即布置作业',
                style: TextStyle(color: AppTheme.muted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.separated(
                  itemCount: sets.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final set = sets[index];
                    final selected = set.id == selectedId;
                    return Material(
                      color: selected
                          ? const Color(0xFFFFEDE0)
                          : const Color(0xFFEAF2FF),
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => Navigator.pop(context, set),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      set.title,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${set.sourceLabel} · ${set.wordCount} 词',
                                      style: const TextStyle(
                                        color: AppTheme.muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (selected)
                                const Icon(
                                  Icons.check_rounded,
                                  color: Color(0xFFF07A9F),
                                ),
                            ],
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
                    _StudentProgressCard(student: student),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          ),
        );
      },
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
  const _StudentProgressCard({required this.student});

  final HomeworkStudentProgress student;

  @override
  Widget build(BuildContext context) {
    final done = student.completed;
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
                    if (student.accuracy != null)
                      '正确率 ${(student.accuracy! * 100).round()}%',
                    if (student.speakScore != null)
                      '跟读 ${student.speakScore!.round()}',
                    if (student.recordingCount > 0)
                      '录音 ${student.recordingCount}',
                    if (student.pendingReviewCount > 0)
                      '待评 ${student.pendingReviewCount}',
                    if (student.accuracy == null &&
                        student.speakScore == null &&
                        student.recordingCount == 0)
                      '尚未开始',
                  ].join(' · '),
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                  ),
                ),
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

class _StudentFilterResult {
  const _StudentFilterResult(this.student);
  final OnlineUser? student;
}

class _StudentFilterSheet extends StatefulWidget {
  const _StudentFilterSheet({
    required this.students,
    this.selectedId,
  });

  final List<OnlineUser> students;
  final String? selectedId;

  @override
  State<_StudentFilterSheet> createState() => _StudentFilterSheetState();
}

class _StudentFilterSheetState extends State<_StudentFilterSheet> {
  final _queryCtrl = TextEditingController();

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  List<OnlineUser> get _filtered {
    final q = _queryCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return widget.students;
    return [
      for (final s in widget.students)
        if (s.displayName.toLowerCase().contains(q)) s,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final filtered = _filtered;
    return Container(
      height: media.size.height * 0.68,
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
                      '按学生筛选',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(
                      context,
                      const _StudentFilterResult(null),
                    ),
                    child: const Text('不限学生'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                '只看布置给该学生的作业',
                style: TextStyle(color: AppTheme.muted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _queryCtrl,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: '搜索学生姓名',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _queryCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清除',
                          onPressed: () {
                            _queryCtrl.clear();
                            setState(() {});
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: widget.students.isEmpty
                    ? const Center(
                        child: Text(
                          '暂无学生',
                          style: TextStyle(color: AppTheme.muted),
                        ),
                      )
                    : filtered.isEmpty
                        ? const Center(
                            child: Text(
                              '没有匹配的学生',
                              style: TextStyle(color: AppTheme.muted),
                            ),
                          )
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final student = filtered[index];
                              final selected =
                                  student.id == widget.selectedId;
                              return Material(
                                color: selected
                                    ? const Color(0xFFEDE4DA)
                                    : const Color(0xFFEEEBE6),
                                borderRadius: BorderRadius.circular(16),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => Navigator.pop(
                                    context,
                                    _StudentFilterResult(student),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Row(
                                      children: [
                                        ProfileAvatar(
                                          avatarId: student.avatarId,
                                          avatarUrl: student.avatarUrl,
                                          size: 40,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            student.displayName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        if (selected)
                                          const Icon(
                                            Icons.check_rounded,
                                            color: AppTheme.primary,
                                          ),
                                      ],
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
