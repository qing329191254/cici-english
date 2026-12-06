import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/demo_word_sets.dart';
import '../../data/demo_words.dart';
import '../../models/game_room.dart';
import '../../services/auth_service.dart';
import '../../services/game_socket_service.dart';
import '../../services/study_catalog_service.dart';
import '../../theme/app_theme.dart';
import 'game_room_page.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/word_set_picker_sheet.dart';

enum GameLobbyKind { match, blast }

class GameLobbyPage extends StatefulWidget {
  const GameLobbyPage({
    super.key,
    required this.kind,
    required this.title,
  });

  final GameLobbyKind kind;
  final String title;

  @override
  State<GameLobbyPage> createState() => _GameLobbyPageState();
}

class _GameLobbyPageState extends State<GameLobbyPage> {
  static const _matchPairCount = 6;
  static const _blastMinCount = 8;
  static const _blastMaxCount = 20;
  static const _blastDefaultCount = 12;
  /// 陨石圆靶塞不下更长英文：短语最多 2 词、总长约 18。
  static const _blastMaxPhraseTokens = 2;
  static const _blastMaxEnChars = 18;

  DemoWordSet _selected = const DemoWordSet(
    id: 'empty',
    title: '加载词集中…',
    source: WordSetSource.demo,
    words: [],
  );
  late int _blastWordCount;
  final _random = Random();
  var _catalogLoading = true;

  List<DemoWordSet> get _allCatalogSets {
    final catalog = StudyCatalogService.instance;
    return [
      ...catalog.homeworkSets,
      ...catalog.textbookSets,
      ...catalog.mineSets,
    ];
  }

  /// 星词突击只收「单词表」：课本看文件名/书名；作业/我的看是否以单词、短语为主。
  List<DemoWordSet> get _catalogSets {
    final all = _allCatalogSets;
    if (widget.kind != GameLobbyKind.blast) return all;
    return [for (final s in all) if (_isBlastWordList(s)) s];
  }

  bool _isBlastWordList(DemoWordSet set) {
    final hay = '${set.bookTitle ?? ''} ${set.title} ${set.subtitle ?? ''}';
    if (hay.contains('单词表')) return true;
    // 课文 / 对话 / 句子表一类直接排除
    if (hay.contains('课文') ||
        hay.contains('对话') ||
        hay.contains('句子表') ||
        hay.contains('句子')) {
      return false;
    }
    if (set.source == WordSetSource.textbook) {
      // 课本没有「单词表」字样的，不当成突击词集
      return false;
    }
    // 作业 / 我的：可用短词不够则不进
    final usable = _blastUsableCount(set);
    if (usable <= 0) return false;
    return usable >= _blastMinCount || usable == set.words.length;
  }

  /// 对对碰可用：单词 / 短语，不要句子。
  bool _isMatchUsableWord(DemoWord w) {
    if (w.kind == WordEntryKind.sentence) return false;
    return w.en.trim().isNotEmpty && w.zh.trim().isNotEmpty;
  }

  /// 星词突击可打的条目：单词，或极短短语。
  bool _isBlastUsableWord(DemoWord w) {
    if (w.kind == WordEntryKind.sentence) return false;
    final en = w.en.trim();
    if (en.isEmpty) return false;
    if (en.length > _blastMaxEnChars) return false;
    if (w.kind == WordEntryKind.word) return true;
    final tokens = en.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
    return tokens.length <= _blastMaxPhraseTokens;
  }

