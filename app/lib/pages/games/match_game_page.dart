import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/demo_words.dart';
import '../../models/online_user.dart';
import '../../services/game_session.dart';
import '../../services/game_socket_service.dart';
import '../../services/game_sound_settings.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_toast.dart';

class MatchGamePage extends StatefulWidget {
  const MatchGamePage({
    super.key,
    required this.words,
    this.wordSetTitle,
    this.roomMembers = const [],
    this.roomId,
    this.seed,
    this.synced = false,
    this.session,
  });

  final List<DemoWord> words;
  final String? wordSetTitle;
  final List<RoomMember> roomMembers;
  final String? roomId;
  final int? seed;
  final bool synced;
  final GameSession? session;

  @override
  State<MatchGamePage> createState() => _MatchGamePageState();
}

enum _CardLang { en, zh }

class _MatchCard {
  _MatchCard({
    required this.id,
    required this.pairId,
    required this.text,
    required this.lang,
  });

  final String id;
  final String pairId;
  final String text;
  final _CardLang lang;
  bool matched = false;
  bool bursting = false;
}

class _BurstFx {
  _BurstFx({required this.id, required this.cardIndex});
  final int id;
  final int cardIndex;
}

class _MatchGamePageState extends State<MatchGamePage> with WidgetsBindingObserver {
  static const _pairCount = 6; // 12 张，3×4 铺满
  static const _cols = 3;

  late List<_MatchCard> _cards;
  int? _selectedIndex;
  bool _locked = false;
  int _moves = 0;
  int _seconds = 0;
  Timer? _timer;
  bool _finished = false;
  final List<_BurstFx> _bursts = [];
  int _burstSeq = 0;

  AudioPlayer? _sfx;
  AudioPlayer? _bgm;
  bool _sfxReady = false;
  late bool _bgmOn;

  List<Map<String, dynamic>> _serverResults = const [];
  var _reported = false;
  int? _activeSeed;
  var _resultDialogOpen = false;

  bool get _isHost {
    final session = widget.session;
    if (session != null) return session.isHost;
    for (final m in widget.roomMembers) {
      if (m.isLocal) return m.isHost;
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    _bgmOn = GameSoundSettings.instance.enabled;
    _activeSeed = widget.seed;
    _cards = _buildCards(widget.words, seed: _activeSeed);
    WidgetsBinding.instance.addObserver(this);
    GameSoundSettings.instance.addListener(_onSoundSettingsChanged);
    _startTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initAudio());
    if (widget.session != null) {
      widget.session!.addGameHandler(_onSessionEvent);
    } else if (widget.synced) {
      GameSocketService.instance.addHandler(_onSocket);
    }
  }

  @override
  void dispose() {
    if (widget.session != null) {
      widget.session!.removeGameHandler(_onSessionEvent);
    } else if (widget.synced) {
      GameSocketService.instance.removeHandler(_onSocket);
    }
    GameSoundSettings.instance.removeListener(_onSoundSettingsChanged);
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    final sfx = _sfx;
    final bgm = _bgm;
    _sfx = null;
    _bgm = null;
    sfx?.dispose();
    bgm?.dispose();
    super.dispose();
  }

  void _onSoundSettingsChanged() {
    if (!GameSoundSettings.instance.enabled && _bgmOn) {
      setState(() => _bgmOn = false);
      () async {
        try {
          await _bgm?.pause();
        } catch (_) {}
      }();
    }
  }

  void _onSessionEvent(Map<String, dynamic> msg) => _handleRoomMessage(msg);

  void _onSocket(Map<String, dynamic> msg) => _handleRoomMessage(msg);

  void _handleRoomMessage(Map<String, dynamic> msg) {
    final type = msg['type'] as String? ?? '';
    if ((type == 'room.closed' || type == 'room.kicked') &&
        (msg['room_id'] as String?) == widget.roomId) {
      _forceLeaveRoom(type == 'room.kicked' ? '你已被移出房间' : '房间已解散');
      return;
    }
    if (type == 'room.start') {
      final raw = msg['room'];
      if (raw is! Map<String, dynamic>) return;
      if ((raw['id'] as String?) != widget.roomId) return;
      final seed = raw['seed'] as int?;
      _activeSeed = seed ?? widget.session?.room.seed;
      if (_resultDialogOpen && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _resultDialogOpen = false;
      }
      _startNewGame();
      return;
    }
    if (type == 'match.progress' &&
        (msg['room_id'] as String?) == widget.roomId) {
      final ids = msg['finished_user_ids'];
      final total = widget.roomMembers.length;
      if (ids is List && _finished && mounted && total > 1) {
        final done = ids.length;
        if (done < total) {
          AppToast.show(context, '已完赛 $done/$total，等待队友…');
        }
      }
      return;
    }
    if (type == 'room.result' &&
        (msg['room_id'] as String?) == widget.roomId &&
        (msg['game_key'] as String?) == 'match') {
      final raw = msg['results'];
      if (raw is List) {
        setState(() {
          _serverResults = raw.whereType<Map<String, dynamic>>().toList();
        });
        if (_finished && mounted) {
          _showWinDialog();
        }
      }
    }
  }

