import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/demo_words.dart';
import '../../models/game_room.dart';
import '../../models/online_user.dart';
import '../../models/user_session.dart';
import '../../services/game_session.dart';
import '../../services/presence_service.dart';
import '../../services/user_directory_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/orientation_lock.dart';
import '../../widgets/blast_ship_view.dart';
import '../../widgets/profile_avatar.dart';
import 'blast_game_page.dart';
import 'game_lobby_page.dart';
import 'match_game_page.dart';
import '../../widgets/app_toast.dart';

class GameRoomPage extends StatefulWidget {
  const GameRoomPage({
    super.key,
    required this.kind,
    required this.host,
    required this.initialRoom,
  });

  final GameLobbyKind kind;
  final UserSession host;
  final GameRoomSnapshot initialRoom;

  @override
  State<GameRoomPage> createState() => _GameRoomPageState();
}

class _GameRoomPageState extends State<GameRoomPage> {
  static const _maxPlayers = 4;

  late final GameSession _session;
  List<OnlineUser> _directory = const [];
  var _handledRoundSeq = 0;

  int get _localUserId => widget.host.serverUserId ?? 0;

  @override
  void initState() {
    super.initState();
    _session = GameSession(
      localUserId: _localUserId,
      initialRoom: widget.initialRoom,
    );
    _session.addListener(_onSession);
    _session.attach();
    PresenceService.instance.setStatus(OnlineUserStatus.gaming);
    _loadDirectory();
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _session.detach(sendLeave: !_session.left);
    PresenceService.instance.setStatus(OnlineUserStatus.idle);
    super.dispose();
  }

  void _onSession() {
    if (!mounted) return;
    final tip = _session.takeToast();
    if (tip != null) AppToast.show(context, tip);
    if (_session.closeTip != null && !_session.inGame && _session.left) {
      final closeTip = _session.closeTip!;
      _session.closeTip = null;
      AppToast.show(context, closeTip);
      Navigator.of(context).pop();
      return;
    }
    if (_session.roundSeq != _handledRoundSeq) {
      final seq = _session.roundSeq;
      if (_session.inGame) {
        // 局内「再来一局」已由游戏页自行重启；这里只跟上序号，
        // 否则返回房间后会把同一局再 push 一次。
        _handledRoundSeq = seq;
        setState(() {});
        return;
      }
      _handledRoundSeq = seq;
      _enterGame(_session.lastBlastState);
      return;
    }
    setState(() {});
  }

  Future<void> _loadDirectory() async {
    try {
      final list = await UserDirectoryService.instance.fetchDirectory();
      if (mounted) setState(() => _directory = list);
    } catch (_) {}
  }

  GameRoomSnapshot get _room => _session.room;

  List<RoomMember?> get _slots {
    final slots = List<RoomMember?>.filled(_maxPlayers, null);
    for (final m in _session.members(
      maxPlayers: _maxPlayers,
      localAvatarUrl: widget.host.avatarUrl,
      localAvatarPath: widget.host.avatarPath,
    )) {
      if (m.seatIndex < 0 || m.seatIndex >= _maxPlayers) continue;
      slots[m.seatIndex] = m;
    }
    return slots;
  }

  List<RoomMember> get _members =>
      _slots.whereType<RoomMember>().toList(growable: false);

  int get _memberCount => _members.length;

  Set<String> get _inRoomIds => _members.map((m) => m.id).toSet();

  bool get _isHost => _session.isHost;

  Future<void> _openInviteSheet() async {
    if (!_isHost) {
      AppToast.show(context, '只有房主可以邀请');
      return;
    }
    if (_memberCount >= _maxPlayers) {
      AppToast.show(context, '房间已满（最多 $_maxPlayers 人）');
      return;
    }
    await _loadDirectory();
    if (!mounted) return;

    final picked = await showModalBottomSheet<OnlineUser>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _InviteSheet(
        users: _directory,
        inRoomIds: _inRoomIds,
      ),
    );
    if (picked == null || !mounted) return;

