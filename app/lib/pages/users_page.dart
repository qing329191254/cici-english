import 'dart:async';

import 'package:flutter/material.dart';

import '../models/online_user.dart';
import '../models/user_session.dart';
import '../services/teacher_groups_api_service.dart';
import '../services/teacher_points_api_service.dart';
import '../services/user_directory_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_toast.dart';
import '../widgets/profile_avatar.dart';
import 'teacher/teacher_homework_page.dart';

/// 教师端「用户」：分组、积分、勾人选作业。
class UsersPage extends StatefulWidget {
  const UsersPage({super.key});

  @override
  State<UsersPage> createState() => _UsersPageState();
}

enum _StatusFilter { all, idle, studying, gaming, offline }

class _UsersPageState extends State<UsersPage> {
  final _searchCtrl = TextEditingController();
  final Set<String> _selectedIds = {};
  final _groupsApi = TeacherGroupsApiService.instance;
  final _pointsApi = TeacherPointsApiService();

  List<OnlineUser> _directory = const [];
  Map<String, OnlineUser> _byId = const {};
  List<TeacherGroup> _groups = const [];
  Map<OnlineUserStatus, int> _statusCounts = {
    for (final s in OnlineUserStatus.values) s: 0,
  };
  int _onlineCount = 0;
  var _loading = true;
  var _adjustingPoints = false;
  String? _loadError;

  _StatusFilter _filter = _StatusFilter.all;
  String _query = '';
  List<OnlineUser> _visible = const [];
  Timer? _searchDebounce;
  final Set<String> _collapsedGroupIds = {};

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

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    // 分组失败不阻断名册
    final groupsFuture = _groupsApi
        .listGroups()
        .catchError((_) => const <TeacherGroup>[]);
    try {
      final directory = await UserDirectoryService.instance.fetchDirectory();
      final groups = await groupsFuture;
      if (!mounted) return;
      setState(() {
        _directory = directory;
        _groups = groups;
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
        _loadError = e is Exception
            ? e.toString().replaceFirst('Exception: ', '')
            : '加载失败';
      });
    }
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
          u.username.toLowerCase().contains(q) ||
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

  List<_GroupSection> get _sections {
    final visibleIds = {for (final u in _visible) u.id};
    final groupedIds = <String>{};
    final sections = <_GroupSection>[];

    for (final g in _groups) {
      final members = <OnlineUser>[];
      for (final id in g.memberIds) {
        if (!visibleIds.contains(id)) continue;
        final user = _byId[id];
        if (user == null || !user.isStudent) continue;
        members.add(user);
        groupedIds.add(id);
      }
      members.sort((a, b) => a.displayName.compareTo(b.displayName));
      sections.add(_GroupSection(group: g, users: members));
    }

    final ungrouped = <OnlineUser>[];
    final teachers = <OnlineUser>[];
    for (final u in _visible) {
      if (!u.isStudent) {
        teachers.add(u);
        continue;
      }
      if (!groupedIds.contains(u.id)) ungrouped.add(u);
    }
    if (ungrouped.isNotEmpty || _groups.isEmpty) {
      sections.add(_GroupSection(group: null, users: ungrouped));
    }
    if (teachers.isNotEmpty) {
      sections.add(
        _GroupSection(
          group: null,
          users: teachers,
          titleOverride: '老师',
        ),
      );
    }
    return sections;
  }