  @override
  void initState() {
    super.initState();
    _blastWordCount = _blastDefaultCount;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCatalog());
  }

  String get _gameKey => switch (widget.kind) {
        GameLobbyKind.match => 'match',
        GameLobbyKind.blast => 'blast',
      };

  Future<void> _loadCatalog() async {
    final catalog = StudyCatalogService.instance;
    await Future.wait([
      catalog.ensureLoaded(),
      ensureWordSetMemoryLoaded(),
    ]);
    if (!mounted) return;
    final sets = _catalogSets;
    DemoWordSet? selected;
    // 优先用本玩法记住的词集，互不影响
    final lastId = lastWordSetIdForGame(_gameKey);
    if (lastId != null) {
      for (final s in sets) {
        if (s.id == lastId) {
          selected = s;
          break;
        }
      }
    }
    selected ??= sets.isNotEmpty ? sets.first : null;
    setState(() {
      _catalogLoading = false;
      if (selected != null) {
        _selected = selected;
        _blastWordCount = _blastDefaultCount.clamp(
          _blastMinForSet(selected),
          _maxBlastForSet(selected),
        );
      } else {
        _selected = DemoWordSet(
          id: 'empty',
          title: widget.kind == GameLobbyKind.blast ? '暂无单词表' : '暂无词集',
          source: WordSetSource.demo,
          words: const [],
          subtitle: widget.kind == GameLobbyKind.blast
              ? '请先同步带「单词表」的课本或单词作业'
              : '请先在学习页同步课本/作业',
        );
      }
    });
    if (catalog.loadError != null) {
      AppToast.show(context, catalog.loadError!);
    }
  }

  int _matchUsableCount(DemoWordSet set) =>
      set.words.where(_isMatchUsableWord).length;

  int _blastUsableCount(DemoWordSet set) =>
      set.words.where(_isBlastUsableWord).length;

  int _blastMinForSet(DemoWordSet set) =>
      min(_blastMinCount, _blastUsableCount(set)).clamp(1, _blastMaxCount);

  int _maxBlastForSet(DemoWordSet set) =>
      _blastUsableCount(set).clamp(_blastMinForSet(set), _blastMaxCount);

  String get _subtitle => switch (widget.kind) {
        GameLobbyKind.match => '只抽单词/短语，邀请同学一起比速度',
        GameLobbyKind.blast => '只选单词表，上场抢答，答对加分',
      };

  int get _requiredWords => switch (widget.kind) {
        GameLobbyKind.match => _matchPairCount,
        GameLobbyKind.blast => _blastMinCount,
      };

  int _usableCount(DemoWordSet set) => switch (widget.kind) {
        GameLobbyKind.match => _matchUsableCount(set),
        GameLobbyKind.blast => _blastUsableCount(set),
      };

  bool get _canStart => _usableCount(_selected) >= _requiredWords;

  List<DemoWord> _sampleWords(List<DemoWord> source, int count) {
    // 对对碰 / 星词突击都不抽句子；突击还要圆靶装得下的短词
    final pool = widget.kind == GameLobbyKind.blast
        ? source.where(_isBlastUsableWord).toList()
        : source.where(_isMatchUsableWord).toList();
    pool.shuffle(_random);
    final n = count.clamp(0, pool.length);
    return pool.take(n).toList();
  }

  Future<void> _pickWordSet() async {
    if (_catalogSets.isEmpty) {
      AppToast.show(
        context,
        widget.kind == GameLobbyKind.blast
            ? '暂无单词表，请先同步带「单词表」的课本或作业'
            : '暂无可用词集，请先同步课本或作业',
      );
      return;
    }
    final chosen = await showModalBottomSheet<DemoWordSet>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => WordSetPickerSheet(
        selectedId: _selected.id,
        sets: _catalogSets,
        title: widget.kind == GameLobbyKind.blast ? '选择单词表' : '选择词集',
        subtitle: widget.kind == GameLobbyKind.blast
            ? '星词突击仅支持文件名含「单词表」的课本，以及单词作业'
            : null,
      ),
    );
    if (chosen == null || !mounted) return;
    await rememberWordSetForGame(_gameKey, chosen.id);
    if (!mounted) return;
    setState(() {
      _selected = chosen;
      final minV = _blastMinForSet(chosen);
      final maxV = _maxBlastForSet(chosen);
      _blastWordCount = _blastWordCount.clamp(minV, maxV);
      // 词集够大时，优先回到默认 12
      if (_blastUsableCount(chosen) >= _blastDefaultCount &&
          _blastWordCount < _blastDefaultCount &&
          maxV >= _blastDefaultCount) {
        _blastWordCount = _blastDefaultCount;
      }
    });
  }

  Future<void> _enterRoom() async {
    if (!_canStart) return;
    await rememberWordSetForGame(_gameKey, _selected.id);

    final session = await AuthService().restoreSession();
    if (!mounted) return;
    if (session == null) {
      AppToast.show(context, '请先登录');
      return;
    }
    if (session.serverUserId == null) {
      AppToast.show(context, '请重新登录后再开房间');
      return;
    }

    final sampleCount = switch (widget.kind) {
      GameLobbyKind.match => _matchPairCount,
      GameLobbyKind.blast => _blastWordCount,
    };
    final words = _sampleWords(_selected.words, sampleCount);
    final snaps = [
      for (var i = 0; i < words.length; i++)
        GameWordSnap(
          id: 'w${i}_${words[i].en}',
          en: words[i].en,
          zh: words[i].zh,
          kind: words[i].kind.apiValue,
        ),
    ];

    final socket = GameSocketService.instance;
    await socket.ensureConnected();
    if (!mounted) return;
    if (!socket.connected) {
      AppToast.show(context, '无法连接游戏服务');
      return;
    }

    final gameKey = switch (widget.kind) {
      GameLobbyKind.match => 'match',
      GameLobbyKind.blast => 'blast',
    };
    final ack = await socket.request(
      {
        'type': 'room.create',
        'game_key': gameKey,
        'title': widget.title,
        'word_set_title': _selected.title,
        'words': [for (final w in snaps) w.toJson()],
        'blast_round_seconds': 60,
      },
      match: (msg) =>
          msg['type'] == 'room.state' ||
          (msg['type'] == 'error'),
    );
    if (!mounted) return;
    if (ack == null) {
      AppToast.show(context, '创建房间超时');
      return;
    }
    if (ack['type'] == 'error') {
      AppToast.show(context, (ack['detail'] as String?) ?? '创建房间失败');
      return;
    }
    final rawRoom = ack['room'];
    if (rawRoom is! Map<String, dynamic>) {
      AppToast.show(context, '房间数据异常');
      return;
    }
    final room = GameRoomSnapshot.fromJson(rawRoom);

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GameRoomPage(
          kind: widget.kind,
          host: session,
          initialRoom: room,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(widget.title),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Text(
                _subtitle,
                style: const TextStyle(
                  color: AppTheme.muted,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                widget.kind == GameLobbyKind.blast ? '单词表' : '词集',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 8),
              CartoonCard(
                onTap: _catalogLoading ? null : _pickWordSet,
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        gradient: LinearGradient(
                          colors: switch (_selected.source) {
                            WordSetSource.homework => const [
                                Color(0xFFF0A85C),
                                Color(0xFFF07A9F),
                              ],
                            WordSetSource.textbook => const [
                                Color(0xFFC4A8F0),
                                Color(0xFF5B84EA),
                              ],
                            WordSetSource.mine => const [
                                Color(0xFFC4A8F0),
                                Color(0xFF9B7AE8),
                              ],
                            WordSetSource.demo => const [
                                Color(0xFFE6F8EF),
                                Color(0xFF4EBEB2),
                              ],
                          },
                        ),
                      ),
                      child: const Icon(Icons.menu_book_rounded, color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _selected.title,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _catalogLoading
                                ? '正在同步线上词库…'
                                : widget.kind == GameLobbyKind.blast
                                    ? '${_selected.sourceLabel} · ${_blastUsableCount(_selected)} 个可用单词'
                                    : '${_selected.sourceLabel} · ${_matchUsableCount(_selected)} 个可用单词',
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      _catalogLoading ? '…' : '更换',
                      style: const TextStyle(
                        color: AppTheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (widget.kind == GameLobbyKind.match) ...[
                const Text(
                  '本局',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 8),
                CartoonCard(
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '本局 6 对卡片',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        '至少 $_matchPairCount 个词',
                        style: const TextStyle(color: AppTheme.muted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
              if (widget.kind == GameLobbyKind.blast) ...[
                const Text(
                  '本局词数',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 8),
                CartoonCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '本局 $_blastWordCount 个词',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          Text(
                            '可调 $_blastMinCount–$_blastMaxCount',
                            style: const TextStyle(color: AppTheme.muted, fontSize: 13),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '将从「${_selected.title}」中随机抽取',
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Builder(
                        builder: (context) {
                          final minV = _blastMinForSet(_selected);
                          final maxV = _maxBlastForSet(_selected);
                          final canSlide = maxV > minV;
                          return Slider(
                            value: _blastWordCount.clamp(minV, maxV).toDouble(),
                            min: minV.toDouble(),
                            max: maxV.toDouble(),
                            divisions: canSlide ? maxV - minV : null,
                            label: '$_blastWordCount',
                            onChanged: canSlide
                                ? (v) {
                                    setState(() => _blastWordCount = v.round());
                                  }
                                : null,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
              if (!_canStart) ...[
                const SizedBox(height: 12),
                Text(
                  widget.kind == GameLobbyKind.blast
                      ? '可用单词不够 $_blastMinCount 个，换一本单词表吧'
                      : '可用单词不够 $_matchPairCount 个（句子不计入），换一组吧',
                  style: const TextStyle(
                    color: Color(0xFFF07A9F),
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ],
              const SizedBox(height: 28),
              FilledButton(
                onPressed: _canStart ? _enterRoom : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                child: const Text(
                  '去组队',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