    if (!picked.status.canInvite) {
      AppToast.show(context, picked.status.inviteBlockHint);
      return;
    }
    final targetId = int.tryParse(picked.id);
    if (targetId == null) {
      AppToast.show(context, '无效用户');
      return;
    }
    _session.invite(targetId);
  }

  void _kick(int slotIndex) {
    if (!_isHost) return;
    final member = _slots[slotIndex];
    if (member == null || member.isHost || member.isLocal) return;
    final targetId = int.tryParse(member.id);
    if (targetId == null) return;
    _session.kick(targetId);
  }

  void _startGame() {
    ScaffoldMessenger.of(context).clearSnackBars();
    _session.requestStart();
  }

  Future<void> _enterGame(Map<String, dynamic>? blastState) async {
    if (_session.inGame) return;
    _session.markEnteredGame();
    final members = _members;
    final words = _room.words
        .map(
          (w) => DemoWord(
            en: w.en,
            zh: w.zh,
            kind: WordEntryKind.parse(w.kind),
          ),
        )
        .toList(growable: false);
    final isBlast = widget.kind == GameLobbyKind.blast;
    final page = switch (widget.kind) {
      GameLobbyKind.match => MatchGamePage(
          words: words,
          wordSetTitle: _room.wordSetTitle,
          roomMembers: members,
          roomId: _room.id,
          seed: _room.seed,
          synced: true,
          session: _session,
        ),
      GameLobbyKind.blast => BlastGamePage(
          words: words,
          wordSetTitle: _room.wordSetTitle,
          waveWordCount: words.length,
          roomMembers: members,
          roundSeconds: _room.blastRoundSeconds,
          roomId: _room.id,
          seed: _room.seed,
          synced: true,
          initialBlastState: blastState,
          session: _session,
        ),
    };

    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => page),
    );

    _session.markLeftGame();
    if (isBlast) {
      unawaited(OrientationLock.toPortraitWithRetry());
    }
    if (!mounted) return;
    // 局内已提示过解散/踢出；这里只负责退出房间页
    if (_session.pendingClose || _session.left) {
      Navigator.of(context).pop();
    }
  }

  String get _ruleHint => switch (widget.kind) {
        GameLobbyKind.match => '各自配对，看谁更快完成',
        GameLobbyKind.blast => '同场抢答，答对加分、答错扣分',
      };

  @override
  Widget build(BuildContext context) {
    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: Text(_room.title)),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _room.wordSetTitle,
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _ruleHint,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 20),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: GridView.builder(
                        shrinkWrap: true,
                        itemCount: _maxPlayers,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 0.92,
                        ),
                        itemBuilder: (context, index) {
                          final member = _slots[index];
                          if (member == null) {
                            return _EmptySlot(
                              onInvite: _isHost ? _openInviteSheet : () {},
                            );
                          }
                          return _MemberSlot(
                            member: member,
                            seatIndex: index,
                            showBlastShip: widget.kind == GameLobbyKind.blast,
                            onKick: (!_isHost || member.isHost || member.isLocal)
                                ? null
                                : () => _kick(index),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isHost ? _openInviteSheet : null,
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                        label: const Text('邀请同学'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _isHost ? _startGame : null,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: Text(
                          _isHost ? '开始游戏' : '等待房主开始',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '$_memberCount / $_maxPlayers 人',
                  textAlign: TextAlign.center,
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
    );
  }
}

class _EmptySlot extends StatelessWidget {
  const _EmptySlot({required this.onInvite});

  final VoidCallback onInvite;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onInvite,
        borderRadius: BorderRadius.circular(22),
        child: CustomPaint(
          painter: _DashedBorderPainter(
            color: const Color(0xFFB8C4DE),
            radius: 22,
          ),
          child: const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add_rounded, size: 36, color: AppTheme.muted),
                SizedBox(height: 6),
                Text(
                  '邀请',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MemberSlot extends StatelessWidget {
  const _MemberSlot({
    required this.member,
    required this.seatIndex,
    required this.showBlastShip,
    this.onKick,
  });

  final RoomMember member;
  final int seatIndex;
  final bool showBlastShip;
  final VoidCallback? onKick;

  @override
  Widget build(BuildContext context) {
    final skin = BlastShipSkinX.forSeat(seatIndex);
    final status = member.isLocal
        ? (showBlastShip ? '我 · ${skin.label}' : '我')
        : (showBlastShip ? '已就绪 · ${skin.label}' : '已就绪');

    return CartoonCard(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                // 飞船 + 文案按可用高度缩放，避免有「移出」时溢出
                final shipSize = showBlastShip
                    ? (constraints.maxHeight * 0.58).clamp(56.0, 78.0)
                    : 56.0;
                return FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.center,
                          children: [
                            if (showBlastShip)
                              BlastShipView(
                                skin: skin,
                                avatarId: member.avatarId,
                                avatarPath: member.avatarPath,
                                avatarUrl: member.avatarUrl,
                                size: shipSize,
                              )
                            else
                              ProfileAvatar(
                                avatarId: member.avatarId,
                                avatarPath: member.avatarPath,
                                avatarUrl: member.avatarUrl,
                                size: shipSize,
                              ),
                            if (member.isHost)
                              Positioned(
                                right: -4,
                                top: -4,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF0A85C),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: const Text(
                                    '房主',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          member.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          if (onKick != null)
            TextButton(
              onPressed: onKick,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                visualDensity: VisualDensity.compact,
              ),
              child: const Text(
                '移出',
                style: TextStyle(
                  color: Color(0xFFF07A9F),
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _InviteSheet extends StatefulWidget {
  const _InviteSheet({
    required this.users,
    required this.inRoomIds,
  });

  final List<OnlineUser> users;
  final Set<String> inRoomIds;

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  late List<OnlineUser> _sorted;
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _sorted = _computeFiltered('');
  }

  @override
  void didUpdateWidget(covariant _InviteSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.users, widget.users)) {
      _sorted = _computeFiltered(_query);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<OnlineUser> _computeFiltered(String query) {
    final q = query.trim().toLowerCase();
    return widget.users.where((u) {
      if (q.isEmpty) return true;
      return u.displayName.toLowerCase().contains(q) ||
          u.id.toLowerCase().contains(q);
    }).toList(growable: false)
      ..sort((a, b) {
        final byStatus = a.status.sortRank.compareTo(b.status.sortRank);
        if (byStatus != 0) return byStatus;
        return a.displayName.compareTo(b.displayName);
      });
  }

  void _onSearchChanged(String raw) {
    _searchDebounce?.cancel();
    if (raw.trim().isEmpty) {
      setState(() {
        _query = '';
        _sorted = _computeFiltered('');
      });
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      setState(() {
        _query = raw;
        _sorted = _computeFiltered(_query);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final sorted = _sorted;
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    // 键盘弹出时压低整张表高度，列表用 Expanded 吃剩余空间，避免溢出
    final sheetHeight =
        (media.size.height - keyboard) * (keyboard > 0 ? 0.92 : 0.72);

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SafeArea(
        child: SizedBox(
          height: sheetHeight.clamp(280.0, media.size.height),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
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
                const Text(
                  '邀请同学',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                ),
                const SizedBox(height: 4),
                const Text(
                  '学习或游戏中的同学暂不可邀请',
                  style: TextStyle(color: AppTheme.muted, fontSize: 13),
                ),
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
                            onPressed: () {
                              _searchDebounce?.cancel();
                              _searchCtrl.clear();
                              setState(() {
                                _query = '';
                                _sorted = _computeFiltered('');
                              });
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                  ),
                  onChanged: (v) {
                    setState(() {});
                    _onSearchChanged(v);
                  },
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: sorted.isEmpty
                      ? const Center(
                          child: Text(
                            '没有找到同学',
                            style: TextStyle(
                              color: AppTheme.muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      : ListView.separated(
                          addAutomaticKeepAlives: false,
                          addRepaintBoundaries: true,
                          itemCount: sorted.length,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 6),
                          itemBuilder: (context, index) {
                            final user = sorted[index];
                            final alreadyIn =
                                widget.inRoomIds.contains(user.id);
                            final canInvite =
                                user.status.canInvite && !alreadyIn;
                            final subtitle =
                                alreadyIn ? '已在队伍' : user.status.label;

                            return ListTile(
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              leading: Opacity(
                                opacity: canInvite ? 1 : 0.45,
                                child: ProfileAvatar(
                                  avatarId: user.avatarId,
                                  avatarUrl: user.avatarUrl,
                                  size: 44,
                                ),
                              ),
                              title: Text(
                                user.displayName,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: canInvite
                                      ? AppTheme.ink
                                      : AppTheme.muted,
                                ),
                              ),
                              subtitle: Text(
                                subtitle,
                                style: TextStyle(
                                  color: canInvite
                                      ? const Color(0xFF4EBEB2)
                                      : AppTheme.muted,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                              trailing: canInvite
                                  ? const Icon(Icons.add_circle_rounded,
                                      color: AppTheme.primary)
                                  : Icon(
                                      Icons.block_rounded,
                                      color: Colors.grey.shade400,
                                    ),
                              onTap: () {
                                if (alreadyIn) {
                                  AppToast.show(context, '已经在队伍里了');
                                  return;
                                }
                                if (!user.status.canInvite) {
                                  AppToast.show(context, user.status.inviteBlockHint);
                                  return;
                                }
                                Navigator.pop(context, user);
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      var draw = true;
      while (dist < metric.length) {
        final len = draw ? 6.0 : 4.0;
        final next = (dist + len).clamp(0.0, metric.length);
        if (draw) {
          canvas.drawPath(metric.extractPath(dist, next), paint);
        }
        dist = next;
        draw = !draw;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
