import 'package:flutter/material.dart';

import '../data/demo_word_sets.dart';
import '../theme/app_theme.dart';

/// 选词集底部弹层（AI 对话 / 游戏大厅 / 布置作业共用）。
/// 课本按书本归类，单元显示短标题，与「课本 / 词库」一致。
class WordSetPickerSheet extends StatefulWidget {
  const WordSetPickerSheet({
    super.key,
    required this.sets,
    this.selectedId,
    this.title = '选择词集',
    this.subtitle,
  });

  final List<DemoWordSet> sets;
  final String? selectedId;
  final String title;
  final String? subtitle;

  @override
  State<WordSetPickerSheet> createState() => _WordSetPickerSheetState();
}

class _WordSetPickerSheetState extends State<WordSetPickerSheet> {
  final _searchController = TextEditingController();
  var _keyword = '';

  /// 合集（书本）默认收起；仅展开用户点开的 / 含当前选中项的 / 搜索命中的。
  final Set<String> _expandedKeys = {};
  var _didInitExpand = false;

  static const _sourceOrder = [
    WordSetSource.homework,
    WordSetSource.textbook,
    WordSetSource.mine,
    WordSetSource.demo,
  ];

  @override
  void initState() {
    super.initState();
    _ensureSelectedExpanded();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _ensureSelectedExpanded() {
    if (_didInitExpand) return;
    _didInitExpand = true;
    final selectedId = widget.selectedId;
    if (selectedId == null || selectedId.isEmpty) return;
    for (final set in widget.sets) {
      if (set.id != selectedId) continue;
      if (set.source == WordSetSource.textbook) {
        _expandedKeys.add(_bookKey(set.bookId, set.bookTitle));
      } else if (set.source == WordSetSource.homework) {
        _expandedKeys.add(_homeworkKey);
      }
      break;
    }
  }

  static const _homeworkKey = 'homework';

  String _bookKey(int? bookId, String? bookTitle) {
    if (bookId != null) return 'book:$bookId';
    final title = (bookTitle ?? '').trim();
    if (title.isNotEmpty) return 'bookTitle:$title';
    return 'book:other';
  }

  String _sectionKey(_PickerSection section) {
    if (section.sectionKey != null) return section.sectionKey!;
    if (section.isBook) {
      final first = section.sets.isEmpty ? null : section.sets.first;
      return _bookKey(first?.bookId, section.title);
    }
    return 'flat:${section.title}';
  }

  List<_PickerSection> _homeworkSection(List<DemoWordSet> homework) {
    if (homework.isEmpty) return const [];
    return [
      _PickerSection(
        title: '老师作业',
        caption: '${homework.length} 个',
        sets: homework,
        useShortTitle: false,
        isBook: true,
        sectionKey: _homeworkKey,
      ),
    ];
  }

  bool _matches(DemoWordSet set, String q) {
    if (q.isEmpty) return true;
    final hay = [
      set.title,
      set.shortTitle,
      set.subtitle ?? '',
      set.bookTitle ?? '',
      set.unitTitle ?? '',
      set.sourceLabel,
    ].join(' ').toLowerCase();
    return hay.contains(q);
  }

  List<DemoWordSet> get _filtered {
    final q = _keyword.trim().toLowerCase();
    if (q.isEmpty) return widget.sets;
    return [for (final s in widget.sets) if (_matches(s, q)) s];
  }

  Map<WordSetSource, List<DemoWordSet>> _groupBySource(List<DemoWordSet> sets) {
    final groups = <WordSetSource, List<DemoWordSet>>{};
    for (final s in sets) {
      (groups[s.source] ??= []).add(s);
    }
    return groups;
  }

  /// 课本：按书本聚合；无 bookId 的单元单独归到「其他教材」。
  List<_PickerSection> _textbookSections(List<DemoWordSet> textbooks) {
    final books = groupTextbookBooks(textbooks);
    final orphan = [
      for (final s in textbooks)
        if (s.bookId == null) s,
    ];
    return [
      for (final book in books)
        _PickerSection(
          title: book.title,
          caption: '${book.unitCount} 个单元 · ${book.wordCount} 词',
          sets: book.units,
          useShortTitle: true,
          isBook: true,
        ),
      if (orphan.isNotEmpty)
        _PickerSection(
          title: '其他教材',
          caption: '${orphan.length} 个词集',
          sets: orphan,
          useShortTitle: false,
          isBook: true,
        ),
    ];
  }

  List<_PickerSection> _flatSection(String title, List<DemoWordSet> sets) {
    if (sets.isEmpty) return const [];
    return [
      _PickerSection(
        title: title,
        caption: null,
        sets: sets,
        useShortTitle: false,
        isBook: false,
      ),
    ];
  }

  bool _isExpanded(_PickerSection section, {required bool searching}) {
    if (!section.isBook) return true;
    if (searching) return true;
    return _expandedKeys.contains(_sectionKey(section));
  }

  void _toggleSection(_PickerSection section) {
    final key = _sectionKey(section);
    setState(() {
      if (_expandedKeys.contains(key)) {
        _expandedKeys.remove(key);
      } else {
        _expandedKeys.add(key);
      }
    });
  }

  List<Widget> _buildSections(
    List<_PickerSection> sections, {
    required bool searching,
  }) {
    final tiles = <Widget>[];
    for (final section in sections) {
      final expanded = _isExpanded(section, searching: searching);
      tiles.add(
        Padding(
          padding: EdgeInsets.only(
            top: tiles.isEmpty ? 4 : 10,
            bottom: 4,
          ),
          child: Material(
            color: section.isBook
                ? const Color(0xFFF7F9FF)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              onTap: section.isBook && !searching
                  ? () => _toggleSection(section)
                  : null,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: section.isBook ? 12 : 0,
                  vertical: section.isBook ? 12 : 2,
                ),
                child: Row(
                  children: [
                    if (section.isBook) ...[
                      Icon(
                        expanded
                            ? Icons.expand_more_rounded
                            : Icons.chevron_right_rounded,
                        size: 22,
                        color: AppTheme.primary,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        section.title,
                        style: TextStyle(
                          color: section.isBook
                              ? AppTheme.ink
                              : AppTheme.muted,
                          fontWeight:
                              section.isBook ? FontWeight.w800 : FontWeight.w700,
                          fontSize: section.isBook ? 14 : 13,
                        ),
                      ),
                    ),
                    if (section.caption != null)
                      Text(
                        section.caption!,
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      if (!expanded) continue;
      for (final set in section.sets) {
        final selected = set.id == widget.selectedId;
        tiles.add(
          ListTile(
            contentPadding: EdgeInsets.only(
              left: section.isBook ? 18 : 0,
              right: 0,
            ),
            selected: selected,
            selectedTileColor: const Color(0xFFEAF2FF),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            title: Text(
              section.useShortTitle ? set.shortTitle : set.title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              set.subtitle != null && set.subtitle!.trim().isNotEmpty
                  ? '${set.subtitle} · ${set.wordCount} 词'
                  : '${set.wordCount} 词',
            ),
            trailing: selected
                ? const Icon(
                    Icons.check_circle_rounded,
                    color: AppTheme.primary,
                  )
                : null,
            onTap: () => Navigator.pop(context, set),
          ),
        );
      }
    }
    return tiles;
  }

  @override
  Widget build(BuildContext context) {
    final searching = _keyword.trim().isNotEmpty;
    final visible = _filtered;
    final bySource = _groupBySource(visible);
    final bottom = MediaQuery.paddingOf(context).bottom;

    final children = <Widget>[];
    for (final src in _sourceOrder) {
      final list = bySource[src];
      if (list == null || list.isEmpty) continue;

      if (src == WordSetSource.homework) {
        children.addAll(
          _buildSections(
            _homeworkSection(list),
            searching: searching,
          ),
        );
      } else if (src == WordSetSource.textbook) {
        children.add(
          Padding(
            padding: EdgeInsets.only(top: children.isEmpty ? 4 : 12, bottom: 2),
            child: Text(
              list.first.sourceLabel,
              style: const TextStyle(
                color: AppTheme.muted,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        );
        children.addAll(
          _buildSections(
            _textbookSections(list),
            searching: searching,
          ),
        );
      } else {
        children.addAll(
          _buildSections(
            _flatSection(list.first.sourceLabel, list),
            searching: searching,
          ),
        );
      }
    }

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottom * 0.2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
            Text(
              widget.title,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            if (widget.subtitle != null &&
                widget.subtitle!.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                widget.subtitle!,
                style: const TextStyle(color: AppTheme.muted, fontSize: 12),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onChanged: (value) => setState(() => _keyword = value),
              decoration: InputDecoration(
                hintText: '搜索书名或单元',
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
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.55,
              ),
              child: visible.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text(
                          '没有符合条件的词集',
                          style: TextStyle(
                            color: AppTheme.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: children,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PickerSection {
  const _PickerSection({
    required this.title,
    required this.caption,
    required this.sets,
    required this.useShortTitle,
    required this.isBook,
    this.sectionKey,
  });

  final String title;
  final String? caption;
  final List<DemoWordSet> sets;
  final bool useShortTitle;
  final bool isBook;
  final String? sectionKey;
}
