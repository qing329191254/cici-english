import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/favorite_words_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_toast.dart';
import 'word_pronounce_bar.dart';
import 'word_set_hub_page.dart';

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  final _service = FavoriteWordsService.instance;
  final _searchCtrl = TextEditingController();
  final _items = <FavoriteWord>[];
  final _expanded = <String>{};

  Timer? _debounce;
  var _loading = true;
  var _loadingMore = false;
  var _hasMore = false;
  var _offset = 0;
  var _total = 0;
  String _query = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
      _items.clear();
      _offset = 0;
      _hasMore = false;
    });
    try {
      final page = await _service.fetchPage(
        limit: 50,
        offset: 0,
        q: _query,
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _offset = page.items.length;
        _hasMore = page.hasMore;
        _total = page.total;
        _loading = false;
        if (_expanded.isEmpty && page.items.isNotEmpty) {
          final first = page.items.first;
          _expanded.add('${first.sourceType.name}::${first.sourceTitle}');
        }
      });
      // 同步星标缓存总数
      unawaited(_service.ensureLoaded(force: true));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is Exception ? e.toString().replaceFirst('Exception: ', '') : '加载失败';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await _service.fetchPage(
        limit: 50,
        offset: _offset,
        q: _query,
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _offset += page.items.length;
        _hasMore = page.hasMore;
        _total = page.total;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      AppToast.show(context, '加载更多失败');
    }
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      final next = value.trim();
      if (next == _query) return;
      _query = next;
      _reload();
    });
  }

  Future<void> _remove(FavoriteWord word) async {
    final err = await _service.remove(word.en);
    if (!mounted) return;
    if (err != null) {
      AppToast.show(context, err);
      return;
    }
    setState(() {
      _items.removeWhere((e) => e.wordKey == word.wordKey);
      if (_total > 0) _total -= 1;
    });
  }

  Future<void> _practiceGroup(FavoriteWordGroup group) async {
    if (group.wordCount == 0) {
      AppToast.show(context, '该组暂无收藏');
      return;
    }
    final set = group.toPracticeSet();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WordSetHubPage(
          wordSet: set,
          categoryTitle: '收藏词本',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = _service.groupItems(_items);

    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('收藏词本')),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                controller: _searchCtrl,
                onChanged: _onQueryChanged,
                decoration: InputDecoration(
                  hintText: '搜索英文 / 中文 / 来源',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _searchCtrl.clear();
                            _onQueryChanged('');
                            setState(() {});
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _loading ? '加载中…' : '共 $_total 词 · ${groups.length} 组',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(_error!, style: const TextStyle(color: AppTheme.muted)),
                                const SizedBox(height: 12),
                                FilledButton(
                                  onPressed: _reload,
                                  child: const Text('重试'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : groups.isEmpty
                          ? const Center(
                              child: Text(
                                '还没有收藏\n在学词卡片上点星标即可添加',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppTheme.muted,
                                  height: 1.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            )
                          : NotificationListener<ScrollNotification>(
                              onNotification: (n) {
                                if (n.metrics.pixels >=
                                    n.metrics.maxScrollExtent - 120) {
                                  _loadMore();
                                }
                                return false;
                              },
                              child: ListView.builder(
                                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                                itemCount: groups.length + (_hasMore ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (index >= groups.length) {
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 16),
                                      child: Center(
                                        child: _loadingMore
                                            ? const SizedBox(
                                                width: 22,
                                                height: 22,
                                                child: CircularProgressIndicator(strokeWidth: 2),
                                              )
                                            : const SizedBox.shrink(),
                                      ),
                                    );
                                  }
                                  final group = groups[index];
                                  final key =
                                      '${group.sourceType.name}::${group.sourceTitle}';
                                  final open = _expanded.contains(key);
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: CartoonCard(
                                      child: Column(
                                        children: [
                                          InkWell(
                                            onTap: () {
                                              setState(() {
                                                if (open) {
                                                  _expanded.remove(key);
                                                } else {
                                                  _expanded.add(key);
                                                }
                                              });
                                            },
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 42,
                                                  height: 42,
                                                  decoration: BoxDecoration(
                                                    borderRadius:
                                                        BorderRadius.circular(12),
                                                    gradient: LinearGradient(
                                                      colors: _groupColors(
                                                        group.sourceType,
                                                      ),
                                                    ),
                                                  ),
                                                  child: Icon(
                                                    _groupIcon(group.sourceType),
                                                    color: Colors.white,
                                                    size: 22,
                                                  ),
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        group.sourceTitle,
                                                        maxLines: 1,
                                                        overflow:
                                                            TextOverflow.ellipsis,
                                                        style: const TextStyle(
                                                          fontWeight: FontWeight.w800,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        '${group.wordCount} 词 · ${_sourceLabel(group.sourceType)}',
                                                        style: const TextStyle(
                                                          color: AppTheme.muted,
                                                          fontSize: 12,
                                                          fontWeight: FontWeight.w600,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                TextButton(
                                                  onPressed: () =>
                                                      _practiceGroup(group),
                                                  child: const Text('练习'),
                                                ),
                                                Icon(
                                                  open
                                                      ? Icons.expand_less_rounded
                                                      : Icons.expand_more_rounded,
                                                  color: AppTheme.muted,
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (open) ...[
                                            const SizedBox(height: 8),
                                            const Divider(height: 1),
                                            for (final word in group.words)
                                              _FavoriteWordTile(
                                                word: word,
                                                onRemove: () => _remove(word),
                                              ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
            ),
          ],
        ),
      ),
    );
  }

  List<Color> _groupColors(FavoriteSourceType type) => switch (type) {
        FavoriteSourceType.homework => const [Color(0xFFF0B060), Color(0xFFF08A68)],
        FavoriteSourceType.textbook => const [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
        FavoriteSourceType.mine => const [Color(0xFFC4A8F0), Color(0xFF9B7AE8)],
        FavoriteSourceType.other => const [Color(0xFFF5C0D4), Color(0xFFF07A9F)],
      };

  IconData _groupIcon(FavoriteSourceType type) => switch (type) {
        FavoriteSourceType.homework => Icons.assignment_rounded,
        FavoriteSourceType.textbook => Icons.menu_book_rounded,
        FavoriteSourceType.mine => Icons.bookmark_rounded,
        FavoriteSourceType.other => Icons.star_rounded,
      };

  String _sourceLabel(FavoriteSourceType type) => switch (type) {
        FavoriteSourceType.homework => '作业',
        FavoriteSourceType.textbook => '课本',
        FavoriteSourceType.mine => '我的词集',
        FavoriteSourceType.other => '其它',
      };
}

class _FavoriteWordTile extends StatelessWidget {
  const _FavoriteWordTile({
    required this.word,
    required this.onRemove,
  });

  final FavoriteWord word;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final text = word.en.trim();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  word.en,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                if (word.zh.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    word.zh,
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontSize: 13,
                    ),
                  ),
                ],
                if (text.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: EntryPronounceControl(
                      text: text,
                      compact: true,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: '取消收藏',
            onPressed: onRemove,
            icon: const Icon(
              Icons.star_rounded,
              color: Color(0xFFF0A85C),
            ),
          ),
        ],
      ),
    );
  }
}
