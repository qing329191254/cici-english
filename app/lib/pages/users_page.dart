import 'dart:async';

import 'package:flutter/material.dart';

import '../models/online_user.dart';
import '../models/user_session.dart';
import '../services/user_directory_service.dart';
import '../theme/app_theme.dart';
import '../widgets/profile_avatar.dart';
import 'teacher/teacher_homework_page.dart';
import '../widgets/app_toast.dart';

/// 教师端「用户」：全员头像与在线状态，支持勾人（布置作业用）
///
/// 性能约定：
/// - 网格用 [GridView.builder] 按需构建可视区
/// - 筛选结果缓存，勾选不重算过滤
/// - 搜索 200ms 防抖，避免每个按键全表排序
class UsersPage extends StatefulWidget {
  const UsersPage({super.key});

  @override
  State<UsersPage> createState() => _UsersPageState();
}

enum _StatusFilter { all, idle, studying, gaming, offline }

class _UsersPageState extends State<UsersPage> {
  final _searchCtrl = TextEditingController();
  final Set<String> _selectedIds = {};

  List<OnlineUser> _directory = const [];
  Map<String, OnlineUser> _byId = const {};
  Map<OnlineUserStatus, int> _statusCounts = {
    for (final s in OnlineUserStatus.values) s: 0,
  };
  int _onlineCount = 0;
  var _loading = true;
  String? _loadError;

  _StatusFilter _filter = _StatusFilter.all;
  String _query = '';
  List<OnlineUser> _visible = const [];
  Timer? _searchDebounce;

  static const _filterChips = <(String, _StatusFilter)>[
    ('全部', _StatusFilter.all),
    ('空闲', _StatusFilter.idle),
    ('学习中', _StatusFilter.studying),
    ('游戏中', _StatusFilter.gaming),
    ('离线', _StatusFilter.offline),
  ];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final list = await UserDirectoryService.instance.fetchDirectory();
      if (!mounted) return;
      setState(() {
        _directory = list;
        _byId = {for (final u in _directory) u.id: u};
        _statusCounts = _computeStatusCounts(_directory);
        _onlineCount = _statusCounts[OnlineUserStatus.idle]! +
            _statusCounts[OnlineUserStatus.studying]! +
            _statusCounts[OnlineUserStatus.gaming]!;
        _visible = _computeVisible(_directory, _filter, _query);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = e is Exception ? e.toString().replaceFirst('Exception: ', '') : '加载失败';
      });
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  static Map<OnlineUserStatus, int> _computeStatusCounts(
    List<OnlineUser> users,
  ) {
    final map = <OnlineUserStatus, int>{
      for (final s in OnlineUserStatus.values) s: 0,
    };
    for (final u in users) {
      map[u.status] = map[u.status]! + 1;
    }
    return map;
  }

  static List<OnlineUser> _computeVisible(
    List<OnlineUser> source,
    _StatusFilter filter,
    String query,
  ) {
    final q = query.trim().toLowerCase();
    final list = source.where((u) {
      final matchFilter = switch (filter) {
        _StatusFilter.all => true,
        _StatusFilter.idle => u.status == OnlineUserStatus.idle,
        _StatusFilter.studying => u.status == OnlineUserStatus.studying,
        _StatusFilter.gaming => u.status == OnlineUserStatus.gaming,
        _StatusFilter.offline => u.status == OnlineUserStatus.offline,
      };
      if (!matchFilter) return false;
      if (q.isEmpty) return true;
      return u.displayName.toLowerCase().contains(q) ||
          u.id.toLowerCase().contains(q);
    }).toList(growable: false)
      ..sort((a, b) {
        final byStatus = a.status.sortRank.compareTo(b.status.sortRank);
        if (byStatus != 0) return byStatus;
        if (a.isStudent != b.isStudent) return a.isStudent ? -1 : 1;
        return a.displayName.compareTo(b.displayName);
      });
    return list;
  }

  void _applyFilter(_StatusFilter next) {
    if (next == _filter) return;
    setState(() {
      _filter = next;
      _visible = _computeVisible(_directory, _filter, _query);
    });
  }

