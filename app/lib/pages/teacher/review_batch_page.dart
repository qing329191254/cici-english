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
  late _ItemFilter _filter;
  /// 默认不展示「作业未完成」学生的零散待评
  var _includeIncomplete = false;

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
  }

  TeacherReviewStatus? get _status => switch (_filter) {
        _ItemFilter.pending => TeacherReviewStatus.pending,
        _ItemFilter.done => TeacherReviewStatus.done,
        _ItemFilter.all => null,
      };

  Future<void> _openStudent(TeacherReviewStudentGroup group) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _StudentReviewsPage(group: group),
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

        return CartoonBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(title: Text(batch.title)),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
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
                      onTap: () =>
                          setState(() => _filter = _ItemFilter.pending),
                    ),
                    _FilterChip(
                      label: '已点评 ${formatCount(batch.doneCount)}',
                      selected: _filter == _ItemFilter.done,
                      onTap: () => setState(() => _filter = _ItemFilter.done),
                    ),
                    _FilterChip(
                      label: '全部',
                      selected: _filter == _ItemFilter.all,
                      onTap: () => setState(() => _filter = _ItemFilter.all),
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
                        : (v) => setState(() => _includeIncomplete = v),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  _filter == _ItemFilter.pending
                      ? '按学生聚合'
                      : '录音列表',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 8),
                if (groups.isEmpty)
                  CartoonCard(
                    padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
                    child: Text(
                      hiddenIncomplete
                          ? '暂无已完成学生的待评\n可打开上方「含进行中的零散录音」'
                          : (_filter == _ItemFilter.pending
                              ? '本批没有待点评录音'
                              : '本筛选下暂无录音'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppTheme.muted,
                        height: 1.4,
                      ),
                    ),
                  )
                else if (_filter == _ItemFilter.pending)
                  for (final group in groups) ...[
                    _StudentGroupTile(
                      group: group,
                      onTap: () => _openStudent(group),
                    ),
                    const SizedBox(height: 10),
                  ]
                else
                  for (final group in groups) ...[
                    for (final item in group.items) ...[
                      _ReviewTile(
                        item: item,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                TeacherReviewDetailPage(reviewId: item.id),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StudentReviewsPage extends StatelessWidget {
  const _StudentReviewsPage({required this.group});

  final TeacherReviewStudentGroup group;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TeacherReviewService.instance,
      builder: (context, _) {
        final items = TeacherReviewService.instance.itemsInBatch(
          group.batchId,
          studentId: group.studentId,
          status: TeacherReviewStatus.pending,
          includeIncompleteHomework: true,
        );
        // 若待评已清空，展示该生本批全部录音
        final list = items.isNotEmpty
            ? items
            : TeacherReviewService.instance.itemsInBatch(
                group.batchId,
                studentId: group.studentId,
                includeIncompleteHomework: true,
              );
        final latest = list.isNotEmpty ? list.first : group.items.first;

        return CartoonBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(title: Text('${latest.studentName} 的录音')),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                CartoonCard(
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
                const SizedBox(height: 14),
                for (final item in list) ...[
                  _ReviewTile(
                    item: item,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            TeacherReviewDetailPage(reviewId: item.id),
                      ),
                    ),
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
      color: selected ? AppTheme.primary : Colors.white,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? AppTheme.primary : const Color(0xFFE6EAF5),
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