  /// 扁平行：分组头 / 空组提示 / 用户，便于 ListView.builder 按人回收。
  List<_UserListRow> _buildListRows(List<_GroupSection> sections) {
    final rows = <_UserListRow>[];
    for (final section in sections) {
      final group = section.group;
      final keyId = group?.id ?? section.titleOverride ?? 'ungrouped';
      final collapsed = _collapsedGroupIds.contains(keyId);
      rows.add(
        _UserListRow.header(
          section: section,
          keyId: keyId,
          collapsed: collapsed,
        ),
      );
      if (collapsed) continue;
      if (section.users.isEmpty) {
        rows.add(const _UserListRow.empty());
        continue;
      }
      for (final user in section.users) {
        rows.add(_UserListRow.user(user));
      }
    }
    return rows;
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

  void _selectIds(Iterable<String> ids) {
    setState(() {
      for (final id in ids) {
        if (_byId[id]?.isStudent == true) _selectedIds.add(id);
      }
    });
  }

  void _selectGroup(TeacherGroup group) {
    _selectIds(group.memberIds.where((id) => _byId.containsKey(id)));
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

  Future<void> _createGroup() async {
    final name = await _promptText(
      title: '新建分组',
      hint: '例如：三年级一班',
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    try {
      final group = await _groupsApi.createGroup(name: name.trim());
      if (!mounted) return;
      setState(() => _groups = [..._groups, group]);
      AppToast.show(context, '已创建「${group.name}」');
      // 创建成功后再管组员；组员弹窗失败不影响已创建的组
      try {
        await _editMembers(group);
      } catch (e) {
        if (mounted) {
          AppToast.show(context, '分组已创建，管理组员失败：$e');
        }
      }
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    }
  }

  Future<void> _renameGroup(TeacherGroup group) async {
    final name = await _promptText(
      title: '重命名分组',
      hint: '分组名称',
      initial: group.name,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    try {
      final updated =
          await _groupsApi.renameGroup(groupId: group.id, name: name.trim());
      if (!mounted) return;
      setState(() {
        _groups = [
          for (final g in _groups) g.id == updated.id ? updated : g,
        ];
      });
      AppToast.show(context, '已重命名');
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    }
  }

  Future<void> _deleteGroup(TeacherGroup group) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _ConfirmDialog(
        title: '删除分组',
        message: '确定删除「${group.name}」？不会删除学生账号。',
        actionLabel: '删除',
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _groupsApi.deleteGroup(group.id);
      if (!mounted) return;
      setState(() {
        _groups = [for (final g in _groups) if (g.id != group.id) g];
        _collapsedGroupIds.remove(group.id);
      });
      AppToast.show(context, '已删除分组');
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    }
  }

  Future<void> _editMembers(TeacherGroup group) async {
    final students = _directory.where((u) => u.isStudent).toList()
      ..sort((a, b) => a.displayName.compareTo(b.displayName));
    final selected = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _MemberPickerSheet(
        title: '管理「${group.name}」组员',
        students: students,
        initialSelected: group.memberIds.toSet(),
      ),
    );
    if (selected == null || !mounted) return;
    try {
      final updated = await _groupsApi.setMembers(
        groupId: group.id,
        memberIds: selected.toList(),
      );
      if (!mounted) return;
      setState(() {
        _groups = [
          for (final g in _groups) g.id == updated.id ? updated : g,
        ];
      });
      AppToast.show(context, '组员已更新');
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    }
  }

  Future<void> _adjustPoints(OnlineUser user) async {
    if (!user.isStudent) return;
    final result = await showDialog<_PointsAdjustResult>(
      context: context,
      builder: (ctx) => _PointsAdjustDialog(user: user),
    );
    if (result == null || !mounted) return;
    // 上一次调整还没返回时，忽略再次触发，避免网络慢时重复调分
    if (_adjustingPoints) return;
    _adjustingPoints = true;
    try {
      final next = await _pointsApi.adjust(
        userId: int.tryParse(user.id),
        username: user.username.isNotEmpty ? user.username : null,
        delta: result.delta,
        title: result.title,
      );
      if (!mounted) return;
      if (next != null) {
        setState(() {
          _directory = [
            for (final u in _directory)
              u.id == user.id ? u.copyWith(points: next) : u,
          ];
          _byId = {for (final u in _directory) u.id: u};
          _visible = _computeVisible(_directory, _filter, _query);
        });
      }
      AppToast.show(context, '积分已调整');
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    } finally {
      _adjustingPoints = false;
    }
  }

  Future<String?> _promptText({
    required String title,
    required String hint,
    String initial = '',
  }) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => _TextPromptDialog(
        title: title,
        hint: hint,
        initial: initial,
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
    final sections = _sections;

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
                          '全员 ${_directory.length} 人 · 在线 $_onlineCount · 分组 ${_groups.length}',
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _loading ? null : _createGroup,
                        icon: const Icon(Icons.create_new_folder_outlined),
                        tooltip: '新建分组',
                      ),
                      IconButton(
                        onPressed: _loading ? null : _reload,
                        icon: const Icon(Icons.refresh_rounded),
                        tooltip: '刷新',
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _StatusSummaryBar(counts: _statusCounts),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _searchCtrl,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: '搜索昵称 / 手机号',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchCtrl.text.isEmpty
                          ? null
                          : IconButton(
                              onPressed: _clearSearch,
                              icon: const Icon(Icons.close_rounded),
                            ),
                    ),
                    onChanged: (v) {
                      setState(() {});
                      _onSearchChanged(v);
                    },
                    // 手机上默认点外面不失焦；留着焦点的话，从布置作业等子页返回时
                    // Flutter 会把焦点还给搜索框并弹出键盘，挡住轻提示。
                    onTapOutside: (_) =>
                        FocusManager.instance.primaryFocus?.unfocus(),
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
                  const SizedBox(height: 4),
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
                  : Builder(
                      builder: (context) {
                        final rows = _buildListRows(sections);
                        return ListView.builder(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            4,
                            16,
                            hasSelection ? 100 : 24,
                          ),
                          itemCount: rows.length,
                          itemBuilder: (context, index) {
                            final row = rows[index];
                            final section = row.section;
                            if (section != null) {
                              final group = section.group;
                              final keyId = row.keyId!;
                              final collapsed = row.collapsed;
                              return _GroupHeader(
                                title: section.title,
                                count: section.users.length,
                                collapsed: collapsed,
                                onToggleCollapse: () {
                                  setState(() {
                                    if (collapsed) {
                                      _collapsedGroupIds.remove(keyId);
                                    } else {
                                      _collapsedGroupIds.add(keyId);
                                    }
                                  });
                                },
                                onSelectGroup: group == null
                                    ? (section.users.any((u) => u.isStudent)
                                        ? () => _selectIds(
                                              section.users
                                                  .where((u) => u.isStudent)
                                                  .map((u) => u.id),
                                            )
                                        : null)
                                    : () => _selectGroup(group),
                                onManageMembers: group == null
                                    ? null
                                    : () => _editMembers(group),
                                onRename: group == null
                                    ? null
                                    : () => _renameGroup(group),
                                onDelete: group == null
                                    ? null
                                    : () => _deleteGroup(group),
                              );
                            }
                            if (row.isEmptyHint) {
                              return const Padding(
                                padding: EdgeInsets.fromLTRB(4, 0, 4, 12),
                                child: Text(
                                  '暂无成员',
                                  style: TextStyle(
                                    color: AppTheme.muted,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              );
                            }
                            final user = row.user!;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _UserTile(
                                key: ValueKey(user.id),
                                user: user,
                                selected: _selectedIds.contains(user.id),
                                onTap: () => _toggle(user.id),
                                onAdjustPoints: user.isStudent
                                    ? () => _adjustPoints(user)
                                    : null,
                              ),
                            );
                          },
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

class _GroupSection {
  const _GroupSection({
    required this.group,
    required this.users,
    this.titleOverride,
  });

  final TeacherGroup? group;
  final List<OnlineUser> users;
  final String? titleOverride;

  String get title =>
      titleOverride ?? group?.name ?? '未分组';
}

class _UserListRow {
  const _UserListRow._({
    this.section,
    this.keyId,
    this.collapsed = false,
    this.user,
    this.isEmptyHint = false,
  });

  const _UserListRow.header({
    required _GroupSection section,
    required String keyId,
    required bool collapsed,
  }) : this._(section: section, keyId: keyId, collapsed: collapsed);

  const _UserListRow.user(OnlineUser user) : this._(user: user);

  const _UserListRow.empty() : this._(isEmptyHint: true);

  final _GroupSection? section;
  final String? keyId;
  final bool collapsed;
  final OnlineUser? user;
  final bool isEmptyHint;
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.title,
    required this.count,
    required this.collapsed,
    required this.onToggleCollapse,
    this.onSelectGroup,
    this.onManageMembers,
    this.onRename,
    this.onDelete,
  });

  final String title;
  final int count;
  final bool collapsed;
  final VoidCallback onToggleCollapse;
  final VoidCallback? onSelectGroup;
  final VoidCallback? onManageMembers;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  Future<void> _openActions(BuildContext context) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _GroupActionSheet(
        title: title,
        showMembers: onManageMembers != null,
        showRename: onRename != null,
        showDelete: onDelete != null,
      ),
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case 'members':
        onManageMembers?.call();
      case 'rename':
        onRename?.call();
      case 'delete':
        onDelete?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasMenu =
        onManageMembers != null || onRename != null || onDelete != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Row(
        children: [
          InkWell(
            onTap: onToggleCollapse,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                children: [
                  Icon(
                    collapsed
                        ? Icons.chevron_right_rounded
                        : Icons.expand_more_rounded,
                    size: 22,
                    color: AppTheme.muted,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    '$title · $count',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          if (onSelectGroup != null)
            TextButton(
              onPressed: onSelectGroup,
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.primary,
                textStyle: const TextStyle(fontWeight: FontWeight.w800),
              ),
              child: const Text('选本组'),
            ),
          if (hasMenu)
            Material(
              color: const Color(0xFFF3F6FF),
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                onTap: () => _openActions(context),
                borderRadius: BorderRadius.circular(12),
                child: const SizedBox(
                  width: 36,
                  height: 36,
                  child: Icon(
                    Icons.more_horiz_rounded,
                    color: AppTheme.ink,
                    size: 22,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _GroupActionSheet extends StatelessWidget {
  const _GroupActionSheet({
    required this.title,
    required this.showMembers,
    required this.showRename,
    required this.showDelete,
  });

  final String title;
  final bool showMembers;
  final bool showRename;
  final bool showDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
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
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE6EAF5),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.ink,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                '分组操作',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.muted,
                ),
              ),
              const SizedBox(height: 14),
              if (showMembers)
                _GroupActionTile(
                  icon: Icons.group_rounded,
                  iconColor: AppTheme.primary,
                  iconBg: const Color(0xFFEAF2FF),
                  label: '管理组员',
                  subtitle: '添加或移除学生',
                  onTap: () => Navigator.pop(context, 'members'),
                ),
              if (showRename) ...[
                const SizedBox(height: 10),
                _GroupActionTile(
                  icon: Icons.edit_rounded,
                  iconColor: AppTheme.accentOrange,
                  iconBg: const Color(0xFFFFF3E8),
                  label: '重命名',
                  subtitle: '修改分组名称',
                  onTap: () => Navigator.pop(context, 'rename'),
                ),
              ],
              if (showDelete) ...[
                const SizedBox(height: 10),
                _GroupActionTile(
                  icon: Icons.delete_outline_rounded,
                  iconColor: AppTheme.accentPink,
                  iconBg: const Color(0xFFFFEAF1),
                  label: '删除分组',
                  subtitle: '不会删除学生账号',
                  danger: true,
                  onTap: () => Navigator.pop(context, 'delete'),
                ),
              ],
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.muted,
                    textStyle: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  child: const Text('取消'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupActionTile extends StatelessWidget {
  const _GroupActionTile({
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.label,
    required this.subtitle,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final String label;
  final String subtitle;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFF7F9FF),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: iconColor, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: danger ? AppTheme.accentPink : AppTheme.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: danger ? AppTheme.accentPink : const Color(0xFFC5CBDA),
              ),
            ],
          ),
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
    this.onAdjustPoints,
  });

  final OnlineUser user;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onAdjustPoints;

  @override
  Widget build(BuildContext context) {
    final dimmed = user.status == OnlineUserStatus.offline;
    final roleTag = user.role == UserRole.teacher ? '老师' : null;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        onLongPress: onAdjustPoints,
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
                      user.isStudent
                          ? '${user.status.label} · ${user.points} 积分'
                          : user.status.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: user.isStudent
                            ? AppTheme.accentOrange
                            : user.status.accentColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (onAdjustPoints != null)
                IconButton(
                  onPressed: onAdjustPoints,
                  tooltip: '发放积分',
                  icon: const Icon(Icons.stars_rounded, size: 20),
                  color: AppTheme.accentOrange,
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

class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    required this.hint,
    this.initial = '',
  });

  final String title;
  final String hint;
  final String initial;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) {
      AppToast.show(context, '请输入分组名称');
      return;
    }
    Navigator.pop(context, text);
  }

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
            Text(
              widget.title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _ctrl,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: widget.hint,
                filled: true,
                fillColor: const Color(0xFFEAF2FF),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: _submit,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.ink,
                        side: const BorderSide(color: Color(0xFFD7DEEE)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: const Text('确定'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: const Text('取消'),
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

class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.actionLabel,
  });

  final String title;
  final String message;
  final String actionLabel;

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
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              message,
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
                        foregroundColor: AppTheme.ink,
                        side: const BorderSide(color: Color(0xFFD7DEEE)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: Text(actionLabel),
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

class _PointsAdjustResult {
  const _PointsAdjustResult({required this.delta, required this.title});
  final int delta;
  final String title;
}

class _PointsAdjustDialog extends StatefulWidget {
  const _PointsAdjustDialog({required this.user});
  final OnlineUser user;

  @override
  State<_PointsAdjustDialog> createState() => _PointsAdjustDialogState();
}

class _PointsAdjustDialogState extends State<_PointsAdjustDialog> {
  late final TextEditingController _deltaCtrl;
  late final TextEditingController _titleCtrl;

  @override
  void initState() {
    super.initState();
    _deltaCtrl = TextEditingController(text: '5');
    _titleCtrl = TextEditingController(text: '课堂表现奖励');
  }

  @override
  void dispose() {
    _deltaCtrl.dispose();
    _titleCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final delta = int.tryParse(_deltaCtrl.text.trim());
    final title = _titleCtrl.text.trim();
    if (delta == null || delta == 0) {
      AppToast.show(context, '请填写非零积分变动');
      return;
    }
    if (title.isEmpty) {
      AppToast.show(context, '请填写事由');
      return;
    }
    Navigator.pop(
      context,
      _PointsAdjustResult(delta: delta, title: title),
    );
  }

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
            Text(
              '给 ${widget.user.displayName} 发积分',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '当前 ${widget.user.points} 积分',
              style: const TextStyle(
                color: AppTheme.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _deltaCtrl,
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              decoration: InputDecoration(
                hintText: '积分变动，如 +10 或 -5',
                filled: true,
                fillColor: const Color(0xFFEAF2FF),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _titleCtrl,
              decoration: InputDecoration(
                hintText: '事由',
                filled: true,
                fillColor: const Color(0xFFEAF2FF),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: _submit,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.ink,
                        side: const BorderSide(color: Color(0xFFD7DEEE)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: const Text('确认发放'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: const Text('取消'),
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

class _MemberPickerSheet extends StatefulWidget {
  const _MemberPickerSheet({
    required this.title,
    required this.students,
    required this.initialSelected,
  });

  final String title;
  final List<OnlineUser> students;
  final Set<String> initialSelected;

  @override
  State<_MemberPickerSheet> createState() => _MemberPickerSheetState();
}

class _MemberPickerSheetState extends State<_MemberPickerSheet> {
  late final Set<String> _selected;
  late final TextEditingController _searchCtrl;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _selected = {...widget.initialSelected};
    _searchCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<OnlineUser> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.students;
    return [
      for (final s in widget.students)
        if (s.displayName.toLowerCase().contains(q) ||
            s.username.toLowerCase().contains(q))
          s,
    ];
  }

  void _toggle(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;
    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE6EAF5),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 17,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '已选 ${_selected.length} 人',
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 40,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(context, _selected),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          minimumSize: const Size(96, 40),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                        ),
                        child: Text('完成(${_selected.length})'),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: '搜索昵称 / 手机号',
                    prefixIcon: const Icon(Icons.search_rounded),
                    filled: true,
                    fillColor: const Color(0xFFEAF2FF),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? const Center(
                        child: Text(
                          '没有匹配的学生',
                          style: TextStyle(
                            color: AppTheme.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    : ListView.separated(
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final s = filtered[index];
                          final checked = _selected.contains(s.id);
                          return Material(
                            color: checked
                                ? const Color(0xFFEAF2FF)
                                : const Color(0xFFF7F9FF),
                            borderRadius: BorderRadius.circular(18),
                            child: InkWell(
                              onTap: () => _toggle(s.id),
                              borderRadius: BorderRadius.circular(18),
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  12,
                                  12,
                                  12,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: checked
                                        ? AppTheme.primary
                                        : const Color(0xFFE6EAF5),
                                    width: checked ? 1.6 : 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    ProfileAvatar(
                                      avatarId: s.avatarId,
                                      avatarUrl: s.avatarUrl,
                                      size: 44,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            s.displayName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 15,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            '${s.points} 积分',
                                            style: const TextStyle(
                                              color: AppTheme.accentOrange,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      checked
                                          ? Icons.check_circle_rounded
                                          : Icons.circle_outlined,
                                      color: checked
                                          ? AppTheme.primary
                                          : const Color(0xFFD0D5E2),
                                      size: 24,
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
        );
      },
    );
  }
}
