import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../data/demo_words.dart';
import '../../models/online_user.dart';
import '../../services/game_session.dart';
import '../../services/game_socket_service.dart';
import '../../services/game_sound_settings.dart';
import '../../theme/app_theme.dart';
import '../../utils/orientation_lock.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/blast_ship_view.dart';

class BlastGamePage extends StatefulWidget {
  const BlastGamePage({
    super.key,
    required this.words,
    this.wordSetTitle,
    this.waveWordCount = 8,
    this.roomMembers = const [],
    this.roundSeconds = 60,
    this.roomId,
    this.seed,
    this.synced = false,
    this.initialBlastState,
    this.session,
  });

  final List<DemoWord> words;
  final String? wordSetTitle;
  final int waveWordCount;
  final List<RoomMember> roomMembers;
  final int roundSeconds;
  final String? roomId;
  final int? seed;
  final bool synced;
  final Map<String, dynamic>? initialBlastState;
  final GameSession? session;

  @override
  State<BlastGamePage> createState() => _BlastGamePageState();
}

class _WordTarget {
  _WordTarget({
    required this.id,
    required this.text,
    required this.isCorrect,
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    this.entering = false,
    this.opacity = 1,
  });

  final String id;
  final String text;
  bool isCorrect;
  double x;
  double y;
  double vx;
  double vy;
  bool dead = false;
  bool exiting = false;
  bool entering;
  double opacity;
  String? claimedBy;
  /// 命中边框闪色：null 无闪；true 绿 / false 红
  bool? flashCorrect;
  double flashT = 0;
}

class _Bullet {
  _Bullet({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.angle,
    required this.targetId,
    required this.ownerId,
    required this.expectCorrect,
  });

  double x;
  double y;
  double vx;
  double vy;
  /// 尖端朝飞行方向（0 = 朝上）
  double angle;
  final String targetId;
  final String ownerId;
  /// 开火瞬间该目标是否正确词（联机音效跟子弹走；被抢走后可改成 false）
  bool expectCorrect;
  bool dead = false;
  bool sfxPlayed = false;
  /// 服务端判定被抢走，撞击时播提示音而不是命中音
  bool rejected = false;
}

class _PlayerScore {
  _PlayerScore({required this.member});

  final RoomMember member;
  int points = 0;
  int hits = 0;
  int misses = 0;
}

/// 加减分飘字
class _ScorePop {
  _ScorePop({
    required this.x,
    required this.y,
    required this.delta,
    this.t = 0,
  });

  double x;
  double y;
  final int delta;
  double t;
}

/// 打对后的爆炸特效
class _BoomFx {
  _BoomFx({
    required this.x,
    required this.y,
    required this.seed,
  });

  final double x;
  final double y;
  final int seed;
  double t = 0; // 0 → 1
}

class _BlastGamePageState extends State<BlastGamePage> {
  static const _tick = Duration(milliseconds: 16);
  static const _shipY = 0.88;
  static const _playTop = 0.16;
  static const _playBottom = 0.76;
  static const _targetSize = 112.0;

  final _random = Random();
  Timer? _loop;
  Timer? _countdown;
  Timer? _botTimer;
  Timer? _introTimer;
  Size _world = Size.zero;

  final List<_WordTarget> _targets = [];
  final List<_Bullet> _bullets = [];
  final List<_ScorePop> _scorePops = [];
  final List<_BoomFx> _booms = [];
  late final Map<String, _PlayerScore> _scores;

  static const _hitPoints = 5;
  static const _missPoints = 2;
  /// 子弹每 tick 飞行像素速度（约 16ms/tick）
  static const _bulletSpeedPx = 26.0;
  static const _asteroidAsset = 'assets/games/blast/asteroid.png';

  DemoWord? _prompt;
  int _secondsLeft = 60;
  /// 开局前倒计时：>0 准备中，0 已开打
  int _introLeft = 3;
  bool _gameOver = false;
  bool _ready = false;
  bool _exiting = false;
  int _round = 1;
  int _spawnSeq = 0;
  Map<String, dynamic>? _latestBlastState;
  var _resultDialogOpen = false;

  bool get _isHost {
    final session = widget.session;
    if (session != null) return session.isHost;
    for (final m in widget.roomMembers) {
      if (m.isLocal) return m.isHost;
    }
    return true;
  }

  bool get _inIntro => _introLeft > 0;
  /// 每位玩家枪口朝向（0 = 朝上）
  final Map<String, double> _barrelAngles = {};

  /// 固定音效池：连打复用；忙的槽位直接丢音，禁止排队（排队会卡死并延迟响）
  static const _sfxPoolSize = 3;
  final List<AudioPlayer> _sfxPool = [];
  final List<bool> _sfxBusy = List<bool>.filled(_sfxPoolSize, false);
  var _sfxPoolIndex = 0;
  AudioPlayer? _bgm;
  bool _sfxReady = false;
  late bool _bgmOn;
  /// 退出/重建音频时递增，作废进行中的 play
  int _audioEpoch = 0;

  static final AudioContext _mixAudioContext = AudioContextConfig(
    focus: AudioContextConfigFocus.mixWithOthers,
  ).build();

  String get _localId {
    for (final m in widget.roomMembers) {
      if (m.isLocal) return m.id;
    }
    return 'local';
  }

  List<RoomMember> get _players {
    if (widget.roomMembers.isNotEmpty) return widget.roomMembers;
    return const [
      RoomMember(
        id: 'local',
        displayName: '我',
        avatarId: 'face_blue',
        isHost: true,
        isLocal: true,
      ),
    ];
  }

