import 'package:flutter/material.dart';

import '../data/demo_word_sets.dart';
import '../theme/app_theme.dart';

/// 选词集底部弹层（AI 对话 / 游戏大厅共用），支持按名称搜索。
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

  static const _sourceOrder = [
    WordSetSource.homework,
    WordSetSource.textbook,
    WordSetSource.mine,
    WordSetSource.demo,
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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

  Map<WordSetSource, List<DemoWordSet>> _group(List<DemoWordSet> sets) {
    final groups = <WordSetSource, List<DemoWordSet>>{};
    for (final s in sets) {
      (groups[s.source] ??= []).add(s);
    }
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final visible = _filtered;
    final groups = _group(visible);
    final bottom = MediaQuery.paddingOf(context).bottom;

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
            if (widget.subtitle != null && widget.subtitle!.trim().isNotEmpty) ...[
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
                hintText: '搜索词集名称',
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
                maxHeight: MediaQuery.sizeOf(context).height * 0.5,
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
                      children: [
                        for (final src in _sourceOrder) ...[
                          if (groups[src] != null) ...[
                            Padding(
                              padding: const EdgeInsets.only(top: 8, bottom: 6),
                              child: Text(
                                groups[src]!.first.sourceLabel,
                                style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            for (final set in groups[src]!) ...[
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                selected: set.id == widget.selectedId,
                                selectedTileColor: const Color(0xFFEAF2FF),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                title: Text(
                                  set.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text('${set.wordCount} 词'),
                                trailing: set.id == widget.selectedId
                                    ? const Icon(
                                        Icons.check_circle_rounded,
                                        color: AppTheme.primary,
                                      )
                                    : null,
                                onTap: () => Navigator.pop(context, set),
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
  }
}