  void _onSearchChanged(String raw) {
    _searchDebounce?.cancel();
    // 清空立刻生效，输入防抖
    if (raw.trim().isEmpty) {
      setState(() {
        _query = '';
        _visible = _computeVisible(_directory, _filter, _query);
      });
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      setState(() {
        _query = raw;
        _visible = _computeVisible(_directory, _filter, _query);
      });
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchCtrl.clear();
    setState(() {
      _query = '';
      _visible = _computeVisible(_directory, _filter, _query);
    });
  }

  void _toggle(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _selectVisibleStudents() {
    setState(() {
      for (final u in _visible) {
        if (u.isStudent) _selectedIds.add(u.id);
      }
    });
  }

  void _clearSelection() => setState(() => _selectedIds.clear());

  Future<void> _onAssignHomework() async {
    final studentIds = <String>{
      for (final id in _selectedIds)
        if (_byId[id]?.isStudent == true) id,
    };
    if (studentIds.isEmpty) {
      AppToast.show(context, '请至少勾选一名学生');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AssignHomeworkPage(initialSelectedIds: studentIds),
      ),
    );
  }

  Color? _chipColor(_StatusFilter filter) => switch (filter) {
        _StatusFilter.all => null,
        _StatusFilter.idle => OnlineUserStatus.idle.accentColor,
        _StatusFilter.studying => OnlineUserStatus.studying.accentColor,
        _StatusFilter.gaming => OnlineUserStatus.gaming.accentColor,
        _StatusFilter.offline => OnlineUserStatus.offline.accentColor,
      };

  @override
  Widget build(BuildContext context) {
    final hasSelection = _selectedIds.isNotEmpty;
    final hasVisibleStudent = _visible.any((u) => u.isStudent);

    return CartoonBackground(
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PageLogoHeader('Users'),
            if (_loading)
              const LinearProgressIndicator(minHeight: 2)
            else if (_loadError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _loadError!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ),
                    TextButton(onPressed: _reload, child: const Text('重试')),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '全员 ${_directory.length} 人 · 在线 $_onlineCount',
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _loading ? null : _reload,
                        icon: const Icon(Icons.refresh_rounded),
                        tooltip: '刷新',
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _StatusSummaryBar(counts: _statusCounts),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _searchCtrl,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: '搜索昵称',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchCtrl.text.isEmpty
                          ? null
                          : IconButton(
                              onPressed: _clearSearch,
                              icon: const Icon(Icons.close_rounded),
                            ),
                    ),
                    onChanged: (v) {
                      // 刷新 suffixIcon；真正过滤走防抖
                      setState(() {});
                      _onSearchChanged(v);
                    },
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final item in _filterChips) ...[
                          _FilterChip(
                            label: item.$1,
                            selected: _filter == item.$2,
                            color: _chipColor(item.$2),
                            onTap: () => _applyFilter(item.$2),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        '共 ${_visible.length} 人',
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed:
                            hasVisibleStudent ? _selectVisibleStudents : null,
                        child: const Text('全选学生'),
                      ),
                      if (hasSelection)
                        TextButton(
                          onPressed: _clearSelection,
                          child: const Text('清空'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: _visible.isEmpty
                  ? const Center(
                      child: Text(
                        '没有找到同学',
                        style: TextStyle(
                          color: AppTheme.muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  : GridView.builder(
                      // 列表项默认不 keep-alive，滚出可视区即可回收
                      addAutomaticKeepAlives: false,
                      addRepaintBoundaries: true,
                      padding: EdgeInsets.fromLTRB(
                        16,
                        4,
                        16,
                        hasSelection ? 100 : 24,
                      ),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.55,
                      ),
                      itemCount: _visible.length,
                      itemBuilder: (context, index) {
                        final user = _visible[index];
                        return _UserTile(
                          key: ValueKey(user.id),
                          user: user,
                          selected: _selectedIds.contains(user.id),
                          onTap: () => _toggle(user.id),
                        );
                      },
                    ),
            ),
            if (hasSelection)
              _SelectionBar(
                count: _selectedIds.length,
                onClear: _clearSelection,
                onAssign: _onAssignHomework,
              ),
          ],
        ),
      ),
    );
  }
}

class _StatusSummaryBar extends StatelessWidget {
  const _StatusSummaryBar({required this.counts});

  final Map<OnlineUserStatus, int> counts;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final status in OnlineUserStatus.values)
          Expanded(
            child: Container(
              margin: EdgeInsets.only(
                right: status == OnlineUserStatus.offline ? 0 : 6,
              ),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE6EAF5)),
              ),
              child: Column(
                children: [
                  Text(
                    '${counts[status] ?? 0}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: status.accentColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    status.label,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.color,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? AppTheme.primary;
    return Material(
      color: selected ? accent.withValues(alpha: 0.14) : Colors.white,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? accent : const Color(0xFFE6EAF5),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: selected ? accent : AppTheme.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _UserTile extends StatelessWidget {
  const _UserTile({
    super.key,
    required this.user,
    required this.selected,
    required this.onTap,
  });

  final OnlineUser user;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dimmed = user.status == OnlineUserStatus.offline;
    final roleTag = user.role == UserRole.teacher ? '老师' : null;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? AppTheme.primary : const Color(0xFFE6EAF5),
              width: selected ? 1.8 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color:
                    AppTheme.primary.withValues(alpha: selected ? 0.12 : 0.05),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Opacity(
                    opacity: dimmed ? 0.45 : 1,
                    child: ProfileAvatar(
                      avatarId: user.avatarId,
                      avatarUrl: user.avatarUrl,
                      size: 48,
                    ),
                  ),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: user.status.accentColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            user.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              color: dimmed ? AppTheme.muted : AppTheme.ink,
                            ),
                          ),
                        ),
                        if (roleTag != null) ...[
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEDE4FF),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              roleTag,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF9B7AE8),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      user.status.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: user.status.accentColor,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                color: selected ? AppTheme.primary : const Color(0xFFD0D5E2),
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.count,
    required this.onClear,
    required this.onAssign,
  });

  final int count;
  final VoidCallback onClear;
  final VoidCallback onAssign;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 8,
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '已选 $count 人',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    GestureDetector(
                      onTap: onClear,
                      child: const Text(
                        '取消选择',
                        style: TextStyle(
                          color: AppTheme.muted,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: onAssign,
                icon: const Icon(Icons.assignment_rounded, size: 18),
                label: const Text('布置作业'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