  @override
  void initState() {
    super.initState();
    _bgmOn = GameSoundSettings.instance.enabled;
    _secondsLeft = widget.roundSeconds;
    _scores = {
      for (final m in _players) m.id: _PlayerScore(member: m),
    };
    OrientationLock.toLandscape();
    GameSoundSettings.instance.addListener(_onSoundSettingsChanged);
    if (widget.session != null) {
      widget.session!.addGameHandler(_onSessionEvent);
      final initial = widget.initialBlastState;
      _latestBlastState = initial;
      if (initial != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _applyBlastState(initial);
        });
      }
    } else if (widget.synced) {
      GameSocketService.instance.addHandler(_onSocket);
      final initial = widget.initialBlastState;
      _latestBlastState = initial;
      if (initial != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _applyBlastState(initial);
        });
      }
    }
    // 等横屏尺寸稳定后再开 tick，避免 0 宽高取模把界面卡死
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tryStartLoops();
      _initAudio();
    });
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
      final blast = msg['blast'] ?? widget.session?.lastBlastState;
      if (blast is Map<String, dynamic>) {
        _latestBlastState = blast;
      }
      if (_resultDialogOpen && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        _resultDialogOpen = false;
      }
      _restart();
      return;
    }
    if (type == 'blast.shot_reject' &&
        (msg['room_id'] as String?) == widget.roomId) {
      _onShotRejected(msg);
      return;
    }
    if (type == 'blast.state' && (msg['room_id'] as String?) == widget.roomId) {
      _applyBlastState(msg);
      return;
    }
    if (type == 'room.result' &&
        (msg['room_id'] as String?) == widget.roomId &&
        (msg['game_key'] as String?) == 'blast') {
      _applyServerResults(msg['results']);
    }
  }

  void _onShotRejected(Map<String, dynamic> msg) {
    final wordId = msg['word_id'] as String? ?? '';
    final reason = msg['reason'] as String? ?? 'taken';
    if (wordId.isNotEmpty) {
      for (final b in _bullets) {
        if (b.targetId == wordId && b.ownerId == _localId && !b.dead) {
          b.expectCorrect = false;
          b.rejected = true;
        }
      }
    }
    if (!mounted || _exiting) return;
    AppToast.show(
      context,
      reason == 'taken' ? '慢了一步，被抢走了' : '没有打中',
    );
    // 若子弹已结束还没播撞击音，立刻补一声提示
    final stillFlying = _bullets.any(
      (b) => b.targetId == wordId && b.ownerId == _localId && !b.dead,
    );
    if (!stillFlying) {
      _playSfx('blast_miss.mp3');
    }
  }

  Future<void> _forceLeaveRoom(String tip) async {
    if (!mounted || _exiting) return;
    AppToast.show(context, tip);
    if (_resultDialogOpen) {
      Navigator.of(context, rootNavigator: true).pop();
      _resultDialogOpen = false;
    }
    await _exit();
  }

  void _applyServerResults(dynamic raw) {
    if (raw is! List) return;
    for (final row in raw.whereType<Map<String, dynamic>>()) {
      final uid = '${row['user_id']}';
      final score = _scores[uid];
      if (score == null) continue;
      score.points = row['points'] as int? ?? score.points;
      score.hits = row['hits'] as int? ?? score.hits;
      score.misses = row['misses'] as int? ?? score.misses;
    }
    if (!_gameOver) {
      _gameOver = true;
      _countdown?.cancel();
      _botTimer?.cancel();
      _loop?.cancel();
    }
    if (mounted) setState(() {});
    // 复用现有结算弹窗路径
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showResultDialog();
    });
  }

  void _applyBlastState(Map<String, dynamic> state) {
    _latestBlastState = state;
    // intro 期间仍显示整局时长，避免把服务器预留的 3 秒倒计时算进剩余时间
    final endsAt = state['ends_at'];
    if (endsAt is num && !_inIntro) {
      final left = (endsAt.toDouble() - DateTime.now().millisecondsSinceEpoch / 1000)
          .floor();
      _secondsLeft = left.clamp(0, widget.roundSeconds);
    }
    final scores = state['scores'];
    if (scores is Map) {
      scores.forEach((key, value) {
        final id = '$key';
        final score = _scores[id];
        if (score == null || value is! Map) return;
        score.points = value['points'] as int? ?? score.points;
        score.hits = value['hits'] as int? ?? score.hits;
        score.misses = value['misses'] as int? ?? score.misses;
      });
    }
    final promptZh = (state['prompt_zh'] as String?)?.trim() ?? '';
    final promptId = state['prompt_id'] as String?;

    // 先记下 last_shot 目标坐标，再同步 active；否则命中词已被移除，爆炸/飘分会丢
    final last = state['last_shot'];
    _WordTarget? shotTarget;
    double? shotX;
    double? shotY;
    if (last is Map<String, dynamic>) {
      final wordId = last['word_id'] as String? ?? '';
      for (final t in _targets) {
        if (t.id == wordId) {
          shotTarget = t;
          shotX = t.x;
          shotY = t.y;
          break;
        }
      }
    }

    final active = state['active'];
    if (active is List) {
      final nextIds = <String>{};
      for (final item in active.whereType<Map<String, dynamic>>()) {
        final id = (item['id'] as String?) ?? '';
        final en = (item['en'] as String?) ?? '';
        if (id.isEmpty || en.isEmpty) continue;
        nextIds.add(id);
        _WordTarget? existing;
        for (final t in _targets) {
          if (t.id == id) {
            existing = t;
            break;
          }
        }
        if (existing == null) {
          final pos = _pickFreeSpawnPos(
            avoidX: shotX,
            avoidY: shotY,
          );
          _targets.add(
            _WordTarget(
              id: id,
              text: en,
              isCorrect: id == promptId,
              x: pos.x,
              y: pos.y,
              vx: (_random.nextDouble() - 0.5) * 0.004,
              vy: (_random.nextDouble() - 0.5) * 0.004,
              entering: true,
              opacity: 0,
            ),
          );
        } else {
          existing.isCorrect = id == promptId;
          existing.claimedBy = null;
        }
      }
      for (final t in _targets) {
        if (!nextIds.contains(t.id) && !t.dead) {
          t.dead = true;
        }
      }
      _targets.removeWhere((t) => t.dead && !nextIds.contains(t.id));
    }
    if (promptZh.isNotEmpty) {
      _prompt = DemoWord(en: promptId ?? '', zh: promptZh);
    }
    if (last is Map<String, dynamic>) {
      final correct = last['correct'] as bool? ?? false;
      final delta = last['delta'] as int? ?? 0;
      final shooterId = '${last['user_id'] ?? ''}';
      final fromLocal = shooterId == _localId;
      // 本地射击音效改由子弹撞击时播放；这里只给队友的命中补听感
      if (!fromLocal) {
        _playSfx(correct ? 'blast_hit.mp3' : 'blast_miss.mp3');
      }
      if (correct) {
        if (shotX != null && shotY != null) {
          _booms.add(
            _BoomFx(x: shotX, y: shotY, seed: _random.nextInt(1 << 20)),
          );
          _scorePops.add(
            _ScorePop(x: shotX, y: shotY, delta: delta, t: -0.12),
          );
        }
      } else {
        if (shotTarget != null && !shotTarget.dead) {
          shotTarget.flashCorrect = false;
          shotTarget.flashT = 0;
          _scorePops.add(
            _ScorePop(
              x: shotTarget.x,
              y: shotTarget.y,
              delta: delta,
              t: -0.28,
            ),
          );
        } else if (shotX != null && shotY != null) {
          _scorePops.add(
            _ScorePop(x: shotX, y: shotY, delta: delta, t: -0.28),
          );
        }
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _initAudio() async {
    final epoch = _audioEpoch;
    if (!mounted || _exiting) return;
    try {
      await AudioPlayer.global.setAudioContext(_mixAudioContext);
    } catch (_) {}
    if (!mounted || _exiting || epoch != _audioEpoch) return;

    try {
      final pool = <AudioPlayer>[];
      for (var i = 0; i < _sfxPoolSize; i++) {
        final sfx = AudioPlayer();
        await sfx.setAudioContext(_mixAudioContext);
        // 不用 lowLatency：连点时更容易把原生播放器打进排队卡死
        await sfx.setReleaseMode(ReleaseMode.stop);
        await sfx.setVolume(0.8);
        pool.add(sfx);
        if (!mounted || _exiting || epoch != _audioEpoch) {
          for (final p in pool) {
            try {
              await p.dispose();
            } catch (_) {}
          }
          return;
        }
      }
      _sfxPool
        ..clear()
        ..addAll(pool);
      for (var i = 0; i < _sfxBusy.length; i++) {
        _sfxBusy[i] = false;
      }
      _sfxPoolIndex = 0;
      _sfxReady = true;
    } catch (_) {
      _sfxReady = false;
    }

    try {
      final bgm = AudioPlayer();
      await bgm.setAudioContext(_mixAudioContext);
      await bgm.setReleaseMode(ReleaseMode.loop);
      await bgm.setVolume(0.32);
      if (!mounted || _exiting || epoch != _audioEpoch) {
        await bgm.dispose();
        return;
      }
      _bgm = bgm;
      if (_bgmOn && GameSoundSettings.instance.enabled) {
        await bgm.play(AssetSource('sfx/blast_bgm.ogg'));
        if (!mounted || _exiting || epoch != _audioEpoch) {
          try {
            await bgm.stop();
          } catch (_) {}
          try {
            await bgm.dispose();
          } catch (_) {}
          if (identical(_bgm, bgm)) _bgm = null;
        }
      }
    } catch (_) {
      _bgm = null;
    }
  }

  void _playSfx(String file) {
    if (!GameSoundSettings.instance.enabled) return;
    if (_exiting || !_sfxReady || _sfxPool.isEmpty) return;
    final epoch = _audioEpoch;
    // 找空闲槽；全忙就丢弃这一声，绝不往原生层堆队列
    var slot = -1;
    for (var i = 0; i < _sfxPool.length; i++) {
      final idx = (_sfxPoolIndex + i) % _sfxPool.length;
      if (!_sfxBusy[idx]) {
        slot = idx;
        break;
      }
    }
    if (slot < 0) return;
    _sfxPoolIndex = slot + 1;
    _sfxBusy[slot] = true;
    final player = _sfxPool[slot];
    () async {
      try {
        if (_exiting || epoch != _audioEpoch) return;
        await player.play(
          AssetSource('sfx/$file'),
          volume: 0.8,
          ctx: _mixAudioContext,
        );
      } catch (_) {
      } finally {
        if (slot < _sfxBusy.length && epoch == _audioEpoch) {
          _sfxBusy[slot] = false;
        }
      }
    }();
  }

  Future<void> _toggleBgm() async {
    final next = !_bgmOn;
    if (next && !GameSoundSettings.instance.enabled) return;
    setState(() => _bgmOn = next);
    final bgm = _bgm;
    if (bgm == null) return;
    try {
      if (next) {
        await bgm.resume();
        if (bgm.state != PlayerState.playing) {
          await bgm.play(AssetSource('sfx/blast_bgm.ogg'));
        }
      } else {
        await bgm.pause();
      }
    } catch (_) {}
  }

  void _tryStartLoops() {
    if (!mounted || _ready) return;
    if (_world.width < 8 || _world.height < 8) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _tryStartLoops());
      return;
    }
    setState(() => _ready = true);
    _startIntro();
  }

  void _startIntro() {
    _loop?.cancel();
    _countdown?.cancel();
    _botTimer?.cancel();
    _introTimer?.cancel();
    setState(() {
      _introLeft = 3;
      _prompt = null;
      _targets.clear();
      _bullets.clear();
      _scorePops.clear();
      _booms.clear();
      _barrelAngles.clear();
    });
    _introTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _exiting || _gameOver) return;
      if (_introLeft <= 1) {
        _introTimer?.cancel();
        _introTimer = null;
        _beginPlay();
      } else {
        setState(() => _introLeft -= 1);
      }
    });
  }

  void _beginPlay() {
    if (!mounted || _exiting || _gameOver) return;
    setState(() {
      _introLeft = 0;
      _secondsLeft = widget.roundSeconds;
    });
    if (widget.synced) {
      final initial = _latestBlastState ?? widget.initialBlastState;
      if (initial != null) {
        _applyBlastState(initial);
      }
    } else {
      _spawnRound();
    }
    _startLoops();
    setState(() {});
  }

  void _startLoops() {
    _loop?.cancel();
    _countdown?.cancel();
    _botTimer?.cancel();
    _loop = Timer.periodic(_tick, (_) => _onTick());
    _countdown = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_gameOver || !mounted || _inIntro) return;
      final next = _secondsLeft - 1;
      if (next <= 0) {
        setState(() => _secondsLeft = 0);
        if (!widget.synced) {
          _finishRound();
        }
      } else {
        setState(() => _secondsLeft = next);
      }
    });
    if (!widget.synced && _players.length > 1) {
      _botTimer = Timer.periodic(const Duration(milliseconds: 1400), (_) {
        _botTryClaim();
      });
    }
  }

  double get _radiusX {
    final w = _world.width;
    if (w < 8) return 0.06;
    return (_targetSize * 0.48) / w;
  }

  double get _radiusY {
    final h = _world.height;
    if (h < 8) return 0.08;
    return (_targetSize * 0.48) / h;
  }

  List<RoomMember> get _orderedPlayers {
    final list = List<RoomMember>.from(_players)
      ..sort((a, b) => a.seatIndex.compareTo(b.seatIndex));
    return list;
  }

  /// 多人时沿底部排开，避免重叠在中间
  double _shipXFor(RoomMember member) {
    final ordered = _orderedPlayers;
    final n = ordered.length;
    if (n <= 1) return 0.5;
    final i = ordered.indexWhere((p) => p.id == member.id);
    final idx = i < 0 ? 0 : i;
    return 0.16 + 0.68 * idx / (n - 1);
  }

  double _shipXForId(String memberId) {
    for (final m in _players) {
      if (m.id == memberId) return _shipXFor(m);
    }
    return 0.5;
  }

  double _shipSizeForCount() => _orderedPlayers.length >= 3 ? 78 : 88;

  /// 枪口在归一化坐标中的位置（随炮管角度旋转）
  ({double x, double y}) _muzzleOf(String ownerId) {
    final w = _world.width < 8 ? 800.0 : _world.width;
    final h = _world.height < 8 ? 400.0 : _world.height;
    final size = _shipSizeForCount();
    final sx = _shipXForId(ownerId);
    final sy = _shipY;
    final angle = _barrelAngles[ownerId] ?? 0;
    // 枪头在未旋转时位于船体中心正上方约 size/2 处
    final muzzleLen = size * 0.5;
    final tipX = sx * w + sin(angle) * muzzleLen;
    final tipY = sy * h - cos(angle) * muzzleLen;
    return (x: tipX / w, y: tipY / h);
  }

  void _aimBarrelAt(String ownerId, double tx, double ty) {
    final sx = _shipXForId(ownerId);
    final w = _world.width < 8 ? 800.0 : _world.width;
    final h = _world.height < 8 ? 400.0 : _world.height;
    // 按像素方向瞄准，避免横屏下看起来总是竖直
    _barrelAngles[ownerId] = atan2((tx - sx) * w, (_shipY - ty) * h);
  }

  @override
  void dispose() {
    GameSoundSettings.instance.removeListener(_onSoundSettingsChanged);
    if (widget.session != null) {
      widget.session!.removeGameHandler(_onSessionEvent);
    } else if (widget.synced) {
      GameSocketService.instance.removeHandler(_onSocket);
    }
    _loop?.cancel();
    _countdown?.cancel();
    _botTimer?.cancel();
    _introTimer?.cancel();
    _killAudio();
    super.dispose();
  }

  void _cancelGameTimers() {
    _loop?.cancel();
    _countdown?.cancel();
    _botTimer?.cancel();
    _introTimer?.cancel();
    _loop = null;
    _countdown = null;
    _botTimer = null;
    _introTimer = null;
  }

  /// 立刻静音并作废进行中的 play；dispose 延后，避免和排队中的 play 死锁
  void _killAudio() {
    _audioEpoch++;
    _sfxReady = false;
    final pool = List<AudioPlayer>.of(_sfxPool);
    final bgm = _bgm;
    _sfxPool.clear();
    _bgm = null;
    for (var i = 0; i < _sfxBusy.length; i++) {
      _sfxBusy[i] = false;
    }
    // 先把音量打到 0，退出后即使延迟回调也不会再出声
    for (final sfx in pool) {
      try {
        sfx.setVolume(0);
      } catch (_) {}
    }
    try {
      bgm?.setVolume(0);
    } catch (_) {}
    scheduleMicrotask(() {
      for (final sfx in pool) {
        try {
          sfx.stop();
        } catch (_) {}
        try {
          sfx.dispose();
        } catch (_) {}
      }
      try {
        bgm?.stop();
      } catch (_) {}
      try {
        bgm?.dispose();
      } catch (_) {}
    });
  }

  double _randomSpeed() => 0.0007 + _random.nextDouble() * 0.0009;

  _WordTarget _makeTarget({
    required DemoWord word,
    required bool isCorrect,
    required double x,
    required double y,
    bool entering = false,
  }) {
    final angle = _random.nextDouble() * pi * 2;
    final speed = _randomSpeed();
    return _WordTarget(
      id: '${_round}_${_spawnSeq++}',
      text: word.en,
      isCorrect: isCorrect,
      x: x,
      y: y,
      vx: cos(angle) * speed,
      vy: sin(angle) * speed,
      entering: entering,
      opacity: entering ? 0 : 1,
    );
  }

  DemoWord? _wordByEn(String en) {
    for (final w in widget.words) {
      if (w.en == en) return w;
    }
    return null;
  }

  double _normDist(
    double x1,
    double y1,
    double x2,
    double y2,
    double w,
    double h,
  ) {
    final dx = x1 - x2;
    final dy = (y1 - y2) * (h / w);
    return sqrt(dx * dx + dy * dy);
  }

  /// 在空位刷点：避开场上已有飞行物，也可避开刚被打掉的位置
  ({double x, double y}) _pickFreeSpawnPos({
    String? ignoreId,
    double? avoidX,
    double? avoidY,
  }) {
    final rx = _radiusX;
    final ry = _radiusY;
    final w = _world.width < 8 ? 800.0 : _world.width;
    final h = _world.height < 8 ? 400.0 : _world.height;
    final minDist = (rx + ry) * 1.25;
    final avoidDist = (rx + ry) * 3.2;
    final others = _targets
        .where((t) => !t.dead && !t.exiting && t.id != ignoreId)
        .toList();

    bool blocked(double x, double y) {
      if (avoidX != null &&
          avoidY != null &&
          _normDist(x, y, avoidX, avoidY, w, h) < avoidDist) {
        return true;
      }
      for (final o in others) {
        if (_normDist(x, y, o.x, o.y, w, h) < minDist * 2) return true;
      }
      return false;
    }

    double scoreOf(double x, double y) {
      var nearest = double.infinity;
      for (final o in others) {
        nearest = min(nearest, _normDist(x, y, o.x, o.y, w, h));
      }
      if (avoidX != null && avoidY != null) {
        nearest = min(nearest, _normDist(x, y, avoidX, avoidY, w, h));
      }
      return nearest;
    }

    for (var i = 0; i < 64; i++) {
      final x = (rx + 0.04 + _random.nextDouble() * (1 - 2 * rx - 0.08))
          .clamp(rx + 0.02, 1 - rx - 0.02);
      final y = (_playTop + ry + 0.02 +
              _random.nextDouble() * (_playBottom - _playTop - 2 * ry - 0.04))
          .clamp(_playTop + ry, _playBottom - ry);
      if (!blocked(x, y)) return (x: x, y: y);
    }

    // 兜底：离现有物体 + 旧正确位都尽量远
    var bestX = 0.5;
    var bestY = (_playTop + _playBottom) / 2;
    var bestScore = -1.0;
    for (var i = 0; i < 36; i++) {
      final x = (rx + 0.04 + _random.nextDouble() * (1 - 2 * rx - 0.08))
          .clamp(rx + 0.02, 1 - rx - 0.02);
      final y = (_playTop + ry + 0.02 +
              _random.nextDouble() * (_playBottom - _playTop - 2 * ry - 0.04))
          .clamp(_playTop + ry, _playBottom - ry);
      final s = scoreOf(x, y);
      if (s > bestScore) {
        bestScore = s;
        bestX = x;
        bestY = y;
      }
    }
    return (x: bestX, y: bestY);
  }

  void _spawnRound() {
    final pool = List<DemoWord>.from(widget.words)..shuffle(_random);
    if (pool.isEmpty) return;
    _prompt = pool.first;
    final options = <DemoWord>[_prompt!];
    for (final w in pool.skip(1)) {
      if (options.length >= min(4, widget.waveWordCount.clamp(4, 8))) break;
      options.add(w);
    }
    options.shuffle(_random);

    _targets.clear();
    _bullets.clear();
    _barrelAngles.clear();

    // 逐个找空位生成，开局全部渐入
    for (var i = 0; i < options.length; i++) {
      final w = options[i];
      final pos = _pickFreeSpawnPos();
      _targets.add(
        _makeTarget(
          word: w,
          isCorrect: w.en == _prompt!.en,
          x: pos.x,
          y: pos.y,
          entering: true,
        ),
      );
    }
  }

  /// 打对后：在远处刷一个随机新词，再从场上所有词里随机抽下一题中文
  void _replaceCorrectTarget(_WordTarget hit) {
    final alive = _targets
        .where((t) => !t.dead && !t.exiting && t.id != hit.id)
        .toList();
    final onScreen = alive.map((t) => t.text).toSet();

    final pool = List<DemoWord>.from(widget.words)..shuffle(_random);
    DemoWord? spawnWord;
    for (final w in pool) {
      if (w.en == hit.text) continue;
      if (onScreen.contains(w.en)) continue;
      spawnWord = w;
      break;
    }
    spawnWord ??= pool.firstWhere(
      (w) => w.en != hit.text,
      orElse: () => pool.first,
    );

    // 新词刷在空位，并远离刚被打掉的正确词位置
    final pos = _pickFreeSpawnPos(
      ignoreId: hit.id,
      avoidX: hit.x,
      avoidY: hit.y,
    );
    final spawned = _makeTarget(
      word: spawnWord,
      isCorrect: false,
      x: pos.x,
      y: pos.y,
      entering: true,
    );
    _targets.add(spawned);

    // 下一题从场上现存词（含新刷）里随机抽，避免「新刷出来的永远是答案」
    final candidates = <_WordTarget>[...alive, spawned];
    final pick = candidates[_random.nextInt(candidates.length)];
    final promptWord = _wordByEn(pick.text) ?? spawnWord;
    _prompt = promptWord;
    for (final t in _targets) {
      if (t.dead || t.exiting) continue;
      t.isCorrect = t.text == promptWord.en;
      t.claimedBy = null;
    }
  }

  void _bounceWalls(_WordTarget a) {
    final rx = _radiusX;
    final ry = _radiusY;
    if (a.x < rx) {
      a.x = rx;
      a.vx = a.vx.abs();
    } else if (a.x > 1 - rx) {
      a.x = 1 - rx;
      a.vx = -a.vx.abs();
    }
    if (a.y < _playTop + ry) {
      a.y = _playTop + ry;
      a.vy = a.vy.abs();
    } else if (a.y > _playBottom - ry) {
      a.y = _playBottom - ry;
      a.vy = -a.vy.abs();
    }
  }

  void _resolveCollisions() {
    final rx = _radiusX;
    final ry = _radiusY;
    // 用近似圆半径（取 xy 半径均值）做弹性碰撞
    final r = (rx + ry) * 0.5;
    // 渐入中的不参与碰撞，避免和新刷出来的叠在一起弹一下
    final alive =
        _targets.where((t) => !t.dead && !t.entering && !t.exiting).toList();
    for (var i = 0; i < alive.length; i++) {
      for (var j = i + 1; j < alive.length; j++) {
        final a = alive[i];
        final b = alive[j];
        var dx = a.x - b.x;
        var dy = (a.y - b.y) * (_world.height / _world.width);
        var dist = sqrt(dx * dx + dy * dy);
        final minDist = r * 2;
        if (dist <= 0.0001 || dist >= minDist) continue;

        // 推开重叠
        final overlap = (minDist - dist) / 2;
        dx /= dist;
        dy /= dist;
        final pushX = dx * overlap;
        final pushY = dy * overlap * (_world.width / _world.height);
        a.x += pushX;
        a.y += pushY;
        b.x -= pushX;
        b.y -= pushY;

        // 交换沿法线的速度分量（等质量弹性）
        final dvx = a.vx - b.vx;
        final dvy = a.vy - b.vy;
        final vn = dvx * dx + dvy * dy;
        if (vn > 0) continue;
        a.vx -= vn * dx;
        a.vy -= vn * dy;
        b.vx += vn * dx;
        b.vy += vn * dy;

        _bounceWalls(a);
        _bounceWalls(b);
      }
    }
  }

  void _onTick() {
    if (!_ready || _gameOver || _exiting || _inIntro) return;
    if (_world.width < 8 || _world.height < 8) return;

    for (final a in _targets) {
      if (a.dead) continue;
      if (a.exiting) {
        a.opacity = (a.opacity - 0.05).clamp(0.0, 1.0);
        if (a.opacity <= 0.02) a.dead = true;
      } else if (a.entering) {
        // 渐入期间先站住，避免一出来就被撞开；略加快，联机补词时观感更明显
        a.opacity = (a.opacity + 0.06).clamp(0.0, 1.0);
        if (a.opacity >= 0.98) {
          a.opacity = 1;
          a.entering = false;
        }
      } else {
        a.x += a.vx;
        a.y += a.vy;
        _bounceWalls(a);
      }
      if (a.flashCorrect != null) {
        a.flashT += 0.08;
        if (a.flashT >= 1) {
          a.flashCorrect = null;
          a.flashT = 0;
        }
      }
    }
    _resolveCollisions();

    final w = _world.width;
    final h = _world.height;
    for (final b in List<_Bullet>.of(_bullets)) {
      if (b.dead) continue;
      _WordTarget? target;
      for (final t in _targets) {
        if (t.id == b.targetId && !t.dead && !t.exiting) {
          target = t;
          break;
        }
      }
      if (target == null) {
        // 联机时目标可能已被服务端先消掉，仍要在「子弹结束」时补命中音效
        b.dead = true;
        _playBulletImpactSfx(b);
        continue;
      }

      // 按屏幕像素方向追踪，保证斜向射击时子弹有明显倾角
      final dxPx = (target.x - b.x) * w;
      final dyPx = (target.y - b.y) * h;
      final distPx = sqrt(dxPx * dxPx + dyPx * dyPx);
      if (distPx <= _bulletSpeedPx || distPx < 10) {
        b.x = target.x;
        b.y = target.y;
        b.dead = true;
        _resolveHit(b);
        continue;
      }
      final ux = dxPx / distPx;
      final uy = dyPx / distPx;
      b.vx = ux * _bulletSpeedPx / w;
      b.vy = uy * _bulletSpeedPx / h;
      b.x += b.vx;
      b.y += b.vy;
      b.angle = atan2(dxPx, -dyPx);
    }

    for (final pop in _scorePops) {
      pop.t += 0.045;
      if (pop.t > 0) pop.y -= 0.003;
    }
    _scorePops.removeWhere((e) => e.t >= 1);

    for (final boom in _booms) {
      boom.t += 0.055;
    }
    _booms.removeWhere((e) => e.t >= 1);

    _bullets.removeWhere((e) => e.dead);
    _targets.removeWhere((e) => e.dead);

    if (mounted) setState(() {});
  }

  void _playBulletImpactSfx(_Bullet bullet) {
    if (bullet.sfxPlayed) return;
    if (bullet.ownerId != _localId && widget.synced) return;
    bullet.sfxPlayed = true;
    if (bullet.rejected) {
      _playSfx('blast_miss.mp3');
      return;
    }
    _playSfx(bullet.expectCorrect ? 'blast_hit.mp3' : 'blast_miss.mp3');
  }

  void _resolveHit(_Bullet bullet) {
    _playBulletImpactSfx(bullet);
    if (widget.synced) {
      // 联机：分数与消词由服务端 blast.state 权威驱动；音效已在撞击时播放
      return;
    }
    _WordTarget? target;
    for (final t in _targets) {
      if (t.id == bullet.targetId) {
        target = t;
        break;
      }
    }
    if (target == null ||
        target.dead ||
        target.exiting ||
        target.entering ||
        target.claimedBy != null) {
      return;
    }

    final score = _scores[bullet.ownerId];
    if (score == null) return;

    if (target.isCorrect) {
      score.hits += 1;
      score.points += _hitPoints;
      target.claimedBy = bullet.ownerId;
      final hx = target.x;
      final hy = target.y;
      // 打对立刻消失 + 爆炸，再飘分
      target.dead = true;
      _booms.add(_BoomFx(x: hx, y: hy, seed: _random.nextInt(1 << 20)));
      _scorePops.add(
        _ScorePop(x: hx, y: hy, delta: _hitPoints, t: -0.12),
      );
      _replaceCorrectTarget(target);
      return;
    }

    // 打错：红闪 + 扣分，不消除
    target.flashCorrect = false;
    target.flashT = 0;
    score.misses += 1;
    score.points -= _missPoints;
    _scorePops.add(
      _ScorePop(x: target.x, y: target.y, delta: -_missPoints, t: -0.28),
    );
  }

  void _onTapTarget(_WordTarget target) {
    if (_gameOver ||
        _inIntro ||
        target.dead ||
        target.exiting ||
        target.entering ||
        target.claimedBy != null) {
      return;
    }
    if (_bullets.any((b) => b.ownerId == _localId && !b.dead)) return;

    if (widget.synced && widget.roomId != null) {
      final session = widget.session;
      if (session != null) {
        session.sendBlastShot(target.id);
      } else {
        GameSocketService.instance.send({
          'type': 'blast.shot',
          'room_id': widget.roomId,
          'word_id': target.id,
        });
      }
    }

    _aimBarrelAt(_localId, target.x, target.y);
    final muzzle = _muzzleOf(_localId);
    _playSfx('blast_shoot.mp3');
    _bullets.add(_makeBullet(
      fromX: muzzle.x,
      fromY: muzzle.y,
      toX: target.x,
      toY: target.y,
      targetId: target.id,
      ownerId: _localId,
      expectCorrect: target.isCorrect,
    ));
    setState(() {});
  }

  _Bullet _makeBullet({
    required double fromX,
    required double fromY,
    required double toX,
    required double toY,
    required String targetId,
    required String ownerId,
    required bool expectCorrect,
  }) {
    final w = _world.width < 8 ? 800.0 : _world.width;
    final h = _world.height < 8 ? 400.0 : _world.height;
    final dxPx = (toX - fromX) * w;
    final dyPx = (toY - fromY) * h;
    final distPx = sqrt(dxPx * dxPx + dyPx * dyPx).clamp(1.0, 100000.0);
    final ux = dxPx / distPx;
    final uy = dyPx / distPx;
    return _Bullet(
      x: fromX,
      y: fromY,
      vx: ux * _bulletSpeedPx / w,
      vy: uy * _bulletSpeedPx / h,
      angle: atan2(dxPx, -dyPx),
      targetId: targetId,
      ownerId: ownerId,
      expectCorrect: expectCorrect,
    );
  }

  void _botTryClaim() {
    if (_gameOver || !_ready || _inIntro) return;
    final bots = _players.where((p) => !p.isLocal).toList();
    if (bots.isEmpty) return;

    final alive = _targets
        .where((t) =>
            !t.dead && !t.exiting && !t.entering && t.claimedBy == null)
        .toList();
    if (alive.isEmpty) return;

    // 约 55% 概率抢正确词，其余可能点错
    final bot = bots[_random.nextInt(bots.length)];
    _WordTarget pick;
    final correct = alive.where((t) => t.isCorrect).toList();
    if (correct.isNotEmpty && _random.nextDouble() < 0.55) {
      pick = correct.first;
    } else {
      pick = alive[_random.nextInt(alive.length)];
    }

    if (_bullets.any((b) => b.targetId == pick.id && !b.dead)) return;
    if (_bullets.any((b) => b.ownerId == bot.id && !b.dead)) return;

    setState(() {
      _aimBarrelAt(bot.id, pick.x, pick.y);
      final muzzle = _muzzleOf(bot.id);
      _bullets.add(_makeBullet(
        fromX: muzzle.x,
        fromY: muzzle.y,
        toX: pick.x,
        toY: pick.y,
        targetId: pick.id,
        ownerId: bot.id,
        expectCorrect: pick.isCorrect,
      ));
    });
  }

  void _finishRound() {
    if (_gameOver) return;
    _gameOver = true;
    _loop?.cancel();
    _countdown?.cancel();
    _botTimer?.cancel();
    _introTimer?.cancel();
    _playSfx('blast_win.mp3');
    () async {
      try {
        await _bgm?.pause();
      } catch (_) {}
    }();
    _showResultDialog();
  }

  List<_PlayerScore> _rankedScores() {
    final list = _scores.values.toList()
      ..sort((a, b) {
        final byPoints = b.points.compareTo(a.points);
        if (byPoints != 0) return byPoints;
        return b.hits.compareTo(a.hits);
      });
    return list;
  }

  void _showResultDialog() {
    if (_resultDialogOpen) return;
    final ranked = _rankedScores();
    final my = _scores[_localId];
    final myRank = ranked.indexWhere((s) => s.member.id == _localId) + 1;
    final multi = ranked.length > 1;
    final title = multi
        ? (myRank == 1 ? '本局第一！' : '本局结果')
        : '时间到';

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
            color: const Color(0xFF13284F),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: const Color(0xFF3D5F9A), width: 2),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF5B84EA).withValues(alpha: 0.35),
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
                        ? const [Color(0xFFF5C78A), Color(0xFFF0A85C)]
                        : const [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
                  ),
                ),
                child: Icon(
                  myRank == 1
                      ? Icons.emoji_events_rounded
                      : Icons.rocket_launch_rounded,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 22,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${my?.points ?? 0} 分 · 打对 ${my?.hits ?? 0} · 打错 ${my?.misses ?? 0}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: Colors.white.withValues(alpha: 0.78),
                ),
              ),
              if (multi) ...[
                const SizedBox(height: 14),
                for (var i = 0; i < ranked.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _ScoreRow(rank: i + 1, score: ranked[i]),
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
                    backgroundColor: AppTheme.button,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    '再来一局',
                    style: TextStyle(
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
                  onPressed: () async {
                    Navigator.pop(ctx);
                    _resultDialogOpen = false;
                    await Future<void>.delayed(Duration.zero);
                    if (!mounted) return;
                    await _exit();
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF5B84EA), width: 1.6),
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    '返回',
                    style: TextStyle(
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

  void _requestRematch() {
    if (!widget.synced || widget.roomId == null) {
      _restart();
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

  void _restart() {
    _cancelGameTimers();
    setState(() {
      for (final s in _scores.values) {
        s.points = 0;
        s.hits = 0;
        s.misses = 0;
      }
      _secondsLeft = widget.roundSeconds;
      _gameOver = false;
      _ready = true;
      _exiting = false;
      _round = 1;
      _spawnSeq = 0;
      _barrelAngles.clear();
      _bullets.clear();
      _targets.clear();
      _scorePops.clear();
      _booms.clear();
      _prompt = null;
    });
    _startIntro();
    if (_bgmOn && GameSoundSettings.instance.enabled) {
      () async {
        try {
          final bgm = _bgm;
          if (bgm == null) return;
          await bgm.resume();
          if (bgm.state != PlayerState.playing) {
            await bgm.play(AssetSource('sfx/blast_bgm.ogg'));
          }
        } catch (_) {}
      }();
    }
  }

  Future<void> _exit() async {
    if (_exiting) return;
    _exiting = true;
    _gameOver = true;
    // 立刻停循环 + 静音；先退页，竖屏由房间页在 pop 后补锁
    _cancelGameTimers();
    _killAudio();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final local = _scores[_localId];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _exiting) return;
        _exit();
      },
      child: Scaffold(
      backgroundColor: const Color(0xFF0B1B3A),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final world = Size(constraints.maxWidth, constraints.maxHeight);
          if (world.width >= 8 && world.height >= 8) {
            _world = world;
          }
          final starsReady = _world.width >= 8 && _world.height >= 8;
          return Stack(
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xFF142B55),
                      Color(0xFF0B1B3A),
                      Color(0xFF071225),
                    ],
                  ),
                ),
                child: SizedBox.expand(),
              ),
              if (starsReady)
                ...List.generate(18, (i) {
                  final left = (i * 73) % _world.width;
                  final top = (i * 97) % _world.height;
                  return Positioned(
                    left: left,
                    top: top,
                    child: Opacity(
                      opacity: 0.35,
                      child: Container(
                        width: 2 + (i % 3).toDouble(),
                        height: 2 + (i % 3).toDouble(),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  );
                }),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 12, 0),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 44,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Row(
                              children: [
                                IconButton(
                                  onPressed: _exit,
                                  icon: const Icon(Icons.close_rounded,
                                      color: Colors.white),
                                ),
                                Text(
                                  '⏱ $_secondsLeft',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  '积分 ${local?.points ?? 0}',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                const Spacer(),
                                IconButton(
                                  tooltip: _bgmOn ? '关闭音乐' : '打开音乐',
                                  onPressed: _toggleBgm,
                                  icon: Icon(
                                    _bgmOn
                                        ? Icons.music_note_rounded
                                        : Icons.music_off_rounded,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                            // 中文释义：顶栏居中
                            IgnorePointer(
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 120),
                                child: Text(
                                  _inIntro ? '准备…' : (_prompt?.zh ?? ''),
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFFFE9C8),
                                    fontWeight: FontWeight.w900,
                                    fontSize: 22,
                                    letterSpacing: 1,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 2),
                      // 倒计时进度条
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: widget.roundSeconds <= 0
                              ? 0
                              : _secondsLeft / widget.roundSeconds,
                          minHeight: 4,
                          backgroundColor: Colors.white12,
                          color: const Color(0xFF9B7AE8),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (!_inIntro)
                for (final a in _targets.where((t) => !t.dead))
                  Positioned(
                    key: ValueKey(a.id),
                    left: a.x * _world.width - _targetSize / 2,
                    top: a.y * _world.height - _targetSize / 2,
                    child: IgnorePointer(
                      ignoring: a.exiting || a.entering,
                      child: Opacity(
                        opacity: a.opacity,
                        child: Transform.scale(
                          // 入场：从小到大 + 淡入；退场：略缩小
                          scale: a.entering
                              ? (0.55 + 0.45 * a.opacity)
                              : (a.exiting ? (0.7 + 0.3 * a.opacity) : 1),
                          child: GestureDetector(
                            onTap: () => _onTapTarget(a),
                            child: _AsteroidView(
                              text: a.text,
                              size: _targetSize,
                              flashCorrect: a.flashCorrect,
                              flashT: a.flashT,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              if (!_inIntro)
                for (final boom in _booms)
                  Positioned(
                    left: boom.x * _world.width - _targetSize * 0.85,
                    top: boom.y * _world.height - _targetSize * 0.85,
                    child: IgnorePointer(
                      child: _BoomView(
                        progress: boom.t,
                        seed: boom.seed,
                        size: _targetSize * 1.7,
                      ),
                    ),
                  ),
              if (!_inIntro)
                for (final pop in _scorePops.where((e) => e.t > 0))
                  Positioned(
                    left: pop.x * _world.width - 36,
                    top: pop.y * _world.height - 18,
                    child: IgnorePointer(
                      child: _ScorePopView(
                        delta: pop.delta,
                        progress: pop.t,
                      ),
                    ),
                  ),
              if (!_inIntro)
                for (final b in _bullets.where((e) => !e.dead))
                  Positioned(
                    left: b.x * _world.width - 8,
                    top: b.y * _world.height - 14,
                    child: Transform.rotate(
                      // 水滴默认尖朝上；angle 与舰体瞄准一致（0=朝上）
                      angle: b.angle,
                      child: const BlastBulletView(
                        width: 18,
                        height: 36,
                      ),
                    ),
                  ),
              for (final m in _orderedPlayers)
                Positioned(
                  left: _shipXFor(m) * _world.width - _shipSizeForCount() / 2,
                  top: _shipY * _world.height - _shipSizeForCount() / 2,
                  child: BlastShipView(
                    skin: BlastShipSkinX.forSeat(m.seatIndex),
                    avatarId: m.avatarId,
                    avatarPath: m.avatarPath,
                    avatarUrl: m.avatarUrl,
                    barrelAngle: _barrelAngles[m.id] ?? 0,
                    size: _shipSizeForCount(),
                  ),
                ),
              // 排名叠在飞行物之上，避免被挡住
              if (_players.length > 1)
                Positioned(
                  left: 12,
                  top: 108,
                  child: IgnorePointer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final s in _rankedScores().take(4))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '${s.member.isLocal ? '我' : s.member.displayName}'
                              ' ${s.points}分',
                              style: TextStyle(
                                color: s.member.isLocal
                                    ? const Color(0xFFFFE9C8)
                                    : Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                shadows: const [
                                  Shadow(
                                    color: Color(0xCC0B1B3A),
                                    blurRadius: 6,
                                    offset: Offset(0, 1),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              if (_inIntro && _ready)
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$_introLeft',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 108,
                          fontWeight: FontWeight.w900,
                          height: 1,
                          shadows: [
                            Shadow(
                              color: const Color(0xFF5B84EA)
                                  .withValues(alpha: 0.7),
                              blurRadius: 28,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '开始',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
      ),
    );
  }

}

class _ScoreRow extends StatelessWidget {
  const _ScoreRow({required this.rank, required this.score});

  final int rank;
  final _PlayerScore score;

  @override
  Widget build(BuildContext context) {
    final mine = score.member.isLocal;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: mine
            ? const Color(0xFF13284F)
            : Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text(
              '#$rank',
              style: TextStyle(
                fontWeight: FontWeight.w900,
                color: rank == 1
                    ? const Color(0xFFFFE9C8)
                    : Colors.white.withValues(alpha: 0.85),
              ),
            ),
          ),
          Expanded(
            child: Text(
              mine ? '${score.member.displayName}（我）' : score.member.displayName,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          Text(
            '${score.points}分',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _BoomView extends StatelessWidget {
  const _BoomView({
    required this.progress,
    required this.seed,
    required this.size,
  });

  final double progress;
  final int seed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _BoomPainter(progress: progress, seed: seed),
      ),
    );
  }
}

class _BoomPainter extends CustomPainter {
  _BoomPainter({required this.progress, required this.seed});

  final double progress;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final maxR = size.width * 0.48;
    final t = progress.clamp(0.0, 1.0);
    final fade = t < 0.55 ? 1.0 : (1 - (t - 0.55) / 0.45).clamp(0.0, 1.0);
    final rnd = Random(seed);

    // 内芯闪光
    final coreR = maxR * (0.18 + 0.22 * (1 - t));
    canvas.drawCircle(
      Offset(cx, cy),
      coreR,
      Paint()
        ..color = const Color(0xFFFFE9C8).withValues(alpha: 0.95 * fade)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 8 * (1 - t * 0.4)),
    );

    // 扩散环：黄 → 橙 → 绿
    final rings = <(Color, double)>[
      (const Color(0xFFFFE9C8), 0.55),
      (const Color(0xFFF0A85C), 0.78),
      (const Color(0xFF4EBEB2), 1.0),
    ];
    for (final (color, scale) in rings) {
      final r = maxR * scale * (0.25 + 0.9 * t);
      canvas.drawCircle(
        Offset(cx, cy),
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (5.5 - 3.5 * t).clamp(1.5, 5.5)
          ..color = color.withValues(alpha: 0.85 * fade),
      );
    }

    // 碎块射线
    const shards = 10;
    for (var i = 0; i < shards; i++) {
      final ang = (i / shards) * pi * 2 + rnd.nextDouble() * 0.35;
      final dist = maxR * (0.2 + 0.85 * t) * (0.75 + rnd.nextDouble() * 0.35);
      final px = cx + cos(ang) * dist;
      final py = cy + sin(ang) * dist;
      final shard = 4.0 + rnd.nextDouble() * 5.0;
      final color = i.isEven
          ? const Color(0xFFF0A85C)
          : const Color(0xFF4EBEB2);
      canvas.save();
      canvas.translate(px, py);
      canvas.rotate(ang + t * 2.2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: shard, height: shard * 0.55),
          const Radius.circular(2),
        ),
        Paint()..color = color.withValues(alpha: 0.9 * fade),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _BoomPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.seed != seed;
}

class _ScorePopView extends StatelessWidget {
  const _ScorePopView({required this.delta, required this.progress});

  final int delta;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final gain = delta > 0;
    final color = gain ? const Color(0xFF4EBEB2) : const Color(0xFFF07A9F);
    final opacity = progress < 0.7 ? 1.0 : (1 - (progress - 0.7) / 0.3);
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: Text(
        gain ? '+$delta' : '$delta',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w900,
          fontSize: 26,
          height: 1,
          shadows: [
            Shadow(color: color.withValues(alpha: 0.55), blurRadius: 10),
            const Shadow(color: Color(0xCC000000), blurRadius: 4),
          ],
        ),
      ),
    );
  }
}

class _AsteroidView extends StatelessWidget {
  const _AsteroidView({
    required this.text,
    required this.size,
    this.flashCorrect,
    this.flashT = 0,
  });

  final String text;
  final double size;
  final bool? flashCorrect;
  final double flashT;

  @override
  Widget build(BuildContext context) {
    final flashing = flashCorrect != null;
    final flashColor =
        flashCorrect == true ? const Color(0xFF4EBEB2) : const Color(0xFFF07A9F);
    final flashStrength = flashing
        ? (flashT < 0.5 ? flashT * 2 : (1 - flashT) * 2).clamp(0.0, 1.0)
        : 0.0;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (flashing)
            Container(
              width: size * (1.02 + 0.06 * flashStrength),
              height: size * (1.02 + 0.06 * flashStrength),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: flashColor.withValues(alpha: 0.75 * flashStrength),
                    blurRadius: 18 + 10 * flashStrength,
                    spreadRadius: 2 + 4 * flashStrength,
                  ),
                ],
                border: Border.all(
                  color: flashColor.withValues(alpha: 0.95 * flashStrength),
                  width: 4 + 2 * flashStrength,
                ),
              ),
            ),
          Image.asset(
            _BlastGamePageState._asteroidAsset,
            width: size,
            height: size,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: size * 0.18),
            child: Text(
              text,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: size * 0.145,
                height: 1.1,
                shadows: const [
                  Shadow(color: Color(0xEE000000), blurRadius: 6),
                  Shadow(
                    color: Color(0x88000000),
                    blurRadius: 2,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