  void _forceLeaveRoom(String tip) {
    if (!mounted) return;
    AppToast.show(context, tip);
    if (_resultDialogOpen) {
      Navigator.of(context, rootNavigator: true).pop();
      _resultDialogOpen = false;
    }
    Navigator.of(context).pop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _pauseBgmForBackground();
      case AppLifecycleState.resumed:
        _resumeBgmIfNeeded();
    }
  }

  Future<void> _pauseBgmForBackground() async {
    try {
      await _bgm?.pause();
    } catch (_) {}
  }

  Future<void> _resumeBgmIfNeeded() async {
    if (!_bgmOn || _finished || !GameSoundSettings.instance.enabled) return;
    final bgm = _bgm;
    if (bgm == null) return;
    try {
      await bgm.resume();
      if (bgm.state != PlayerState.playing) {
        await bgm.play(AssetSource('sfx/bgm.mp3'));
      }
    } catch (_) {}
  }

  /// 音效与 BGM 混音，互不抢焦点打断
  static final AudioContext _mixAudioContext = AudioContextConfig(
    focus: AudioContextConfigFocus.mixWithOthers,
  ).build();

  Future<void> _initAudio() async {
    if (!mounted) return;
    try {
      await AudioPlayer.global.setAudioContext(_mixAudioContext);
    } catch (_) {}

    try {
      final sfx = AudioPlayer();
      await sfx.setAudioContext(_mixAudioContext);
      await sfx.setPlayerMode(PlayerMode.lowLatency);
      await sfx.setReleaseMode(ReleaseMode.stop);
      await sfx.setVolume(0.7);
      if (!mounted) {
        await sfx.dispose();
        return;
      }
      _sfx = sfx;
      _sfxReady = true;
    } catch (_) {
      _sfxReady = false;
    }

    try {
      final bgm = AudioPlayer();
      await bgm.setAudioContext(_mixAudioContext);
      await bgm.setReleaseMode(ReleaseMode.loop);
      await bgm.setVolume(0.35);
      if (!mounted) {
        await bgm.dispose();
        return;
      }
      _bgm = bgm;
      if (_bgmOn && GameSoundSettings.instance.enabled) {
        await bgm.play(AssetSource('sfx/bgm.mp3'));
      }
    } catch (_) {
      _bgm = null;
    }
  }

  void _playSfx(String file) {
    if (!GameSoundSettings.instance.enabled) return;
    final player = _sfx;
    if (!_sfxReady || player == null) return;
    // 独立播放短音效，不 stop/pause BGM
    () async {
      try {
        await player.play(
          AssetSource('sfx/$file'),
          volume: 0.7,
          ctx: _mixAudioContext,
        );
      } catch (_) {}
    }();
  }

  Future<void> _toggleBgm() async {
    final next = !_bgmOn;
    // 设置里关了声音时，局内也不能单独把 BGM 打开
    if (next && !GameSoundSettings.instance.enabled) return;
    setState(() => _bgmOn = next);
    final bgm = _bgm;
    if (bgm == null) return;
    try {
      if (next) {
        await bgm.resume();
        if (bgm.state != PlayerState.playing) {
          await bgm.play(AssetSource('sfx/bgm.mp3'));
        }
      } else {
        await bgm.pause();
      }
    } catch (_) {}
  }

  static List<_MatchCard> _buildCards(List<DemoWord> source, {int? seed}) {
    final rnd = seed == null ? Random() : Random(seed);
    final words = List<DemoWord>.from(source)..shuffle(rnd);
    final selected = words.take(min(_pairCount, words.length)).toList();
    final cards = <_MatchCard>[];
    for (final w in selected) {
      cards.add(_MatchCard(
        id: '${w.en}-en',
        pairId: w.en,
        text: w.en,
        lang: _CardLang.en,
      ));
      cards.add(_MatchCard(
        id: '${w.en}-zh',
        pairId: w.en,
        text: w.zh,
        lang: _CardLang.zh,
      ));
    }
    cards.shuffle(rnd);
    return cards;
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_finished && mounted) setState(() => _seconds++);
    });
  }

  void _requestRematch() {
    if (!widget.synced || widget.roomId == null) {
      _startNewGame();
      return;
    }
    final session = widget.session;
    if (session != null) {
      session.requestRematch();
      return;
    }
    if (!_isHost) {
      AppToast.show(context, '等待房主再来一局');
      return;
    }
    GameSocketService.instance.send({
      'type': 'room.start',
      'room_id': widget.roomId,
    });
  }

  void _startNewGame() {
    setState(() {
      _cards = _buildCards(widget.words, seed: _activeSeed ?? widget.seed);
      _selectedIndex = null;
      _locked = false;
      _moves = 0;
      _seconds = 0;
      _finished = false;
      _bursts.clear();
      _reported = false;
      _serverResults = const [];
    });
    _startTimer();
  }

  Future<void> _onTap(int index) async {
    if (_locked || _finished) return;
    final card = _cards[index];
    if (card.matched || card.bursting) return;

    if (_selectedIndex == index) {
      setState(() => _selectedIndex = null);
      return;
    }

    if (_selectedIndex == null) {
      HapticFeedback.selectionClick();
      _playSfx('tap.wav');
      setState(() => _selectedIndex = index);
      return;
    }

    final firstIndex = _selectedIndex!;
    final first = _cards[firstIndex];

    if (first.lang == card.lang) {
      HapticFeedback.selectionClick();
      _playSfx('tap.wav');
      setState(() => _selectedIndex = index);
      return;
    }

    setState(() {
      _moves++;
      _selectedIndex = null;
    });

    if (first.pairId == card.pairId) {
      await _eliminatePair(firstIndex, index);
      return;
    }

    HapticFeedback.lightImpact();
    _locked = true;
    await Future<void>.delayed(const Duration(milliseconds: 180));
    if (!mounted) return;
    setState(() => _locked = false);
  }

  Future<void> _eliminatePair(int a, int b) async {
    HapticFeedback.mediumImpact();
    _playSfx('match.wav');

    setState(() {
      _cards[a].bursting = true;
      _cards[b].bursting = true;
      _bursts
        ..add(_BurstFx(id: ++_burstSeq, cardIndex: a))
        ..add(_BurstFx(id: ++_burstSeq, cardIndex: b));
    });

    await Future<void>.delayed(const Duration(milliseconds: 420));
    if (!mounted) return;

    setState(() {
      _cards[a].matched = true;
      _cards[b].matched = true;
      _cards[a].bursting = false;
      _cards[b].bursting = false;
    });

    if (_cards.every((c) => c.matched)) {
      _finished = true;
      _timer?.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (!mounted) return;
      _playSfx('win.wav');
      if (widget.synced && !_reported && widget.roomId != null) {
        _reported = true;
        final session = widget.session;
        if (session != null) {
          session.sendMatchFinish(elapsedMs: _seconds * 1000, moves: _moves);
        } else {
          GameSocketService.instance.send({
            'type': 'match.finish',
            'room_id': widget.roomId,
            'elapsed_ms': _seconds * 1000,
            'moves': _moves,
          });
        }
        final multi = widget.roomMembers.length > 1;
        if (multi) {
          AppToast.show(context, '已完赛，等待队友…');
          if (_serverResults.isNotEmpty) {
            _showWinDialog();
          }
        } else {
          // 单人房：直接结算，服务端也会立刻 room.result
          _showWinDialog();
        }
      } else {
        _showWinDialog();
      }
    }
  }

  List<_MatchResult> _buildRoomResults() {
    if (widget.synced && _serverResults.isNotEmpty) {
      final byId = {
        for (final m in widget.roomMembers) m.id: m,
      };
      final mapped = <_MatchResult>[];
      for (final row in _serverResults) {
        final uid = '${row['user_id']}';
        final member = byId[uid] ??
            RoomMember(
              id: uid,
              displayName: (row['nickname'] as String?) ?? uid,
              avatarId: (row['avatar_id'] as String?) ?? 'face_blue',
              avatarUrl: (row['avatar_url'] as String?)?.trim(),
              isHost: false,
              isLocal: false,
            );
        final ms = row['elapsed_ms'] as int? ?? 0;
        mapped.add(
          _MatchResult(
            member: member,
            seconds: max(0, (ms / 1000).round()),
            moves: row['moves'] as int? ?? 0,
          ),
        );
      }
      mapped.sort((a, b) {
        final bySec = a.seconds.compareTo(b.seconds);
        if (bySec != 0) return bySec;
        return a.moves.compareTo(b.moves);
      });
      return mapped;
    }

    final members = widget.roomMembers;
    final local = members.cast<RoomMember?>().firstWhere(
          (m) => m?.isLocal == true,
          orElse: () => members.isEmpty
              ? const RoomMember(
                  id: 'local',
                  displayName: '我',
                  avatarId: 'face_blue',
                  isHost: true,
                  isLocal: true,
                )
              : members.first,
        )!;

    final results = <_MatchResult>[
      _MatchResult(
        member: local,
        seconds: _seconds,
        moves: _moves,
      ),
    ];

    if (widget.synced) {
      return results;
    }

    final rnd = Random(local.id.hashCode ^ _seconds ^ _moves);
    for (final m in members.where((e) => !e.isLocal)) {
      // 离线演示：队友用时在本局附近浮动
      final delta = 3 + rnd.nextInt(18);
      final slower = rnd.nextBool();
      final secs = max(8, slower ? _seconds + delta : max(6, _seconds - delta));
      results.add(
        _MatchResult(
          member: m,
          seconds: secs,
          moves: max(6, _moves + rnd.nextInt(7) - 2),
        ),
      );
    }

    results.sort((a, b) {
      final byTime = a.seconds.compareTo(b.seconds);
      if (byTime != 0) return byTime;
      return a.moves.compareTo(b.moves);
    });
    return results;
  }

  void _showWinDialog() {
    if (_resultDialogOpen) return;
    final roomMode = widget.roomMembers.length > 1;
    final results = roomMode ? _buildRoomResults() : null;
    final myRank = results == null
        ? 1
        : results.indexWhere((r) => r.member.isLocal) + 1;
    final title = roomMode
        ? (myRank == 1 ? '本局第一！' : '本局结果')
        : '配对完成';

    _resultDialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 360),
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF5EC),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: const Color(0xFFF0A85C), width: 2),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFF0A85C).withValues(alpha: 0.28),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: myRank == 1
                        ? const [Color(0xFFF0B060), Color(0xFFF08A68)]
                        : const [Color(0xFFF5C78A), Color(0xFFF0A85C)],
                  ),
                ),
                child: Icon(
                  myRank == 1 ? Icons.emoji_events_rounded : Icons.check_rounded,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: GoogleFonts.nunito(
                  fontWeight: FontWeight.w900,
                  fontSize: 22,
                  color: const Color(0xFF7A4A18),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '用时 $_seconds 秒 · 操作 $_moves 次',
                textAlign: TextAlign.center,
                style: GoogleFonts.nunito(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: const Color(0xFF9A6B45),
                ),
              ),
              if (roomMode && results != null) ...[
                const SizedBox(height: 14),
                for (var i = 0; i < results.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _MatchResultRow(rank: i + 1, result: results[i]),
                ],
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _resultDialogOpen = false;
                    _requestRematch();
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.buttonPink,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    '再来一局',
                    style: GoogleFonts.nunito(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _resultDialogOpen = false;
                    Navigator.pop(context);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF7A4A18),
                    side: const BorderSide(color: Color(0xFFE8C39A), width: 1.6),
                    backgroundColor: Colors.white.withValues(alpha: 0.7),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    '返回',
                    style: GoogleFonts.nunito(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() => _resultDialogOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final rows = (_cards.length / _cols).ceil().clamp(1, 20);

    return Scaffold(
      body: _MatchScene(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF7A4A18)),
                    ),
                    Text(
                      'Matchy',
                      style: GoogleFonts.nunito(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: const Color(0xFF7A4A18),
                      ),
                    ),
                    const Spacer(),
                    _Chip(icon: Icons.timer_outlined, text: '${_seconds}s'),
                    const SizedBox(width: 8),
                    _Chip(
                      icon: _bgmOn
                          ? Icons.music_note_rounded
                          : Icons.music_off_rounded,
                      text: _bgmOn ? '音乐' : '静音',
                      muted: !_bgmOn,
                      onTap: _toggleBgm,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
                child: Text(
                  widget.wordSetTitle == null
                      ? '找出意思相同的中英文卡片'
                      : widget.wordSetTitle!,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.nunito(
                    color: const Color(0xFF9A6B45),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // 整屏均分行高，铺满可用区域（单词卡）
                      const gapX = 12.0;
                      const gapY = 12.0;
                      final cardW =
                          (constraints.maxWidth - gapX * (_cols - 1)) / _cols;
                      final rowH =
                          (constraints.maxHeight - gapY * (rows - 1)) / rows;

                      Offset centerOfIndex(int index) {
                        final col = index % _cols;
                        final row = index ~/ _cols;
                        return Offset(
                          col * (cardW + gapX) + cardW / 2,
                          row * (rowH + gapY) + rowH / 2,
                        );
                      }

                      return Stack(
                        children: [
                          Column(
                            children: [
                              for (var r = 0; r < rows; r++) ...[
                                if (r > 0) const SizedBox(height: gapY),
                                SizedBox(
                                  height: rowH,
                                  child: Row(
                                    children: [
                                      for (var c = 0; c < _cols; c++) ...[
                                        if (c > 0) const SizedBox(width: gapX),
                                        Expanded(
                                          child: Builder(
                                            builder: (_) {
                                              final index = r * _cols + c;
                                              if (index >= _cards.length) {
                                                return const SizedBox.shrink();
                                              }
                                              final card = _cards[index];
                                              return _MatchCardTile(
                                                card: card,
                                                selected:
                                                    _selectedIndex == index,
                                                accentIndex: index,
                                                onTap: () => _onTap(index),
                                              );
                                            },
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                          for (final burst in _bursts)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: _MatchBurst(
                                  key: ValueKey(burst.id),
                                  center: centerOfIndex(burst.cardIndex),
                                  onDone: () {
                                    if (!mounted) return;
                                    setState(() {
                                      _bursts.removeWhere(
                                          (e) => e.id == burst.id);
                                    });
                                  },
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 封面同款：暖橙渐变 + 软云朵 + 星星点缀
class _MatchScene extends StatelessWidget {
  const _MatchScene({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFF0A85C),
            Color(0xFFF0A85C),
            Color(0xFFFFE9C8),
            Color(0xFFFFF5EC),
          ],
          stops: [0, 0.35, 0.7, 1],
        ),
      ),
      child: Stack(
        children: [
          const Positioned(top: 40, left: -30, child: _Cloud(size: 120, color: Color(0xFFFFE8F2))),
          const Positioned(top: 90, right: -40, child: _Cloud(size: 140, color: Color(0xFFFFE8F2))),
          const Positioned(top: 180, left: 40, child: _Cloud(size: 90, color: Color(0xFFFFE9C8))),
          const Positioned(bottom: 120, right: -20, child: _Cloud(size: 110, color: Color(0xFFE8C8FF))),
          const Positioned(bottom: 60, left: -25, child: _Cloud(size: 100, color: Color(0xFFFFEDE0))),
          const Positioned(top: 130, left: 24, child: _Twinkle(color: Color(0xFFFFE9C8))),
          const Positioned(top: 160, right: 36, child: _Twinkle(color: Colors.white, size: 10)),
          const Positioned(bottom: 180, left: 60, child: _Twinkle(color: Color(0xFFFFE8F2), size: 8)),
          const Positioned(bottom: 90, right: 48, child: _Twinkle(color: Color(0xFFFFE9C8), size: 12)),
          // 角落小装饰：恐龙感色块 + 路牌感色块（不挡操作）
          Positioned(
            left: 10,
            bottom: 18,
            child: Opacity(
              opacity: 0.9,
              child: Text('🦕', style: TextStyle(fontSize: 34, shadows: [
                Shadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 6, offset: Offset(0, 2)),
              ])),
            ),
          ),
          Positioned(
            right: 14,
            bottom: 22,
            child: Transform.rotate(
              angle: 0.12,
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: const Color(0xFFF07A9F),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.1),
                      blurRadius: 6,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: const Text('♥', style: TextStyle(color: Colors.white, fontSize: 16)),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _Cloud extends StatelessWidget {
  const _Cloud({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size * 0.62,
      child: Stack(
        children: [
          Positioned(
            left: size * 0.18,
            bottom: 0,
            child: _puff(size * 0.55, color.withValues(alpha: 0.55)),
          ),
          Positioned(
            left: 0,
            bottom: size * 0.08,
            child: _puff(size * 0.42, color.withValues(alpha: 0.5)),
          ),
          Positioned(
            right: 0,
            bottom: size * 0.06,
            child: _puff(size * 0.48, color.withValues(alpha: 0.48)),
          ),
          Positioned(
            left: size * 0.28,
            top: 0,
            child: _puff(size * 0.4, color.withValues(alpha: 0.45)),
          ),
        ],
      ),
    );
  }

  Widget _puff(double d, Color c) {
    return Container(
      width: d,
      height: d,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
    );
  }
}

class _Twinkle extends StatelessWidget {
  const _Twinkle({required this.color, this.size = 14});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Icon(Icons.star_rounded, size: size, color: color.withValues(alpha: 0.85));
  }
}

class _MatchCardTile extends StatelessWidget {
  const _MatchCardTile({
    required this.card,
    required this.selected,
    required this.accentIndex,
    required this.onTap,
  });

  final _MatchCard card;
  final bool selected;
  final int accentIndex;
  final VoidCallback onTap;

  /// 未选：封面彩边（不含青绿，青绿只给选中）
  static const _borderColors = <Color>[
    Color(0xFFF0A85C), // 橙
    Color(0xFFF07A9F), // 粉
    Color(0xFF6EC8FF), // 蓝
    Color(0xFFC4A8F0), // 紫
    Color(0xFFFFE9C8), // 黄
    Color(0xFF7ED957), // 绿
  ];

  static const _borderDark = <Color>[
    Color(0xFFE87828),
    Color(0xFFE85A9A),
    Color(0xFF3BA8E8),
    Color(0xFF8E6AE0),
    Color(0xFFE8B040),
    Color(0xFF52B83A),
  ];

  /// 选中专用色：青绿，未选卡绝不使用
  static const _selectedBorder = Color(0xFF4EBEB2);
  static const _selectedBorderDeep = Color(0xFF1A9E92);
  static const _selectedFace = Color(0xFFE6F8EF);
  static const _selectedGlow = Color(0xFF5EEAD4);

  static double _cardFontSize(_MatchCard card) {
    final len = card.text.length;
    if (len > 18) return 16;
    if (len > 12) return 18;
    if (len > 8) return 20;
    return card.lang == _CardLang.en ? 22 : 23;
  }

  @override
  Widget build(BuildContext context) {
    final gone = card.matched;
    final i = accentIndex % _borderColors.length;
    final border = selected ? _selectedBorder : _borderColors[i];
    final borderDeep = selected ? _selectedBorderDeep : _borderDark[i];
    final face = selected ? _selectedFace : const Color(0xFFFFF5EC);
    const ink = Color(0xFF5C4033);

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: gone ? 0 : 1,
      child: IgnorePointer(
        ignoring: gone || card.bursting,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          scale: card.bursting ? 0.2 : (selected ? 1.07 : 1),
          child: GestureDetector(
            onTap: onTap,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                boxShadow: [
                  BoxShadow(
                    color: border.withValues(alpha: selected ? 0.6 : 0.32),
                    blurRadius: selected ? 22 : 12,
                    offset: const Offset(0, 7),
                  ),
                  if (selected)
                    BoxShadow(
                      color: _selectedGlow.withValues(alpha: 0.55),
                      blurRadius: 26,
                      spreadRadius: 2,
                    ),
                ],
              ),
              child: CustomPaint(
                painter: _CoverCardPainter(
                  border: border,
                  borderDeep: borderDeep,
                  face: face,
                  selected: selected,
                ),
                // 内边距对齐彩边厚度，字落在米色芯里，贴边也不要紧（可省略号）
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final borderInset =
                        constraints.biggest.shortestSide * 0.11;
                    final pad = borderInset + 8;
                    return Padding(
                      padding: EdgeInsets.all(pad),
                      child: Center(
                        child: Text(
                          card.text,
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.nunito(
                            fontSize: _cardFontSize(card),
                            fontWeight: FontWeight.w800,
                            color: ink,
                            height: 1.2,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 封面卡面：外圈彩边 → 浅亮边 → 虚线缝 → 米白芯
class _CoverCardPainter extends CustomPainter {
  _CoverCardPainter({
    required this.border,
    required this.borderDeep,
    required this.face,
    required this.selected,
  });

  final Color border;
  final Color borderDeep;
  final Color face;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(26),
    );

    // 外框立体渐变
    final borderPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(border, Colors.white, 0.22)!,
          border,
          borderDeep,
        ],
        stops: const [0, 0.45, 1],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(r, borderPaint);

    // 内芯（厚边 ≈ 11%）
    final inset = size.shortestSide * 0.11;
    final inner = RRect.fromRectAndRadius(
      Rect.fromLTWH(inset, inset, size.width - inset * 2, size.height - inset * 2),
      Radius.circular(18),
    );
    canvas.drawRRect(
      inner,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(face, Colors.white, 0.35)!,
            face,
            Color.lerp(face, const Color(0xFFE8D4B8), 0.35)!,
          ],
        ).createShader(inner.outerRect),
    );

    // 内芯轻微内阴影感：顶亮底略深描边
    canvas.drawRRect(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Colors.white.withValues(alpha: 0.7),
    );

    // 虚线缝线（封面关键特征）
    final stitchInset = inset * 0.55;
    final stitch = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        stitchInset,
        stitchInset,
        size.width - stitchInset * 2,
        size.height - stitchInset * 2,
      ),
      const Radius.circular(21),
    );
    final stitchPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = selected ? 2.2 : 1.6
      ..color = borderDeep.withValues(alpha: selected ? 0.85 : 0.55)
      ..strokeCap = StrokeCap.round;
    if (selected) {
      // 选中：实线缝，和未选虚线一眼能分
      canvas.drawRRect(stitch, stitchPaint);
    } else {
      _drawDashedRRect(canvas, stitch, stitchPaint, dash: 5, gap: 4.5);
    }

    // 选中：青绿内圈，绝不和未选彩边撞色
    if (selected) {
      canvas.drawRRect(
        inner.deflate(2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..color = const Color(0xFF4EBEB2).withValues(alpha: 0.7),
      );
    }
  }

  void _drawDashedRRect(
    Canvas canvas,
    RRect rrect,
    Paint paint, {
    required double dash,
    required double gap,
  }) {
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      var draw = true;
      while (dist < metric.length) {
        final len = draw ? dash : gap;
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
  bool shouldRepaint(covariant _CoverCardPainter oldDelegate) {
    return oldDelegate.border != border ||
        oldDelegate.borderDeep != borderDeep ||
        oldDelegate.selected != selected;
  }
}

class _MatchBurst extends StatefulWidget {
  const _MatchBurst({
    super.key,
    required this.center,
    required this.onDone,
  });

  final Offset center;
  final VoidCallback onDone;

  @override
  State<_MatchBurst> createState() => _MatchBurstState();
}

enum _ParticleKind { dot, spark, heart }

class _MatchBurstState extends State<_MatchBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final List<_Particle> _particles;

  @override
  void initState() {
    super.initState();
    final rnd = Random();
    const colors = [
      Color(0xFFF0A85C),
      Color(0xFFF07A9F),
      Color(0xFFC4A8F0),
      Color(0xFFFFE9C8),
      Color(0xFFC4A8F0),
      Color(0xFFF07A9F),
    ];
    _particles = List.generate(18, (i) {
      final angle = (i / 18) * pi * 2 + rnd.nextDouble() * 0.35;
      final kind = switch (i % 5) {
        0 => _ParticleKind.heart,
        1 || 2 => _ParticleKind.spark,
        _ => _ParticleKind.dot,
      };
      return _Particle(
        angle: angle,
        speed: 42 + rnd.nextDouble() * 58,
        size: kind == _ParticleKind.heart
            ? 7 + rnd.nextDouble() * 3
            : 3.5 + rnd.nextDouble() * 4.5,
        color: colors[i % colors.length],
        kind: kind,
        spin: (rnd.nextDouble() - 0.5) * 2.2,
      );
    });
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    );
    _ctrl.forward().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final raw = _ctrl.value;
        final t = Curves.easeOutCubic.transform(raw);
        return CustomPaint(
          painter: _BurstPainter(
            center: widget.center,
            progress: t,
            raw: raw,
            particles: _particles,
          ),
        );
      },
    );
  }
}

class _Particle {
  _Particle({
    required this.angle,
    required this.speed,
    required this.size,
    required this.color,
    required this.kind,
    required this.spin,
  });
  final double angle;
  final double speed;
  final double size;
  final Color color;
  final _ParticleKind kind;
  final double spin;
}

class _BurstPainter extends CustomPainter {
  _BurstPainter({
    required this.center,
    required this.progress,
    required this.raw,
    required this.particles,
  });

  final Offset center;
  final double progress;
  final double raw;
  final List<_Particle> particles;

  @override
  void paint(Canvas canvas, Size size) {
    final fade = (1 - Curves.easeIn.transform(progress)).clamp(0.0, 1.0);

    // 中心柔光：替代原来的叉号，做配对成功的“爆点”
    final bloom = Paint()
      ..color = const Color(0xFFFFE9C8).withValues(alpha: 0.55 * fade)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
    canvas.drawCircle(center, 10 + 28 * progress, bloom);

    final core = Paint()
      ..color = Colors.white.withValues(alpha: 0.85 * (1 - progress).clamp(0.0, 1.0));
    canvas.drawCircle(center, 6 * (1 - progress * 0.7), core);

    // 扩散光环
    final ringFade = (1 - progress).clamp(0.0, 1.0);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2 * ringFade
      ..color = const Color(0xFFF07A9F).withValues(alpha: 0.65 * ringFade);
    canvas.drawCircle(center, 12 + 46 * progress, ring);

    final ring2 = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4 * ringFade
      ..color = const Color(0xFFFFE9C8).withValues(alpha: 0.4 * ringFade);
    canvas.drawCircle(center, 8 + 34 * progress, ring2);

    for (final p in particles) {
      final dist = p.speed * progress;
      final gravity = 18 * progress * progress;
      final pos = center + Offset(
        cos(p.angle) * dist,
        sin(p.angle) * dist + gravity,
      );
      final alpha = fade;
      final s = p.size * (1 - progress * 0.25);

      switch (p.kind) {
        case _ParticleKind.dot:
          canvas.drawCircle(
            pos,
            s,
            Paint()..color = p.color.withValues(alpha: alpha),
          );
        case _ParticleKind.spark:
          _drawSpark(canvas, pos, s, p.color.withValues(alpha: alpha), p.spin * progress);
        case _ParticleKind.heart:
          _drawHeart(canvas, pos, s, p.color.withValues(alpha: alpha * 0.95));
      }
    }
  }

  void _drawSpark(Canvas canvas, Offset c, double s, Color color, double rot) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(rot);
    final paint = Paint()
      ..color = color
      ..strokeWidth = max(1.2, s * 0.35)
      ..strokeCap = StrokeCap.round;
    // 小菱形闪光，不是十字叉号那种硬图标
    final path = Path()
      ..moveTo(0, -s)
      ..lineTo(s * 0.45, 0)
      ..lineTo(0, s)
      ..lineTo(-s * 0.45, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawLine(Offset(-s * 0.15, 0), Offset(s * 0.15, 0), paint);
    canvas.restore();
  }

  void _drawHeart(Canvas canvas, Offset c, double s, Color color) {
    final path = Path()
      ..moveTo(c.dx, c.dy + s * 0.35)
      ..cubicTo(
        c.dx - s * 1.1,
        c.dy - s * 0.15,
        c.dx - s * 0.55,
        c.dy - s * 0.95,
        c.dx,
        c.dy - s * 0.35,
      )
      ..cubicTo(
        c.dx + s * 0.55,
        c.dy - s * 0.95,
        c.dx + s * 1.1,
        c.dy - s * 0.15,
        c.dx,
        c.dy + s * 0.35,
      );
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _BurstPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.raw != raw;
  }
}

class _MatchResult {
  const _MatchResult({
    required this.member,
    required this.seconds,
    required this.moves,
  });

  final RoomMember member;
  final int seconds;
  final int moves;
}

class _MatchResultRow extends StatelessWidget {
  const _MatchResultRow({required this.rank, required this.result});

  final int rank;
  final _MatchResult result;

  @override
  Widget build(BuildContext context) {
    final mine = result.member.isLocal;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: mine ? const Color(0xFFFFEDE0) : const Color(0xFFEAF2FF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text(
              '#$rank',
              style: GoogleFonts.nunito(
                fontWeight: FontWeight.w900,
                color: rank == 1 ? const Color(0xFFF07A9F) : const Color(0xFF7A4A18),
              ),
            ),
          ),
          Expanded(
            child: Text(
              mine ? '${result.member.displayName}（我）' : result.member.displayName,
              style: GoogleFonts.nunito(fontWeight: FontWeight.w800),
            ),
          ),
          Text(
            '${result.seconds}s',
            style: GoogleFonts.nunito(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.icon,
    required this.text,
    this.onTap,
    this.muted = false,
  });

  final IconData icon;
  final String text;
  final VoidCallback? onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final iconColor = muted ? const Color(0xFFB08968) : const Color(0xFFF07A9F);
    final textColor = muted ? const Color(0xFFB08968) : const Color(0xFF7A4A18);

    final child = Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFF0A85C)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFF0A85C).withValues(alpha: 0.18),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 16, color: iconColor),
          const SizedBox(width: 4),
          Text(
            text,
            style: GoogleFonts.nunito(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              height: 1,
              color: textColor,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return child;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: child,
      ),
    );
  }
}
