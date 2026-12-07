import 'package:flutter/material.dart';

import '../../models/teacher_review.dart';
import '../../services/teacher_review_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/count_format.dart';
import '../../widgets/profile_avatar.dart';
import 'review_batch_page.dart';

enum _BatchTab { todo, history }

class TeacherReviewPage extends StatefulWidget {
  const TeacherReviewPage({super.key});

  @override
  State<TeacherReviewPage> createState() => _TeacherReviewPageState();
}

class _TeacherReviewPageState extends State<TeacherReviewPage> {
  final _searchController = TextEditingController();
  String _keyword = '';
  _BatchTab _tab = _BatchTab.todo;

  /// 近 30 天内已展示条数
  var _recentLimit = TeacherReviewService.historyPageSize;

  /// 已加载的「更早」条数（30 天以外）
  var _olderLimit = 0;

  @override
  void initState() {
    super.initState();
    TeacherReviewService.instance.ensureLoaded(force: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _resetHistoryPaging() {
    _recentLimit = TeacherReviewService.historyPageSize;
    _olderLimit = 0;
  }

  void _loadMoreHistory(TeacherReviewHistoryPage page) {
    setState(() {
      if (page.hasMoreRecent) {
        _recentLimit += TeacherReviewService.historyPageSize;
      } else if (page.hasMoreOlder) {
        _olderLimit += TeacherReviewService.historyPageSize;
      }
    });
  }

  Future<void> _openBatch(TeacherReviewBatch batch) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TeacherReviewBatchPage(batchId: batch.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TeacherReviewService.instance,
      builder: (context, _) {
        final service = TeacherReviewService.instance;
        final todoBatches = service.batches(
          onlyPending: true,
          keyword: _keyword,
        );
        final historyPage = service.historyPage(
          keyword: _keyword,
          recentLimit: _recentLimit,
          olderLimit: _olderLimit,
        );
        final batches =
            _tab == _BatchTab.todo ? todoBatches : historyPage.items;

        return CartoonBackground(
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PageLogoHeader('Review'),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    children: [
                      _SummaryCard(
                        pendingRecordings: service.pendingCount,
                        pendingBatches: todoBatches.length,
                        recentHistory: historyPage.recentTotal,
                        olderHistory: historyPage.olderTotal,
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _searchController,
                        onChanged: (value) => setState(() {
                          _keyword = value;
                          _resetHistoryPaging();
                        }),
                        decoration: InputDecoration(
                          hintText: '搜索作业批次',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _keyword.isEmpty
                              ? null
                              : IconButton(
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() {
                                      _keyword = '';
                                      _resetHistoryPaging();
                                    });
                                  },
                                  icon: const Icon(Icons.close_rounded),
                                ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _TabChip(
                              label: '待办 ${formatCount(todoBatches.length)}',
                              selected: _tab == _BatchTab.todo,
                              onTap: () =>
                                  setState(() => _tab = _BatchTab.todo),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _TabChip(
                              label: '历史 ${formatCount(historyPage.total)}',
                              selected: _tab == _BatchTab.history,
                              onTap: () => setState(() {
                                _tab = _BatchTab.history;
                                _resetHistoryPaging();
                              }),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (_tab == _BatchTab.todo) ...[
                        const Text(
                          '有待听录音的作业批次',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (batches.isEmpty)
                          const _EmptyState(forHistory: false)
                        else
                          for (final batch in batches) ...[
                            _BatchCard(
                              batch: batch,
                              onTap: () => _openBatch(batch),
                            ),
                            const SizedBox(height: 10),
                          ],
                      ] else ...[
                        Row(
                          children: [
                            const Text(
                              '近 30 天历史',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                historyPage.olderTotal == 0
                                    ? '共 ${formatCount(historyPage.total)} 批'
                                    : '近30天 ${formatCount(historyPage.recentTotal)} · 更早 ${formatCount(historyPage.olderTotal)}',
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
                        ),
                        const SizedBox(height: 8),
                        if (batches.isEmpty && !historyPage.hasOlder)
                          const _EmptyState(forHistory: true)
                        else ...[
                          if (batches.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(bottom: 12),
                              child: Text(
                                '近 30 天暂无批次，可加载更早记录',
                                style: TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          for (var i = 0; i < batches.length; i++) ...[
                            if (historyPage.olderShown > 0 &&
                                i == historyPage.recentShown) ...[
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
                            _BatchCard(
                              batch: batches[i],
                              onTap: () => _openBatch(batches[i]),
                            ),
                            const SizedBox(height: 10),
                          ],
                          if (historyPage.hasMore) ...[
                            const SizedBox(height: 4),
                            _LoadMoreButton(
                              label: historyPage.hasMoreRecent
                                  ? '加载更多'
                                  : '加载更早 · 剩余 ${formatCount(historyPage.remainingOlder)}',
                              onTap: () => _loadMoreHistory(historyPage),
                            ),
                          ] else if (historyPage.total > 0) ...[
                            const SizedBox(height: 8),
                            const Center(
                              child: Text(
                                '已显示全部历史批次',
                                style: TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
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

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.pendingRecordings,
    required this.pendingBatches,
    required this.recentHistory,
    required this.olderHistory,
  });

  final int pendingRecordings;
  final int pendingBatches;
  final int recentHistory;
  final int olderHistory;

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '按作业批次点评',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
          ),
          const SizedBox(height: 4),
          Text(
            pendingRecordings == 0
                ? '当前没有待听录音；历史默认只看近 30 天'
                : '先选批次再点评；历史默认近 30 天，更早按需加载',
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
                  value: formatCount(pendingBatches),
                  label: '待办批次',
                  color: const Color(0xFFF07A9F),
                  bg: const Color(0xFFFFE8F2),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MiniStat(
                  value: formatCount(pendingRecordings),
                  label: '待听录音',
                  color: const Color(0xFFF0A85C),
                  bg: const Color(0xFFFFEDE0),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MiniStat(
                  value: formatCount(recentHistory),
                  label: olderHistory > 0 ? '近30天' : '历史批次',
                  color: const Color(0xFF4EBEB2),
                  bg: const Color(0xFFE8F8F0),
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
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color.withValues(alpha: 0.85),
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
      color: selected ? AppTheme.primary : Colors.white,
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
              color: selected ? AppTheme.primary : const Color(0xFFE6EAF5),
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

class _LoadMoreButton extends StatelessWidget {
  const _LoadMoreButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(46),
        foregroundColor: AppTheme.primary,
        side: const BorderSide(color: Color(0xFFE6EAF5)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Text(label),
    );
  }
}

class _BatchCard extends StatelessWidget {
  const _BatchCard({required this.batch, required this.onTap});

  final TeacherReviewBatch batch;
  final VoidCallback onTap;

  String get _timeLabel {
    final diff = DateTime.now().difference(batch.latestSubmittedAt);
    if (diff.inMinutes < 60) return '最近 ${diff.inMinutes.clamp(1, 59)} 分钟前提交';
    if (diff.inHours < 24) return '最近 ${diff.inHours} 小时前提交';
    if (diff.inDays == 1) return '最近昨天有提交';
    return '最近 ${diff.inDays} 天前提交';
  }

  @override
  Widget build(BuildContext context) {
    final pending = batch.hasPending;
    return CartoonCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    colors: pending
                        ? const [Color(0xFFF5C0D4), Color(0xFFF07A9F)]
                        : const [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
                  ),
                ),
                child: Icon(
                  pending
                      ? Icons.mark_email_unread_rounded
                      : Icons.inventory_2_rounded,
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
                      _timeLabel,
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                      ),
                    ),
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
              value: batch.progress,
              minHeight: 6,
              backgroundColor: const Color(0xFFEAF2FF),
              color: pending
                  ? const Color(0xFFF07A9F)
                  : const Color(0xFF4EBEB2),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _CountTag(
                text: pending ? '待评 ${batch.pendingCount}' : '已完成',
                fg: pending
                    ? const Color(0xFFF07A9F)
                    : const Color(0xFF4EBEB2),
                bg: pending
                    ? const Color(0xFFFFE8F2)
                    : const Color(0xFFE8F8F0),
              ),
              if (pending && batch.pendingFromIncomplete > 0) ...[
                const SizedBox(width: 8),
                _CountTag(
                  text: '含进行中 ${batch.pendingFromIncomplete}',
                  fg: const Color(0xFFF0A85C),
                  bg: const Color(0xFFFFEDE0),
                ),
              ] else ...[
                const SizedBox(width: 8),
                _CountTag(
                  text: '共 ${batch.totalCount} 条',
                  fg: AppTheme.muted,
                  bg: const Color(0xFFF3F5FA),
                ),
              ],
              const Spacer(),
              SizedBox(
                height: 28,
                width: 28.0 +
                    (batch.studentPreview.length - 1).clamp(0, 3) * 18,
                child: Stack(
                  children: [
                    for (var i = 0; i < batch.studentPreview.length; i++)
                      Positioned(
                        left: i * 18.0,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                          child: ProfileAvatar(
                            avatarId: batch.studentPreview[i].avatarId,
                            avatarUrl: batch.studentPreview[i].avatarUrl,
                            size: 26,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CountTag extends StatelessWidget {
  const _CountTag({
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
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.forHistory});

  final bool forHistory;

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 36),
      child: Column(
        children: [
          Icon(
            forHistory
                ? Icons.inventory_2_outlined
                : Icons.rate_review_rounded,
            size: 42,
            color: AppTheme.muted,
          ),
          const SizedBox(height: 12),
          Text(
            forHistory ? '近 30 天暂无历史' : '暂无待办批次',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 6),
          Text(
            forHistory
                ? '更早的批次可点下方「加载更早记录」查看'
                : '学生提交跟读后，对应作业批次会出现在待办',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.muted, height: 1.4),
          ),
        ],
      ),
    );
  }
}
