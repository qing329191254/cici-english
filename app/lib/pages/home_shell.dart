import 'dart:async';

import 'package:flutter/material.dart';

import '../models/game_room.dart';
import '../models/online_user.dart';
import '../models/user_session.dart';
import '../services/game_socket_service.dart';
import '../services/presence_service.dart';
import '../services/speak_pass_score.dart';
import '../services/study_catalog_service.dart';
import '../services/study_progress_service.dart';
import '../services/teacher_homework_service.dart';
import '../services/teacher_review_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_toast.dart';
import 'games/game_lobby_page.dart';
import 'games/game_room_page.dart';
import 'games_page.dart';
import 'mine_page.dart';
import 'practice_page.dart';
import 'study_page.dart';
import 'users_page.dart';
import 'teacher/review_page.dart';
import 'teacher/teacher_homework_page.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.session,
    required this.onLogout,
    required this.onSessionChanged,
  });

  final UserSession session;
  final VoidCallback onLogout;
  final ValueChanged<UserSession> onSessionChanged;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  late int _index;
  final _socket = GameSocketService.instance;
  var _inviteOpen = false;
  /// 只构建访问过的 Tab，避免冷启动 IndexedStack 一次性挂起学习/对话/游戏/我的。
  final Set<int> _builtTabs = {0};

  @override
  void initState() {
    super.initState();
    _index = 0;
    WidgetsBinding.instance.addObserver(this);
    PresenceService.instance.start(status: OnlineUserStatus.idle);
    _socket.addHandler(_onSocket);
    _socket.ensureConnected();
    // 进壳就预取最近学习 + 学习目录，减少学习首页先空后撑的跳动。
    if (widget.session.role == UserRole.student) {
      StudyProgressService.instance.ensureReady();
      StudyCatalogService.instance.ensureLoaded();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _socket.removeHandler(_onSocket);
    PresenceService.instance.stop();
    unawaited(_socket.disconnect());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        PresenceService.instance.heartbeat(PresenceService.instance.status);
        _socket.ensureConnected();
        // 回前台同步老师作业等学习目录，避免会话内一直吃旧缓存。
        _refreshStudentCatalog();
        _refreshTeacherHomework();
        _refreshTeacherReviews();
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _refreshStudentCatalog() async {
    if (widget.session.role != UserRole.student) return;
    unawaited(SpeakPassScore.instance.refresh());
    try {
      await StudyCatalogService.instance.ensureLoaded(force: true);
    } catch (_) {
      // 学习页 ListenableBuilder 会读 loadError；此处静默即可
    }
  }

  Future<void> _refreshTeacherHomework() async {
    if (widget.session.role != UserRole.teacher) return;
    try {
      await TeacherHomeworkService.instance.loadFromApi();
    } catch (_) {
      // 作业页 ListenableBuilder 会读 loadError；此处静默即可
    }
  }

  Future<void> _refreshTeacherReviews() async {
    if (widget.session.role != UserRole.teacher) return;
    try {
      await TeacherReviewService.instance.refresh();
    } catch (_) {
      // 点评页 ListenableBuilder 会读 loadError；此处静默即可
    }
  }

  void _onSocket(Map<String, dynamic> msg) {
    if (msg['type'] == 'room.invite') {
      _showInviteDialog(msg);
    }
  }

  Future<void> _showInviteDialog(Map<String, dynamic> msg) async {
    if (!mounted || _inviteOpen) return;
    _inviteOpen = true;
    final roomId = msg['room_id'] as String? ?? '';
    final title = (msg['title'] as String?)?.trim() ?? '游戏邀请';
    final from = (msg['from_nickname'] as String?)?.trim() ?? '同学';
    final gameKey = (msg['game_key'] as String?)?.trim() ?? '';
    final wordSet = (msg['word_set_title'] as String?)?.trim() ?? '';

    final accept = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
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
                  '游戏邀请',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '$from 邀请你加入「$title」${wordSet.isEmpty ? '' : ' · $wordSet'}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.45,
                    color: AppTheme.muted,
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: const Text('拒绝'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.button,
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: const Text('加入'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    _inviteOpen = false;
    if (!mounted) return;

    if (accept != true) {
      _socket.send({'type': 'room.decline', 'room_id': roomId});
      return;
    }

    final ack = await _socket.request(
      {'type': 'room.accept', 'room_id': roomId},
      match: (m) =>
          m['type'] == 'room.state' ||
          m['type'] == 'error' ||
          m['type'] == 'room.closed',
    );
    if (!mounted) return;
    if (ack == null || ack['type'] == 'error' || ack['type'] == 'room.closed') {
      AppToast.show(
        context,
        (ack?['detail'] as String?) ?? '加入失败，邀请可能已失效',
      );
      return;
    }
    final raw = ack['room'];
    if (raw is! Map<String, dynamic>) {
      AppToast.show(context, '房间数据异常');
      return;
    }
    final room = GameRoomSnapshot.fromJson(raw);
    final kind = switch (gameKey) {
      'blast' => GameLobbyKind.blast,
      _ => GameLobbyKind.match,
    };
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GameRoomPage(
          kind: kind,
          host: widget.session,
          initialRoom: room,
        ),
      ),
    );
  }

  List<_TabItem> get _tabs {
    if (widget.session.role == UserRole.teacher) {
      return const [
        _TabItem(
          '作业',
          'Tasks',
          Icons.assignment_outlined,
          Icons.assignment_rounded,
          [Color(0xFFF0B060), Color(0xFFF08A68)],
        ),
        _TabItem(
          '点评',
          'Review',
          Icons.rate_review_outlined,
          Icons.rate_review_rounded,
          [Color(0xFFF5C0D4), Color(0xFFF07A9F)],
        ),
        _TabItem(
          '用户',
          'Users',
          Icons.groups_outlined,
          Icons.groups_rounded,
          [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
        ),
        _TabItem(
          '我的',
          'Me',
          Icons.person_outline_rounded,
          Icons.person_rounded,
          [Color(0xFFC4A8F0), Color(0xFF9B7AE8)],
        ),
      ];
    }
    return const [
      _TabItem(
        '学习',
        'Study',
        Icons.menu_book_outlined,
        Icons.menu_book_rounded,
        [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
      ),
      _TabItem(
        '对话',
        'Talk',
        Icons.chat_bubble_outline_rounded,
        Icons.chat_bubble_rounded,
        [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
      ),
      _TabItem(
        '游戏',
        'Games',
        Icons.sports_esports_outlined,
        Icons.sports_esports_rounded,
        [Color(0xFFF0B060), Color(0xFFF08A68)],
      ),
      _TabItem(
        '我的',
        'Me',
        Icons.person_outline_rounded,
        Icons.person_rounded,
        [Color(0xFFC4A8F0), Color(0xFF9B7AE8)],
      ),
    ];
  }

  Widget _buildBody(int index) {
    final isStudent = widget.session.role == UserRole.student;
    final isTeacher = widget.session.role == UserRole.teacher;
    final isMine = index == _tabs.length - 1;

    if (isMine) {
      return MinePage(
        session: widget.session,
        onLogout: widget.onLogout,
        onSessionChanged: widget.onSessionChanged,
      );
    }
    if (isStudent && index == 0) {
      return const StudyPage();
    }
    if (isStudent && index == 1) {
      return PracticePage(session: widget.session);
    }
    if (isStudent && index == 2) {
      return const GamesPage();
    }
    if (isTeacher && index == 0) {
      return const TeacherHomeworkPage();
    }
    if (isTeacher && index == 1) {
      return const TeacherReviewPage();
    }
    if (isTeacher && index == 2) {
      return const UsersPage();
    }

    final tab = _tabs[index];
    return CartoonPlaceholderPage(
      logoTitle: tab.logoTitle,
      subtitle: '「${tab.label}」即将开放',
      icon: tab.filledIcon,
      colors: tab.colors,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    final safeIndex = _index.clamp(0, tabs.length - 1);

    return Scaffold(
      backgroundColor: AppTheme.softBgBottom,
      body: IndexedStack(
        index: safeIndex,
        children: [
          for (var i = 0; i < tabs.length; i++)
            _builtTabs.contains(i)
                ? _buildBody(i)
                : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: _CartoonTabBar(
        tabs: tabs,
        currentIndex: safeIndex,
        onTap: (i) {
          final previous = safeIndex;
          setState(() {
            _builtTabs.add(i);
            _index = i;
          });
          // 从其它 Tab 切回学习/作业/点评时强制刷新，新数据不用杀进程。
          if (widget.session.role == UserRole.student &&
              i == 0 &&
              previous != 0) {
            unawaited(_refreshStudentCatalog());
          } else if (widget.session.role == UserRole.teacher) {
            if (i == 0 && previous != 0) {
              unawaited(_refreshTeacherHomework());
            } else if (i == 1 && previous != 1) {
              unawaited(_refreshTeacherReviews());
            }
          }
        },
      ),
    );
  }
}

class _CartoonTabBar extends StatelessWidget {
  const _CartoonTabBar({
    required this.tabs,
    required this.currentIndex,
    required this.onTap,
  });

  final List<_TabItem> tabs;
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(
                  child: _TabButton(
                    item: tabs[i],
                    selected: i == currentIndex,
                    onTap: () => onTap(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _TabItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppTheme.primary : AppTheme.muted;

    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            selected ? item.filledIcon : item.outlineIcon,
            size: 24,
            color: color,
          ),
          const SizedBox(height: 4),
          Text(
            item.label,
            style: TextStyle(
              fontSize: 11,
              color: color,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _TabItem {
  const _TabItem(
    this.label,
    this.logoTitle,
    this.outlineIcon,
    this.filledIcon,
    this.colors,
  );
  final String label;
  final String logoTitle;
  final IconData outlineIcon;
  final IconData filledIcon;
  final List<Color> colors;
}
