import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 分页列表：本地全量切片，或服务端 [onLoadMore] 追加。
class PagedListView<T> extends StatefulWidget {
  const PagedListView({
    super.key,
    required this.items,
    required this.itemBuilder,
    this.pageSize = 20,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 24),
    this.separatorHeight = 10,
    this.emptyLabel = '暂无数据',
    this.empty,
    this.header,
    this.simulateNetworkDelay = const Duration(milliseconds: 280),
    this.hasMore,
    this.onLoadMore,
  });

  final List<T> items;
  final Widget Function(BuildContext context, T item, int index) itemBuilder;
  final int pageSize;
  final EdgeInsetsGeometry padding;
  final double separatorHeight;
  final String emptyLabel;
  final Widget? empty;
  final Widget? header;

  /// 仅本地分页时模拟延迟；服务端分页请传 [Duration.zero] 或依赖 [onLoadMore]。
  final Duration simulateNetworkDelay;

  /// 服务端分页：是否还有下一页。为 null 时走本地切片。
  final bool? hasMore;

  /// 服务端分页：滑到底时调用；完成后由父组件追加 [items]。
  final Future<void> Function()? onLoadMore;

  bool get _serverMode => onLoadMore != null;

  @override
  State<PagedListView<T>> createState() => _PagedListViewState<T>();
}

class _PagedListViewState<T> extends State<PagedListView<T>> {
  late int _visibleCount;
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _visibleCount = _initialVisible(widget.items.length);
  }

  @override
  void didUpdateWidget(covariant PagedListView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget._serverMode) {
      // 列表被重置（变短）时清掉加载中；追加时留给 _loadMore 的 finally。
      if (widget.items.length < oldWidget.items.length) {
        _loadingMore = false;
      }
      return;
    }
    if (oldWidget.items.length != widget.items.length ||
        oldWidget.pageSize != widget.pageSize) {
      _visibleCount = _initialVisible(widget.items.length);
      _loadingMore = false;
    }
  }

  int _initialVisible(int total) {
    if (total <= 0) return 0;
    return total < widget.pageSize ? total : widget.pageSize;
  }

  bool get _hasMore {
    if (widget._serverMode) {
      return widget.hasMore ?? false;
    }
    return _visibleCount < widget.items.length;
  }

  int get _shownCount {
    if (widget._serverMode) return widget.items.length;
    return _visibleCount;
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      if (widget._serverMode) {
        await widget.onLoadMore!();
      } else {
        if (widget.simulateNetworkDelay > Duration.zero) {
          await Future<void>.delayed(widget.simulateNetworkDelay);
        }
        if (!mounted) return;
        setState(() {
          _visibleCount =
              (_visibleCount + widget.pageSize).clamp(0, widget.items.length);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loadingMore = false);
      }
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.extentAfter < 240) {
      _loadMore();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.header != null) widget.header!,
          Expanded(
            child: widget.empty ??
                Center(
                  child: Text(
                    widget.emptyLabel,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppTheme.muted, height: 1.5),
                  ),
                ),
          ),
        ],
      );
    }

    final shown = _shownCount;
    final showFooter = _hasMore || _loadingMore;
    final itemCount =
        shown + (showFooter ? 1 : 0) + (widget.header != null ? 1 : 0);
    final headerOffset = widget.header != null ? 1 : 0;

    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: ListView.separated(
        padding: widget.padding,
        itemCount: itemCount,
        separatorBuilder: (_, index) {
          if (widget.header != null && index == 0) {
            return const SizedBox(height: 12);
          }
          return SizedBox(height: widget.separatorHeight);
        },
        itemBuilder: (context, index) {
          if (widget.header != null && index == 0) {
            return widget.header!;
          }
          final dataIndex = index - headerOffset;
          if (dataIndex >= shown) {
            return _LoadMoreFooter(loading: _loadingMore, hasMore: _hasMore);
          }
          return widget.itemBuilder(context, items[dataIndex], dataIndex);
        },
      ),
    );
  }
}

class _LoadMoreFooter extends StatelessWidget {
  const _LoadMoreFooter({required this.loading, required this.hasMore});

  final bool loading;
  final bool hasMore;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: loading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: AppTheme.primary,
                ),
              )
            : Text(
                hasMore ? '上拉加载更多' : '没有更多了',
                style: const TextStyle(color: AppTheme.muted, fontSize: 12),
              ),
      ),
    );
  }
}
