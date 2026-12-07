import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/teacher_review.dart';
import '../../services/teacher_review_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/count_format.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/profile_avatar.dart';
import 'review_batch_page.dart';

enum TeacherReviewListKind { todo, history }

class TeacherReviewPage extends StatefulWidget {
  const TeacherReviewPage({super.key});

  @override
  State<TeacherReviewPage> createState() => _TeacherReviewPageState();
}

class _TeacherReviewPageState extends State<TeacherReviewPage> {
  static const _preview = TeacherReviewService.homePreviewCount;
  var _tab = TeacherReviewListKind.todo;

  @override
  void initState() {
    super.initState();
    TeacherReviewService.instance.ensureLoaded(force: true);
  }

  Future<void> _refresh({bool showError = true}) async {
    await TeacherReviewService.instance.refresh();
    final err = TeacherReviewService.instance.loadError;
    if (err != null && showError && mounted) {
      AppToast.show(context, err);
    }
  }

  Future<void> _openBatch(TeacherReviewBatch batch) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TeacherReviewBatchPage(batchId: batch.id),
      ),
    );
    if (!mounted) return;
    await _refresh(showError: false);
  }

  Future<void> _openList(TeacherReviewListKind kind) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TeacherReviewListPage(kind: kind),
      ),
    );
    if (!mounted) return;
    await _refresh(showError: false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TeacherReviewService.instance,
      builder: (context, _) {
        final service = TeacherReviewService.instance;
        if (service.isLoading && service.items.isEmpty) {
          return const CartoonBackground(
            child: SafeArea(
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }

        final todoBatches = service.batches(onlyPending: true);
        final historyMeta = service.historyPage(
          recentLimit: 0,
          olderLimit: 0,
        );
        final historyPage = service.historyPage(
          recentLimit: _preview,
          olderLimit: 0,
        );
        final isTodo = _tab == TeacherReviewListKind.todo;
        final previewBatches = isTodo
            ? todoBatches.take(_preview).toList()
            : historyPage.items.take(_preview).toList();
        final truncated = isTodo
            ? todoBatches.length > _preview
            : (historyMeta.total > _preview || historyMeta.olderTotal > 0);

        return CartoonBackground(
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PageLogoHeader('Review'),
                if (service.loadError != null && service.items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            service.loadError!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade700,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => _refresh(),
                          child: const Text('重试'),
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
                          pendingRecordings: service.pendingCount,
                          pendingBatches: todoBatches.length,
                          recentHistory: historyMeta.recentTotal,
                          olderHistory: historyMeta.olderTotal,
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: _TabChip(
                                label:
                                    '待办 ${formatCount(todoBatches.length)}',
                                selected: isTodo,
                                onTap: () => setState(
                                  () => _tab = TeacherReviewListKind.todo,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _TabChip(
                                label:
                                    '历史 ${formatCount(historyMeta.total)}',
                                selected: !isTodo,
                                onTap: () => setState(
                                  () => _tab = TeacherReviewListKind.history,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _SectionLabel(
                          title: isTodo ? '待办批次' : '历史批次',
                          hint: isTodo
                              ? '有待听 · ${formatCount(todoBatches.length)}'
                              : (historyMeta.olderTotal == 0
                                  ? '近30天 ${formatCount(historyMeta.recentTotal)}'
                                  : '近30天 ${formatCount(historyMeta.recentTotal)} · 更早 ${formatCount(historyMeta.olderTotal)}'),
                        ),
                        const SizedBox(height: 8),
                        if (isTodo) ...[
                          if (todoBatches.isEmpty)
                            const _EmptyState(forHistory: false)
                          else
                            for (final batch in previewBatches) ...[
                              _BatchCard(
                                batch: batch,
                                onTap: () => _openBatch(batch),
                              ),
                              const SizedBox(height: 10),
                            ],
                        ] else ...[
                          if (historyMeta.total == 0)
                            const _EmptyState(forHistory: true)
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
                              _BatchCard(
                                batch: batch,
                                onTap: () => _openBatch(batch),
                              ),
                              const SizedBox(height: 10),
                            ],
                        ],
                        // 3 条预览后接大按钮，多数机型首屏可见。
                        if (isTodo
                            ? todoBatches.isNotEmpty || truncated
                            : historyMeta.total > 0 ||
                                historyMeta.olderTotal > 0 ||
                                truncated)
                          _OpenAllButton(
                            label: isTodo
                                ? (truncated ? '查看更多待办' : '查看全部待办')
                                : (truncated ? '查看更多历史' : '查看全部历史'),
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

/// 待办 / 历史完整批次列表。
class TeacherReviewListPage extends StatefulWidget {
  const TeacherReviewListPage({super.key, required this.kind});

  final TeacherReviewListKind kind;

  @override
  State<TeacherReviewListPage> createState() => _TeacherReviewListPageState();
}

class _TeacherReviewListPageState extends State<TeacherReviewListPage> {
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  Timer? _searchDebounce;
  var _keyword = '';
  var _refreshing = false;
  var _todoLimit = TeacherReviewService.historyPageSize;
  var _recentLimit = TeacherReviewService.historyPageSize;
  var _olderLimit = 0;

  bool get _isTodo => widget.kind == TeacherReviewListKind.todo;

  @override
  void initState() {
    super.initState();
    _refreshing = true;
    _scrollCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await TeacherReviewService.instance.ensureLoaded(force: true);
      if (!mounted) return;
      setState(() => _refreshing = false);
      _scheduleFillViewport();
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

  void _resetPaging() {
    _todoLimit = TeacherReviewService.historyPageSize;
    _recentLimit = TeacherReviewService.historyPageSize;
    _olderLimit = 0;
  }

  void _onSearchChanged(String value) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() {
        _keyword = value.trim();
        _resetPaging();
      });
      _scheduleFillViewport();
    });
  }

  bool _loadMoreIfNeeded() {
    final service = TeacherReviewService.instance;
    var grew = false;
    if (_isTodo) {
      final all = service.batches(onlyPending: true, keyword: _keyword);
      if (_todoLimit < all.length) {
        setState(() {
          _todoLimit =
              (_todoLimit + TeacherReviewService.historyPageSize)
                  .clamp(0, all.length);
        });
        grew = true;
      }
    } else {
      final page = service.historyPage(
        keyword: _keyword,
        recentLimit: _recentLimit,
        olderLimit: _olderLimit,
      );
      if (page.hasMoreRecent) {
        setState(() {
          _recentLimit += TeacherReviewService.historyPageSize;
        });
        grew = true;
      } else if (page.hasMoreOlder) {
        setState(() {
          _olderLimit += TeacherReviewService.historyPageSize;
        });
        grew = true;
      }
    }
    if (grew) _scheduleFillViewport();
    return grew;
  }

  Future<void> _pullRefresh() async {
    await TeacherReviewService.instance.refresh();
    final err = TeacherReviewService.instance.loadError;
    if (err != null && mounted) AppToast.show(context, err);
    if (!mounted) return;
    setState(_resetPaging);
    _scheduleFillViewport();
  }

  Future<void> _openBatch(TeacherReviewBatch batch) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TeacherReviewBatchPage(batchId: batch.id),
      ),
    );
    if (!mounted) return;
    await TeacherReviewService.instance.refresh();
  }

  String get _title => _isTodo ? '全部待办' : '历史批次';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TeacherReviewService.instance,
      builder: (context, _) {
        final service = TeacherReviewService.instance;
        final todoAll =
            service.batches(onlyPending: true, keyword: _keyword);
        final historyPage = service.historyPage(
          keyword: _keyword,
          recentLimit: _recentLimit,
          olderLimit: _olderLimit,
        );
        final items = _isTodo
            ? todoAll.take(_todoLimit).toList()
            : historyPage.items;
        final hasMore = _isTodo
            ? _todoLimit < todoAll.length
            : historyPage.hasMore;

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
                      hintText: '搜索作业批次 / 学生',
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
                  Text(
                    _isTodo
                        ? '待办 ${formatCount(todoAll.length)} 批 · 已加载 ${formatCount(items.length)}'
                        : (historyPage.olderTotal == 0
                            ? '近30天 ${formatCount(historyPage.recentTotal)} · 已加载 ${formatCount(items.length)}'
                            : '近30天 ${formatCount(historyPage.recentTotal)} · 更早 ${formatCount(historyPage.olderTotal)} · 已加载 ${formatCount(items.length)}'),
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (items.isEmpty && !hasMore)
                    _EmptyState(forHistory: !_isTodo)
                  else if (items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text(
                        '近 30 天暂无批次，上滑加载更早记录',
                        style: TextStyle(
                          color: AppTheme.muted,
                          fontSize: 13,
                        ),
                      ),
                    )
                  else ...[
                    for (var i = 0; i < items.length; i++) ...[
                      if (!_isTodo &&
                          historyPage.olderShown > 0 &&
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
                        batch: items[i],
                        onTap: () => _openBatch(items[i]),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                  if (hasMore) ...[
                    const SizedBox(height: 8),
                    Center(
                      child: Text(
                        _isTodo || historyPage.hasMoreRecent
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
                : '先选批次再点评；点「更多」可搜索与加载全部',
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
                ? '可点「更多」查看更早批次'
                : '学生提交跟读后，对应作业批次会出现在待办',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.muted, height: 1.4),
          ),
        ],
      ),
    );
  }
}
