import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../config/app_info.dart';
import '../data/demo_word_sets.dart';
import '../data/demo_words.dart';
import '../data/word_entry_adapter.dart';
import '../legal/legal_docs.dart';
import '../models/avatar_preset.dart';
import '../models/user_session.dart';
import '../services/auth_service.dart';
import '../services/avatar_image_service.dart';
import '../services/feedback_api_service.dart';
import '../services/game_sound_settings.dart';
import '../services/homework_api_service.dart';
import '../services/points_mall_service.dart';
import '../services/practice_chat_history_store.dart';
import '../services/practice_voice_settings.dart';
import '../services/study_api_service.dart';
import '../services/study_catalog_service.dart';
import '../services/study_progress_service.dart';
import '../services/teacher_points_api_service.dart';
import '../services/weak_words.dart';
import '../services/word_set_api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/paged_list_view.dart';
import '../widgets/profile_avatar.dart';
import 'study/speech_report_page.dart';
import 'study/word_set_hub_page.dart';
import '../widgets/app_toast.dart';

class MinePage extends StatelessWidget {
  const MinePage({
    super.key,
    required this.session,
    required this.onLogout,
    required this.onSessionChanged,
  });

  final UserSession session;
  final VoidCallback onLogout;
  final ValueChanged<UserSession> onSessionChanged;

  bool get _isTeacher => session.role == UserRole.teacher;

  @override
  Widget build(BuildContext context) {
    final menus = _isTeacher
        ? const [
            _MineMenu(
              title: '词集管理',
              subtitle: '新建、编辑词表',
              icon: Icons.library_books_rounded,
              colors: [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
              route: MineRoute.wordSets,
            ),
            _MineMenu(
              title: '积分记录',
              subtitle: '给学生发放 / 扣减记录',
              icon: Icons.history_rounded,
              colors: [Color(0xFFF0B060), Color(0xFFF08A68)],
              route: MineRoute.pointsLog,
            ),
            _MineMenu(
              title: '意见反馈',
              subtitle: '提交问题与建议',
              icon: Icons.chat_bubble_outline_rounded,
              colors: [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
              route: MineRoute.feedback,
            ),
            _MineMenu(
              title: '设置',
              subtitle: '协议、缓存',
              icon: Icons.settings_rounded,
              colors: [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
              route: MineRoute.settings,
            ),
          ]
        : const [
            _MineMenu(
              title: '我的作业',
              subtitle: '老师布置、完成进度',
              icon: Icons.assignment_rounded,
              colors: [Color(0xFFF0B060), Color(0xFFF08A68)],
              route: MineRoute.homework,
            ),
            _MineMenu(
              title: '积分明细',
              subtitle: '作业、游戏、老师奖励',
              icon: Icons.receipt_long_rounded,
              colors: [Color(0xFFF5C78A), Color(0xFFF0A85C)],
              route: MineRoute.pointsLog,
            ),
            _MineMenu(
              title: '学习记录',
              subtitle: '背词、跟读、游戏成绩',
              icon: Icons.insights_rounded,
              colors: [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
              route: MineRoute.studyRecord,
            ),
            _MineMenu(
              title: '口语评估报告',
              subtitle: '查看近期综合口语能力',
              icon: Icons.multiline_chart_rounded,
              colors: [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
              route: MineRoute.speechReport,
            ),
            _MineMenu(
              title: '意见反馈',
              subtitle: '提交问题与建议',
              icon: Icons.chat_bubble_outline_rounded,
              colors: [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
              route: MineRoute.feedback,
            ),
            _MineMenu(
              title: '设置',
              subtitle: '音效、协议、缓存',
              icon: Icons.settings_rounded,
              colors: [Color(0xFF9EE4DC), Color(0xFF4EBEB2)],
              route: MineRoute.settings,
            ),
          ];

    return ListenableBuilder(
      listenable: PointsMallService.instance,
      builder: (context, _) {
        final points = PointsMallService.instance.balance;
        return CartoonBackground(
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _ProfileHeader(
                  session: session,
                  points: _isTeacher ? null : points,
                  onTap: () => _open(context, MineRoute.profile),
                ),
                const SizedBox(height: 16),
                if (!_isTeacher) ...[
                  _PointsCard(
                    points: points,
                    onMall: () => _open(context, MineRoute.mall),
                  ),
                  const SizedBox(height: 16),
                ],
                CartoonCard(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      for (var i = 0; i < menus.length; i++) ...[
                        _MenuTile(
                          item: menus[i],
                          onTap: () => _open(context, menus[i].route),
                        ),
                        if (i != menus.length - 1)
                          const Divider(height: 1, indent: 66, endIndent: 16),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _open(BuildContext context, MineRoute route) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MineSubPage(
          session: session,
          route: route,
          onSessionChanged: onSessionChanged,
          onLogout: onLogout,
        ),
      ),
    );
  }
}

enum MineRoute {
  pointsLog,
  mall,
  mallOrders,
  studyRecord,
  settings,
  wordSets,
  profile,
  homework,
  feedback,
  speechReport,
}

class _MineMenu {
  const _MineMenu({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.colors,
    required this.route,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final MineRoute route;
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.session,
    required this.onTap,
    this.points,
  });

  final UserSession session;
  final VoidCallback onTap;
  final int? points;

  @override
  Widget build(BuildContext context) {
    return CartoonCard(
      onTap: onTap,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          ProfileAvatar(
            avatarId: session.avatarId,
            avatarPath: session.avatarPath,
            avatarUrl: session.avatarUrl,
            size: 68,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  session.displayName,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _Tag(text: session.roleLabel, color: AppTheme.primary),
                    if (session.className != null &&
                        session.className!.trim().isNotEmpty)
                      _Tag(text: session.className!, color: AppTheme.accentMint),
                    if (points != null)
                      _Tag(text: '$points 积分', color: AppTheme.accentOrange),
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
        ],
      ),
    );
  }
}

class _PointsCard extends StatelessWidget {
  const _PointsCard({required this.points, required this.onMall});

  final int points;
  final VoidCallback onMall;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onMall,
        borderRadius: BorderRadius.circular(22),
        child: Ink(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFF0B060), Color(0xFFF08A68)],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFF07A9F).withValues(alpha: 0.25),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '我的积分',
                      style: TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$points',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text(
                  '去兑换',
                  style: TextStyle(
                    color: Color(0xFFF07A9F),
                    fontWeight: FontWeight.w800,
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

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.item, required this.onTap});

  final _MineMenu item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(colors: item.colors),
        ),
        child: Icon(item.icon, color: Colors.white, size: 22),
      ),
      title: Text(item.title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(item.subtitle, style: const TextStyle(color: AppTheme.muted, fontSize: 12)),
      trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }
}

class MineSubPage extends StatefulWidget {
  const MineSubPage({
    super.key,
    required this.session,
    required this.route,
    required this.onSessionChanged,
    required this.onLogout,
  });

  final UserSession session;
  final MineRoute route;
  final ValueChanged<UserSession> onSessionChanged;
  final VoidCallback onLogout;

  @override
  State<MineSubPage> createState() => _MineSubPageState();
}

class _MineSubPageState extends State<MineSubPage> {
  late UserSession _session;

  @override
  void initState() {
    super.initState();
    _session = widget.session;
  }

  void _onSessionChanged(UserSession session) {
    setState(() => _session = session);
    widget.onSessionChanged(session);
  }

  Map<String, int> _speechMetrics() {
    return metricsFromSpeakEvents(StudyProgressService.instance.speakEvents());
  }

  List<String> _lowScoreWords() {
    final progress = StudyProgressService.instance;
    final words = <String>[];
    for (final entry in progress.allSpeakScores().entries) {
      if (entry.value < 85) {
        words.add(entry.key.split('::').last);
      }
    }
    return words.take(8).toList();
  }

  List<String> _wrongWords() {
    final progress = StudyProgressService.instance;
    final pairs = progress.allWrongCounts().entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final words = <String>[];
    for (final entry in pairs) {
      if (entry.value > 0) {
        final word = entry.key.split('::').last;
        if (!words.contains(word)) words.add(word);
      }
    }
    return words.take(8).toList();
  }

  DemoWordSet _weakWordSet() {
    final catalog = StudyCatalogService.instance;
    return buildWeakWordSet([
      ...catalog.homeworkSets,
      ...catalog.textbookSets,
      ...catalog.mineSets,
    ]);
  }

  void _openWeakWordSet() {
    final set = _weakWordSet();
    if (set.wordCount == 0) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WordSetHubPage(
          wordSet: set,
          categoryTitle: '薄弱词本',
        ),
      ),
    );
  }

  String get _title => switch (widget.route) {
        MineRoute.pointsLog =>
          _session.role == UserRole.teacher ? '积分记录' : '积分明细',
        MineRoute.mall => '积分商城',
        MineRoute.mallOrders => '我的兑换',
        MineRoute.studyRecord => '学习记录',
        MineRoute.settings => '设置',
        MineRoute.wordSets => '词集管理',
        MineRoute.profile => '个人资料',
        MineRoute.homework => '我的作业',
        MineRoute.feedback => '意见反馈',
        MineRoute.speechReport => '口语评估报告',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CartoonBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 16, 8),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    Text(
                      _title,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
              Expanded(child: _body()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
    return switch (widget.route) {
      MineRoute.pointsLog =>
        _PointsLogBody(isTeacher: _session.role == UserRole.teacher),
      MineRoute.mall => _MallBody(
          onOpenOrders: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MineSubPage(
                  session: _session,
                  route: MineRoute.mallOrders,
                  onSessionChanged: _onSessionChanged,
                  onLogout: widget.onLogout,
                ),
              ),
            );
          },
        ),
      MineRoute.mallOrders => const _MallOrdersBody(),
      MineRoute.studyRecord => const _StudyRecordBody(),
      MineRoute.settings => _SettingsBody(
          isTeacher: _session.role == UserRole.teacher,
          onLogout: widget.onLogout,
        ),
      MineRoute.wordSets => const _WordSetsBody(),
      MineRoute.profile => _ProfileBody(
          session: _session,
          onSessionChanged: _onSessionChanged,
        ),
      MineRoute.homework => const _HomeworkBody(),
      MineRoute.feedback => const _FeedbackBody(),
      MineRoute.speechReport => _SpeechReportLoader(
          fallbackMetrics: _speechMetrics(),
          fallbackLowScoreWords: _lowScoreWords(),
          fallbackWrongWords: _wrongWords(),
          events: StudyProgressService.instance.speakEvents(),
          onHighlightTap: _openWeakWordSet,
        ),
    };
  }
}

class _SpeechReportLoader extends StatefulWidget {
  const _SpeechReportLoader({
    required this.fallbackMetrics,
    required this.fallbackLowScoreWords,
    required this.fallbackWrongWords,
    required this.events,
    this.onHighlightTap,
  });

  final Map<String, int> fallbackMetrics;
  final List<String> fallbackLowScoreWords;
  final List<String> fallbackWrongWords;
  final List<StudySpeakEvent> events;
  final VoidCallback? onHighlightTap;

  @override
  State<_SpeechReportLoader> createState() => _SpeechReportLoaderState();
}

class _SpeechReportLoaderState extends State<_SpeechReportLoader> {
  var _loading = true;
  String? _error;
  Map<String, int>? _metrics;
  List<String> _low = const [];
  List<String> _wrong = const [];
  List<StudySpeakEvent> _events = const [];
  String? _summary;

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<StudySpeakEvent> _mapServerEvents(List<SpeakScoreEventData> rows) {
    return [
      for (final row in rows)
        StudySpeakEvent(
          wordSetId: row.wordSetId ?? '',
          word: row.word,
          score: row.score.clamp(0, 100),
          pronunciation: row.pronunciation,
          fluency: row.fluency,
          integrity: row.integrity,
          createdAt: row.createdAt.toLocal(),
        ),
    ];
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await StudyApiService().fetchSpeechReport();
      if (!mounted) return;
      final metrics = report.toRadarMetrics();
      final hasDims = report.dimensionSampleCount > 0;
      final serverEvents = _mapServerEvents(report.recentEvents);
      setState(() {
        _metrics = metrics;
        _low = report.lowScoreWords;
        _wrong = report.wrongWords;
        _events = serverEvents.isNotEmpty ? serverEvents : widget.events;
        _summary = report.sampleCount > 0
            ? (hasDims
                ? '基于服务端 ${report.sampleCount} 条跟读记录（含评测维分）'
                : '基于服务端 ${report.sampleCount} 条跟读记录；流利/完整需新跟读后才会出现')
            : '暂无服务端跟读数据，以下为本地练习参考';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(_error!, style: const TextStyle(color: AppTheme.muted)),
          const SizedBox(height: 12),
          FilledButton(onPressed: _load, child: const Text('重试')),
        ],
      );
    }
    final metrics = _metrics;
    if (metrics == null) {
      return SpeechReportBody(
        metrics: widget.fallbackMetrics,
        summary: _summary,
        lowScoreWords: _low,
        wrongWords: _wrong,
        events: _events.isNotEmpty ? _events : widget.events,
        onHighlightTap: widget.onHighlightTap,
      );
    }
    if (metrics.isEmpty && _low.isEmpty && _wrong.isEmpty) {
      return SpeechReportBody(
        metrics: widget.fallbackMetrics,
        summary: '暂无服务端跟读记录，以下为本地练习参考',
        lowScoreWords: widget.fallbackLowScoreWords,
        wrongWords: widget.fallbackWrongWords,
        events: widget.events,
        onHighlightTap: widget.onHighlightTap,
      );
    }
    return SpeechReportBody(
      metrics: metrics,
      summary: _summary,
      lowScoreWords: _low,
      wrongWords: _wrong,
      events: _events,
      onHighlightTap: widget.onHighlightTap,
    );
  }
}

class _PointsLogBody extends StatefulWidget {
  const _PointsLogBody({required this.isTeacher});
  final bool isTeacher;

  @override
  State<_PointsLogBody> createState() => _PointsLogBodyState();
}

class _PointsLogBodyState extends State<_PointsLogBody> {
  static const _pageSize = 20;

  final _searchCtrl = TextEditingController();
  final List<PointsLedgerEntry> _items = [];
  var _query = '';
  var _loading = true;
  var _hasMore = false;
  String? _error;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    if (!widget.isTeacher) {
      _load(reset: true);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      final next = value.trim();
      if (next == _query) return;
      setState(() => _query = next);
      _load(reset: true);
    });
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final query = _query;
    try {
      final page = await PointsMallService.instance.fetchLedgerPage(
        offset: reset ? 0 : _items.length,
        limit: _pageSize,
        query: query,
      );
      if (!mounted || query != _query) return;
      setState(() {
        if (reset) {
          _items
            ..clear()
            ..addAll(page.items);
        } else {
          final seen = {for (final e in _items) e.id};
          for (final e in page.items) {
            if (seen.add(e.id)) _items.add(e);
          }
        }
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || query != _query) return;
      setState(() {
        _error = e.toString();
        if (reset) _items.clear();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isTeacher) {
      return const _TeacherPointsAdjustBody();
    }

    final searching = _query.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: _RecordSearchField(
            controller: _searchCtrl,
            hintText: '搜索积分事由',
            onChanged: _onQueryChanged,
            onClear: () {
              _debounce?.cancel();
              _searchCtrl.clear();
              if (_query.isEmpty) return;
              setState(() => _query = '');
              _load(reset: true);
            },
          ),
        ),
        Expanded(child: _buildList(searching: searching)),
      ],
    );
  }

  Widget _buildList({required bool searching}) {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(_error!, style: const TextStyle(color: AppTheme.muted)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => _load(reset: true),
            child: const Text('重试'),
          ),
        ],
      );
    }

    return PagedListView<PointsLedgerEntry>(
      items: _items,
      pageSize: _pageSize,
      hasMore: _hasMore,
      onLoadMore: () => _load(reset: false),
      emptyLabel: searching ? '没有匹配的积分明细' : '暂无积分明细',
      itemBuilder: (context, item, _) {
        final positive = item.delta > 0;
        final label = positive ? '+${item.delta}' : '${item.delta}';
        return CartoonCard(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.timeLabel,
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: positive
                      ? const Color(0xFF4EBEB2)
                      : const Color(0xFFF07A9F),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TeacherPointsAdjustBody extends StatefulWidget {
  const _TeacherPointsAdjustBody();

  @override
  State<_TeacherPointsAdjustBody> createState() =>
      _TeacherPointsAdjustBodyState();
}

class _TeacherPointsAdjustBodyState extends State<_TeacherPointsAdjustBody> {
  static const _pageSize = 20;

  final _studentCtrl = TextEditingController();
  final _deltaCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final _api = TeacherPointsApiService();
  final List<TeacherAdjustRecord> _records = [];
  var _query = '';
  var _submitting = false;
  var _loading = true;
  var _hasMore = false;
  String? _error;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _studentCtrl.dispose();
    _deltaCtrl.dispose();
    _titleCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      final next = value.trim();
      if (next == _query) return;
      setState(() => _query = next);
      _load(reset: true);
    });
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final query = _query;
    try {
      final page = await _api.listAdjustments(
        offset: reset ? 0 : _records.length,
        limit: _pageSize,
        query: query,
      );
      if (!mounted || query != _query) return;
      setState(() {
        if (reset) {
          _records
            ..clear()
            ..addAll(page.items);
        } else {
          final seen = {for (final e in _records) e.id};
          for (final e in page.items) {
            if (seen.add(e.id)) _records.add(e);
          }
        }
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || query != _query) return;
      setState(() {
        _error = e.toString();
        if (reset) _records.clear();
        _loading = false;
      });
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final username = _studentCtrl.text.trim();
    final delta = int.tryParse(_deltaCtrl.text.trim());
    final title = _titleCtrl.text.trim();
    if (username.isEmpty) {
      AppToast.show(context, '请填写学生手机号');
      return;
    }
    if (delta == null || delta == 0) {
      AppToast.show(context, '请填写非零积分变动（正数发放，负数扣减）');
      return;
    }
    if (title.isEmpty) {
      AppToast.show(context, '请填写事由说明');
      return;
    }
    setState(() => _submitting = true);
    try {
      await _api.adjust(username: username, delta: delta, title: title);
      if (!mounted) return;
      _deltaCtrl.clear();
      _titleCtrl.clear();
      AppToast.show(context, '积分已调整');
      await _load(reset: true);
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final searching = _query.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: CartoonCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '发放 / 扣减积分',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 6),
                const Text(
                  '调整记录会同步到服务端，可随时查阅',
                  style: TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _studentCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    hintText: '学生手机号',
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
                  controller: _deltaCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    signed: true,
                  ),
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
                    hintText: '事由，如「课堂表现奖励」',
                    filled: true,
                    fillColor: const Color(0xFFEAF2FF),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: _submitting ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.button,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('提交'),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: _RecordSearchField(
            controller: _searchCtrl,
            hintText: '搜索学生或事由',
            onChanged: _onQueryChanged,
            onClear: () {
              _debounce?.cancel();
              _searchCtrl.clear();
              if (_query.isEmpty) return;
              setState(() => _query = '');
              _load(reset: true);
            },
          ),
        ),
        Expanded(child: _buildHistory(searching: searching)),
      ],
    );
  }

  Widget _buildHistory({required bool searching}) {
    if (_loading && _records.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _records.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(_error!, style: const TextStyle(color: AppTheme.muted)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => _load(reset: true),
            child: const Text('重试'),
          ),
        ],
      );
    }
    return PagedListView<TeacherAdjustRecord>(
      items: _records,
      pageSize: _pageSize,
      hasMore: _hasMore,
      onLoadMore: () => _load(reset: false),
      emptyLabel: searching ? '没有匹配的调整记录' : '暂无调整记录',
      header: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          searching ? '搜索结果' : '调整记录',
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: AppTheme.muted,
            fontSize: 13,
          ),
        ),
      ),
      itemBuilder: (context, item, _) {
        return CartoonCard(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.studentLabel} · ${item.title}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.timeLabel,
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                item.delta > 0 ? '+${item.delta}' : '${item.delta}',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: item.delta > 0
                      ? const Color(0xFF4EBEB2)
                      : const Color(0xFFF07A9F),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MallBody extends StatefulWidget {
  const _MallBody({required this.onOpenOrders});

  final VoidCallback onOpenOrders;

  @override
  State<_MallBody> createState() => _MallBodyState();
}

class _MallBodyState extends State<_MallBody> {
  final _searchCtrl = TextEditingController();
  var _giftQuery = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshGifts();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshGifts({bool force = false}) async {
    final err = await PointsMallService.instance.refreshFromServer(
      giftQuery: _giftQuery,
      force: force,
    );
    if (err != null && mounted) {
      AppToast.show(context, err);
    }
  }

  void _onGiftQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      final next = value.trim();
      if (next == _giftQuery) return;
      setState(() => _giftQuery = next);
      _refreshGifts();
    });
  }

  Future<void> _openGift(BuildContext context, MallGift gift, int index) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _MallGiftSheet(
        gift: gift,
        colorIndex: index,
        onRedeemed: () {
          Navigator.pop(ctx);
          widget.onOpenOrders();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PointsMallService.instance,
      builder: (context, _) {
        final service = PointsMallService.instance;
        final gifts = service.gifts;
        final searching = _giftQuery.isNotEmpty;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: CartoonCard(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '我的积分',
                            style: TextStyle(
                              color: AppTheme.muted,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${service.balance}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 28,
                              color: AppTheme.accentOrange,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            '虚拟奖品即时到账 · 实物找老师领取',
                            style: TextStyle(
                              color: AppTheme.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton(
                      onPressed: widget.onOpenOrders,
                      child: Text(
                        service.pendingCount() > 0
                            ? '我的兑换(${service.pendingCount()})'
                            : '我的兑换',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: _RecordSearchField(
                controller: _searchCtrl,
                hintText: '搜索礼品',
                onChanged: _onGiftQueryChanged,
                onClear: () {
                  _debounce?.cancel();
                  _searchCtrl.clear();
                  if (_giftQuery.isEmpty) return;
                  setState(() => _giftQuery = '');
                  _refreshGifts();
                },
              ),
            ),
            Expanded(
              child: gifts.isEmpty && service.mallLoading
                  ? const Center(child: CircularProgressIndicator())
                  : gifts.isEmpty
                      ? Center(
                          child: Text(
                            service.mallError ??
                                (searching ? '没有匹配的礼品' : '暂无可兑换礼品'),
                            style: const TextStyle(color: AppTheme.muted),
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.78,
                          ),
                          itemCount: gifts.length,
                          itemBuilder: (context, i) {
                            final gift = gifts[i];
                            final colors = i.isEven
                                ? const [Color(0xFFF5C0D4), Color(0xFFF07A9F)]
                                : const [Color(0xFFC4A8F0), Color(0xFF5B84EA)];
                            return CartoonCard(
                              onTap: () => _openGift(context, gift, i),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: _MallGiftIcon(
                                      gift: gift,
                                      colors: colors,
                                      iconSize: 42,
                                      borderRadius: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    gift.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${gift.cost} 积分',
                                    style: const TextStyle(
                                      color: AppTheme.accentOrange,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    gift.isVirtual ? '虚拟到账' : '线下核销',
                                    style: const TextStyle(
                                      color: AppTheme.muted,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        );
      },
    );
  }
}

class _MallGiftIcon extends StatelessWidget {
  const _MallGiftIcon({
    required this.gift,
    required this.colors,
    required this.iconSize,
    required this.borderRadius,
  });

  final MallGift gift;
  final List<Color> colors;
  final double iconSize;
  final double borderRadius;

  Widget _fallback() {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(colors: colors),
      ),
      child: Center(
        child: Icon(
          gift.icon,
          color: Colors.white,
          size: iconSize,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = gift.iconUrl?.trim();
    final hasRemote = url != null && url.isNotEmpty;
    if (!hasRemote) return _fallback();

    // 限制解码尺寸，避免进商城时多张 OSS 图同步撑爆主线程（ANR）。
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheSide = (180 * dpr).round().clamp(120, 512);

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Image.network(
        url,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        cacheWidth: cacheSide,
        cacheHeight: cacheSide,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) => _fallback(),
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return _fallback();
        },
      ),
    );
  }
}

class _MallGiftSheet extends StatelessWidget {
  const _MallGiftSheet({
    required this.gift,
    required this.colorIndex,
    required this.onRedeemed,
  });

  final MallGift gift;
  final int colorIndex;
  final VoidCallback onRedeemed;

  Future<void> _confirmRedeem(BuildContext context) async {
    final service = PointsMallService.instance;
    final enough = service.balance >= gift.cost;
    if (!enough) {
      AppToast.show(context, '积分不足');
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _MallActionDialog(
        title: '确认兑换',
        message:
            '将花费 ${gift.cost} 积分兑换「${gift.title}」。\n'
            '${gift.isVirtual ? '确认后虚拟奖励立即到账。' : '确认后生成核销码，找老师领取。'}\n'
            '兑换后不可撤销。',
        actionLabel: '确认兑换',
        onAction: () => Navigator.pop(ctx, true),
      ),
    );
    if (ok != true || !context.mounted) return;

    final error = await service.redeem(gift.id);
    if (error != null) {
      if (context.mounted) AppToast.show(context, error);
      return;
    }

    final order = service.lastRedeemedOrder;
    if (order == null) {
      if (context.mounted) AppToast.show(context, '兑换成功');
      onRedeemed();
      return;
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => _MallActionDialog(
        title: gift.isVirtual ? '兑换成功' : '已生成核销码',
        message: gift.isVirtual
            ? '「${gift.title}」已到账。\n兑换码：${order.code}'
            : '请向老师出示核销码领取：\n${order.code}\n\n状态：待核销',
        actionLabel: '好的',
        onAction: () => Navigator.pop(ctx),
      ),
    );
    onRedeemed();
  }

  @override
  Widget build(BuildContext context) {
    final colors = colorIndex.isEven
        ? const [Color(0xFFF5C0D4), Color(0xFFF07A9F)]
        : const [Color(0xFFC4A8F0), Color(0xFF5B84EA)];
    final balance = PointsMallService.instance.balance;
    final enough = balance >= gift.cost;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 56,
                  height: 56,
                  child: _MallGiftIcon(
                    gift: gift,
                    colors: colors,
                    iconSize: 28,
                    borderRadius: 16,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        gift.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        gift.isVirtual ? '虚拟奖励 · 即时到账' : '线下礼品 · 老师核销',
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              gift.description,
              style: const TextStyle(color: AppTheme.muted, height: 1.45),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  '${gift.cost} 积分',
                  style: const TextStyle(
                    color: AppTheme.accentOrange,
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                  ),
                ),
                const Spacer(),
                Text(
                  '余额 $balance',
                  style: TextStyle(
                    color: enough
                        ? AppTheme.muted
                        : const Color(0xFFF07A9F),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => _confirmRedeem(context),
                child: Text(enough ? '立即兑换' : '积分不足'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 统一确认框：右上角关闭，底部仅一个主按钮（无取消）
class _ClearCacheConfirmDialog extends StatelessWidget {
  const _ClearCacheConfirmDialog();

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
            const Text(
              '清理缓存',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              '将清除以下内容，且无法恢复：\n'
              '· 图片缓存与临时文件\n'
              '· Talk「最近练习」里的对话记录\n\n'
              '账号、词集学习和积分不会受影响。',
              textAlign: TextAlign.left,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
                height: 1.5,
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
                        side: const BorderSide(color: AppTheme.ink, width: 1.2),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('确认清理'),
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
                        backgroundColor: AppTheme.button,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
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

class _LogoutConfirmDialog extends StatelessWidget {
  const _LogoutConfirmDialog();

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
            const Text(
              '提示',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              '您确定要退出登录吗？',
              textAlign: TextAlign.center,
              style: TextStyle(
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
                        side: const BorderSide(color: AppTheme.ink, width: 1.2),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('退出登录'),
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
                        backgroundColor: AppTheme.button,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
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

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _passwordController = TextEditingController();
  final _auth = AuthService();

  bool _obscure = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final password = _passwordController.text.trim();
    if (password.isEmpty) {
      setState(() => _error = '请输入登录密码');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final session = await _auth.restoreSession();
      final token = session?.token ?? '';
      if (token.isEmpty) {
        throw AuthException('登录已失效，请重新登录');
      }
      await _auth.deleteAccount(token: token, password: password);
      if (!mounted) return;
      Navigator.pop(context, true);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = '注销失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
            const Text(
              '注销账号',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              '注销后将删除账号及学习进度、录音、积分等个人数据，且不可恢复。请输入登录密码确认。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _passwordController,
              obscureText: _obscure,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _saving ? null : _submit(),
              decoration: InputDecoration(
                labelText: '登录密码',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                  ),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFF07A9F),
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: _saving ? null : _submit,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFF07A9F),
                        side: const BorderSide(
                          color: Color(0xFFF07A9F),
                          width: 1.2,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFFF07A9F),
                              ),
                            )
                          : const Text('确认注销'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: FilledButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context, false),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.button,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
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

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _oldController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();
  final _auth = AuthService();

  bool _obscureOld = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _oldController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final oldPass = _oldController.text.trim();
    final newPass = _newController.text.trim();
    final confirm = _confirmController.text.trim();

    if (oldPass.isEmpty || newPass.isEmpty || confirm.isEmpty) {
      setState(() => _error = '请填写完整');
      return;
    }
    if (newPass.length < 4) {
      setState(() => _error = '新密码至少 4 位');
      return;
    }
    if (newPass != confirm) {
      setState(() => _error = '两次输入的新密码不一致');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final session = await _auth.restoreSession();
      final token = session?.token ?? '';
      if (token.isEmpty) {
        throw AuthException('登录已失效，请重新登录');
      }
      await _auth.changePassword(
        token: token,
        oldPassword: oldPass,
        newPassword: newPass,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = '修改失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _fieldDecoration({
    required String label,
    required bool obscure,
    required VoidCallback onToggle,
  }) {
    return InputDecoration(
      labelText: label,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      suffixIcon: IconButton(
        onPressed: onToggle,
        icon: Icon(
          obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '修改密码',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _oldController,
              obscureText: _obscureOld,
              textInputAction: TextInputAction.next,
              decoration: _fieldDecoration(
                label: '原密码',
                obscure: _obscureOld,
                onToggle: () => setState(() => _obscureOld = !_obscureOld),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _newController,
              obscureText: _obscureNew,
              textInputAction: TextInputAction.next,
              decoration: _fieldDecoration(
                label: '新密码',
                obscure: _obscureNew,
                onToggle: () => setState(() => _obscureNew = !_obscureNew),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirmController,
              obscureText: _obscureConfirm,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _saving ? null : _submit(),
              decoration: _fieldDecoration(
                label: '确认新密码',
                obscure: _obscureConfirm,
                onToggle: () =>
                    setState(() => _obscureConfirm = !_obscureConfirm),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFF07A9F),
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context, false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.ink,
                        side: const BorderSide(color: AppTheme.ink, width: 1.2),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('取消'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: FilledButton(
                      onPressed: _saving ? null : _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.button,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('保存'),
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

class _MallActionDialog extends StatelessWidget {
  const _MallActionDialog({
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 16, 14, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const SizedBox(width: 28),
                Expanded(
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.ink,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: AppTheme.muted),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppTheme.muted,
                  height: 1.5,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(height: 22),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: onAction,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.button,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: Text(actionLabel),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MallOrdersBody extends StatefulWidget {
  const _MallOrdersBody();

  @override
  State<_MallOrdersBody> createState() => _MallOrdersBodyState();
}

class _MallOrdersBodyState extends State<_MallOrdersBody> {
  static const _pageSize = 20;

  final _searchCtrl = TextEditingController();
  final List<MallOrder> _orders = [];
  var _query = '';
  var _loading = true;
  var _hasMore = false;
  String? _error;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      final next = value.trim();
      if (next == _query) return;
      setState(() => _query = next);
      _load(reset: true);
    });
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final query = _query;
    try {
      final page = await PointsMallService.instance.fetchOrdersPage(
        offset: reset ? 0 : _orders.length,
        limit: _pageSize,
        query: query,
      );
      if (!mounted || query != _query) return;
      PointsMallService.instance.syncPendingCount(page.pendingCount);
      setState(() {
        if (reset) {
          _orders
            ..clear()
            ..addAll(page.items);
        } else {
          final seen = {for (final e in _orders) e.id};
          for (final e in page.items) {
            if (seen.add(e.id)) _orders.add(e);
          }
        }
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || query != _query) return;
      setState(() {
        _error = e.toString();
        if (reset) _orders.clear();
        _loading = false;
      });
    }
  }

  Future<void> _markVerified(MallOrder order) async {
    final err = await PointsMallService.instance.markVerified(order.id);
    if (!mounted) return;
    if (err != null) {
      AppToast.show(context, err);
      return;
    }
    setState(() {
      final i = _orders.indexWhere((o) => o.id == order.id);
      if (i >= 0) {
        _orders[i] = order.copyWith(status: MallOrderStatus.verified);
      }
    });
    AppToast.show(context, '已标记为领取完成');
  }

  @override
  Widget build(BuildContext context) {
    final searching = _query.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: _RecordSearchField(
            controller: _searchCtrl,
            hintText: '搜索礼品或核销码',
            onChanged: _onQueryChanged,
            onClear: () {
              _debounce?.cancel();
              _searchCtrl.clear();
              if (_query.isEmpty) return;
              setState(() => _query = '');
              _load(reset: true);
            },
          ),
        ),
        Expanded(child: _buildList(searching: searching)),
      ],
    );
  }

  Widget _buildList({required bool searching}) {
    if (_loading && _orders.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _orders.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(_error!, style: const TextStyle(color: AppTheme.muted)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => _load(reset: true),
            child: const Text('重试'),
          ),
        ],
      );
    }

    return PagedListView<MallOrder>(
      items: _orders,
      pageSize: _pageSize,
      hasMore: _hasMore,
      onLoadMore: () => _load(reset: false),
      emptyLabel: searching ? '没有匹配的兑换记录' : '暂无兑换记录',
      itemBuilder: (context, order, _) {
        final pending = order.status == MallOrderStatus.pending;
        final statusText = pending
            ? '待核销'
            : (order.kind == MallGiftKind.virtual ? '已到账' : '已领取');
        final statusColor =
            pending ? const Color(0xFFF0A85C) : const Color(0xFF4EBEB2);

        return CartoonCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      order.giftTitle,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      statusText,
                      style: TextStyle(
                        color: statusColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '核销码 ${order.code} · 花费 ${order.cost} 积分',
                style: const TextStyle(
                  color: AppTheme.muted,
                  fontSize: 12,
                ),
              ),
              if (pending) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton(
                    onPressed: () => _markVerified(order),
                    child: const Text('标记已领取'),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _StudyRecordItem {
  const _StudyRecordItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.result,
  });

  final int id;
  final String title;
  final String subtitle;
  final String result;
}

class _StudyRecordBody extends StatefulWidget {
  const _StudyRecordBody();

  @override
  State<_StudyRecordBody> createState() => _StudyRecordBodyState();
}

class _StudyRecordBodyState extends State<_StudyRecordBody> {
  static const _pageSize = 20;

  final _api = StudyApiService();
  final _searchCtrl = TextEditingController();
  final List<_StudyRecordItem> _history = [];
  var _query = '';
  var _loading = true;
  var _hasMore = false;
  String? _error;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      final next = value.trim();
      if (next == _query) return;
      setState(() => _query = next);
      _load(reset: true);
    });
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final query = _query;
    try {
      final page = await _api.listEvents(
        offset: reset ? 0 : _history.length,
        limit: _pageSize,
        query: query,
      );
      if (!mounted || query != _query) return;
      final mapped = [
        for (final row in page.items)
          _StudyRecordItem(
            id: row.id,
            title: row.title,
            subtitle: row.subtitle.isNotEmpty
                ? row.subtitle
                : (row.kind.isNotEmpty ? row.kind : '学习'),
            result: row.result.isNotEmpty ? row.result : '—',
          ),
      ];
      setState(() {
        if (reset) {
          _history
            ..clear()
            ..addAll(mapped);
        } else {
          final seen = {for (final e in _history) e.id};
          for (final e in mapped) {
            if (seen.add(e.id)) _history.add(e);
          }
        }
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || query != _query) return;
      setState(() {
        _error = e.toString();
        if (reset) _history.clear();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final searching = _query.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: _RecordSearchField(
            controller: _searchCtrl,
            hintText: '搜索学习记录',
            onChanged: _onQueryChanged,
            onClear: () {
              _debounce?.cancel();
              _searchCtrl.clear();
              if (_query.isEmpty) return;
              setState(() => _query = '');
              _load(reset: true);
            },
          ),
        ),
        Expanded(child: _buildList(searching: searching)),
      ],
    );
  }

  Widget _buildList({required bool searching}) {
    if (_loading && _history.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _history.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(_error!, style: const TextStyle(color: AppTheme.muted)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => _load(reset: true),
            child: const Text('重试'),
          ),
        ],
      );
    }
    return PagedListView<_StudyRecordItem>(
      items: _history,
      pageSize: _pageSize,
      hasMore: _hasMore,
      onLoadMore: () => _load(reset: false),
      emptyLabel: searching ? '没有匹配的学习记录' : '暂无学习记录',
      header: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          searching ? '搜索结果' : '最近学习',
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppTheme.muted,
          ),
        ),
      ),
      itemBuilder: (context, item, _) {
        return CartoonCard(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.subtitle,
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                item.result,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primary,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RecordSearchField extends StatelessWidget {
  const _RecordSearchField({
    required this.controller,
    required this.hintText,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        return TextField(
          controller: controller,
          onChanged: onChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: hintText,
            filled: true,
            fillColor: const Color(0xFFEAF2FF),
            prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.muted),
            suffixIcon: value.text.trim().isEmpty
                ? null
                : IconButton(
                    onPressed: onClear,
                    icon: const Icon(Icons.close_rounded, color: AppTheme.muted),
                  ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
        );
      },
    );
  }
}

enum _HomeworkFilter { all, pending, done }

class _HomeworkBody extends StatefulWidget {
  const _HomeworkBody();

  @override
  State<_HomeworkBody> createState() => _HomeworkBodyState();
}

class _HomeworkBodyState extends State<_HomeworkBody> {
  final _api = HomeworkApiService();
  final _searchCtrl = TextEditingController();
  var _loading = true;
  String? _error;
  List<StudentHomeworkItem> _items = const [];
  _HomeworkFilter _filter = _HomeworkFilter.all;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await _api.listStudent();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _items = const [];
        _loading = false;
      });
    }
  }

  List<StudentHomeworkItem> get _visibleItems {
    final q = _query.trim().toLowerCase();
    final filtered = _items.where((item) {
      if (_filter == _HomeworkFilter.pending && item.done) return false;
      if (_filter == _HomeworkFilter.done && !item.done) return false;
      if (q.isEmpty) return true;
      final title = item.wordSet.title.toLowerCase();
      final subtitle = (item.wordSet.subtitle ?? '').toLowerCase();
      return title.contains(q) || subtitle.contains(q);
    }).toList();
    // 「全部」时未完成靠前，方便快速处理
    if (_filter == _HomeworkFilter.all) {
      filtered.sort((a, b) {
        if (a.done != b.done) return a.done ? 1 : -1;
        return b.homeworkId.compareTo(a.homeworkId);
      });
    }
    return filtered;
  }

  Future<bool> _confirmStatusChange({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _HomeworkStatusConfirmDialog(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
      ),
    );
    return ok == true;
  }

  Future<void> _markComplete(StudentHomeworkItem item) async {
    final ok = await _confirmStatusChange(
      title: '标记完成',
      message: '确认把「${item.wordSet.title}」标记为已完成？',
      confirmLabel: '确认完成',
    );
    if (!ok || !mounted) return;
    try {
      await _api.complete(item.homeworkId);
      if (!mounted) return;
      AppToast.show(context, '已标记完成');
      await _load();
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    }
  }

  Future<void> _markUncomplete(StudentHomeworkItem item) async {
    final ok = await _confirmStatusChange(
      title: '撤回完成',
      message: '确认撤回「${item.wordSet.title}」的完成状态？',
      confirmLabel: '确认撤回',
    );
    if (!ok || !mounted) return;
    try {
      await _api.uncomplete(item.homeworkId);
      if (!mounted) return;
      AppToast.show(context, '已撤回完成');
      await _load();
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    }
  }

  Widget _buildToolbar() {
    final pendingCount = _items.where((e) => !e.done).length;
    final doneCount = _items.length - pendingCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _searchCtrl,
          onChanged: (v) => setState(() => _query = v),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: '搜索作业标题',
            filled: true,
            fillColor: const Color(0xFFEAF2FF),
            prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.muted),
            suffixIcon: _query.trim().isEmpty
                ? null
                : IconButton(
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() => _query = '');
                    },
                    icon: const Icon(Icons.close_rounded, color: AppTheme.muted),
                  ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _HomeworkFilterChip(
              label: '全部 ${_items.length}',
              selected: _filter == _HomeworkFilter.all,
              onTap: () => setState(() => _filter = _HomeworkFilter.all),
            ),
            _HomeworkFilterChip(
              label: '未完成 $pendingCount',
              selected: _filter == _HomeworkFilter.pending,
              onTap: () => setState(() => _filter = _HomeworkFilter.pending),
            ),
            _HomeworkFilterChip(
              label: '已完成 $doneCount',
              selected: _filter == _HomeworkFilter.done,
              onTap: () => setState(() => _filter = _HomeworkFilter.done),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(_error!, style: const TextStyle(color: AppTheme.muted)),
          const SizedBox(height: 12),
          FilledButton(onPressed: _load, child: const Text('重试')),
        ],
      );
    }
    final visible = _visibleItems;
    final emptyLabel = _items.isEmpty
        ? '暂无作业'
        : (_query.trim().isNotEmpty || _filter != _HomeworkFilter.all)
            ? '没有匹配的作业'
            : '暂无作业';
    return PagedListView<StudentHomeworkItem>(
      key: ValueKey('hw_${_filter.name}_$_query'),
      items: visible,
      pageSize: 10,
      emptyLabel: emptyLabel,
      header: _buildToolbar(),
      itemBuilder: (context, item, _) {
        final set = item.wordSet;
        return CartoonCard(
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => WordSetHubPage(
                  wordSet: set,
                  categoryTitle: '我的作业',
                ),
              ),
            );
            if (mounted) await _load();
          },
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: const Color(0xFFF0A85C).withValues(alpha: 0.15),
                ),
                child: const Icon(
                  Icons.assignment_rounded,
                  color: Color(0xFFF0A85C),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      set.title,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      set.subtitle ?? '${set.wordCount} 词',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (!item.done)
                TextButton(
                  onPressed: () => _markComplete(item),
                  child: const Text('完成'),
                )
              else
                TextButton(
                  onPressed: () => _markUncomplete(item),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF4EBEB2),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle_rounded, size: 18),
                      SizedBox(width: 4),
                      Text('撤回'),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _HomeworkFilterChip extends StatelessWidget {
  const _HomeworkFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppTheme.primary.withValues(alpha: 0.12) : const Color(0xFFEAF2FF),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: selected ? AppTheme.primary : AppTheme.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeworkStatusConfirmDialog extends StatelessWidget {
  const _HomeworkStatusConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
  });

  final String title;
  final String message;
  final String confirmLabel;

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
                        side: const BorderSide(color: AppTheme.ink, width: 1.2),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: Text(confirmLabel),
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
                        backgroundColor: AppTheme.button,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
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

class _FeedbackBody extends StatefulWidget {
  const _FeedbackBody();

  @override
  State<_FeedbackBody> createState() => _FeedbackBodyState();
}

class _FeedbackBodyState extends State<_FeedbackBody> {
  final _controller = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      AppToast.show(context, '请填写反馈内容');
      return;
    }
    setState(() => _sending = true);
    try {
      await FeedbackApiService().submit(text);
      if (!mounted) return;
      _controller.clear();
      AppToast.show(context, '已提交，谢谢反馈');
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        CartoonCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '说说你的问题或建议',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 6),
              const Text(
                '描述遇到的问题，或想要的功能',
                style: TextStyle(color: AppTheme.muted, fontSize: 12),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _controller,
                maxLines: 6,
                maxLength: 500,
                decoration: InputDecoration(
                  hintText: '请输入内容',
                  filled: true,
                  fillColor: const Color(0xFFEAF2FF),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: _sending ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.button,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _sending
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('提交反馈'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingsBody extends StatefulWidget {
  const _SettingsBody({
    required this.onLogout,
    this.isTeacher = false,
  });

  final bool isTeacher;
  final VoidCallback onLogout;

  @override
  State<_SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<_SettingsBody> {
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    PracticeVoiceSettings.instance.ensureLoaded();
    GameSoundSettings.instance.ensureLoaded();
  }

  Future<void> _confirmClearCache() async {
    if (_clearing) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => const _ClearCacheConfirmDialog(),
    );
    if (ok == true) await _clearCache();
  }

  Future<void> _openChangePassword() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => const _ChangePasswordDialog(),
    );
    if (ok == true && mounted) {
      AppToast.show(context, '密码已更新');
    }
  }

  Future<void> _openDeleteAccount() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => const _DeleteAccountDialog(),
    );
    if (ok == true && mounted) {
      widget.onLogout();
    }
  }

  Future<void> _clearCache() async {
    if (_clearing) return;
    setState(() => _clearing = true);
    try {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      await PracticeChatHistoryStore.instance.clear();
      final temp = await getTemporaryDirectory();
      if (await temp.exists()) {
        await for (final entity in temp.list()) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
      if (!mounted) return;
      AppToast.show(context, '缓存与最近练习已清理');
    } catch (_) {
      if (!mounted) return;
      AppToast.show(context, '清理失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  Future<void> _openUserAgreement() => openUserAgreement(context);

  Future<void> _openPrivacyPolicy() => openPrivacyPolicy(context);

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => const _LogoutConfirmDialog(),
    );
    if (ok == true) widget.onLogout();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        if (!widget.isTeacher) ...[
          CartoonCard(
            child: ListenableBuilder(
              listenable: PracticeVoiceSettings.instance,
              builder: (context, _) {
                final voice = PracticeVoiceSettings.instance;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '默认音色',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '例句、句子、AI 播报默认使用 · 当前 ${voice.summaryLabel}',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      '性别',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    _MineVoiceOptionRow(
                      options: const [
                        (PracticeVoiceGender.female, '女音'),
                        (PracticeVoiceGender.male, '男音'),
                      ],
                      selected: voice.gender,
                      onSelected: voice.setGender,
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      '口音',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    _MineVoiceOptionRow(
                      options: const [
                        (PracticeVoiceAccent.us, '美式'),
                        (PracticeVoiceAccent.uk, '英式'),
                        (PracticeVoiceAccent.global, '全球'),
                      ],
                      selected: voice.accent,
                      onSelected: voice.setAccent,
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),
        ],
        CartoonCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (!widget.isTeacher) ...[
                ListenableBuilder(
                  listenable: GameSoundSettings.instance,
                  builder: (context, _) {
                    final sound = GameSoundSettings.instance;
                    return SwitchListTile(
                      value: sound.sfxEnabled,
                      onChanged: (v) => sound.setSfxEnabled(v),
                      title: const Text(
                        '游戏音效',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text('消消乐、爆破等短音效'),
                    );
                  },
                ),
                const Divider(height: 1),
              ],
              ListTile(
                title: const Text(
                  '修改密码',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text('验证原密码后设置新密码'),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: AppTheme.muted,
                ),
                onTap: _openChangePassword,
              ),
              const Divider(height: 1),
              ListTile(
                title: const Text(
                  '清理缓存',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text('图片、临时文件与最近练习'),
                trailing: _clearing
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(
                        Icons.chevron_right_rounded,
                        color: AppTheme.muted,
                      ),
                onTap: _clearing ? null : _confirmClearCache,
              ),
              const Divider(height: 1),
              ListTile(
                title: const Text(
                  '注销账号',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFF07A9F),
                  ),
                ),
                subtitle: const Text('删除账号及个人数据，不可恢复'),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: AppTheme.muted,
                ),
                onTap: _openDeleteAccount,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        CartoonCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                title: const Text(
                  '用户协议',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: AppTheme.muted,
                ),
                onTap: _openUserAgreement,
              ),
              const Divider(height: 1),
              ListTile(
                title: const Text(
                  '隐私政策',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: AppTheme.muted,
                ),
                onTap: _openPrivacyPolicy,
              ),
              const Divider(height: 1),
              ListTile(
                title: const Text(
                  '关于 Cici',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(AppInfo.aboutSubtitle),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        CartoonCard(
          padding: EdgeInsets.zero,
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            leading: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: const Color(0xFFFFE8E8),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.logout_rounded,
                color: Color(0xFFF07A9F),
              ),
            ),
            title: const Text(
              '退出登录',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFFF07A9F),
              ),
            ),
            onTap: _confirmLogout,
          ),
        ),
      ],
    );
  }
}

class _MineVoiceOptionRow<T> extends StatelessWidget {
  const _MineVoiceOptionRow({
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Material(
              color: selected == options[i].$1
                  ? AppTheme.primary
                  : const Color(0xFFF3F7FF),
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                onTap: () => onSelected(options[i].$1),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 40,
                  alignment: Alignment.center,
                  child: Text(
                    options[i].$2,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: selected == options[i].$1
                          ? Colors.white
                          : AppTheme.ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _WordSetsBody extends StatefulWidget {
  const _WordSetsBody();

  @override
  State<_WordSetsBody> createState() => _WordSetsBodyState();
}

class _WordSetsBodyState extends State<_WordSetsBody> {
  final _api = WordSetApiService();
  var _loading = true;
  String? _error;
  List<DemoWordSet> _sets = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sets = await _api.listMine();
      if (!mounted) return;
      setState(() {
        _sets = sets;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _sets = const [];
        _loading = false;
      });
    }
  }

  String _subtitleOf(DemoWordSet set) {
    final count = '${set.wordCount} 词';
    return switch (set.source) {
      WordSetSource.homework => '$count · 已布置',
      WordSetSource.textbook => '$count · 教材词库',
      WordSetSource.mine => '$count · 我的词集',
      WordSetSource.demo => count,
    };
  }

  Color _accentOf(DemoWordSet set) => switch (set.source) {
        WordSetSource.homework => const Color(0xFFF0A85C),
        WordSetSource.textbook => const Color(0xFF5B84EA),
        WordSetSource.mine => const Color(0xFF4EBEB2),
        WordSetSource.demo => const Color(0xFFE6F8EF),
      };

  Future<void> _openSet(DemoWordSet set) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _TeacherWordSetPage(setId: set.id, api: _api),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _createSet() async {
    final created = await showCreateWordSetDialog(context, api: _api);
    if (created == null || !mounted) return;
    await _openSet(created);
  }

  Future<void> _deleteSet(DemoWordSet set) async {
    final ok = await _confirmDeleteSet(set);
    if (!ok || !mounted) return;
    final serverId = parseTeacherWordSetId(set.id);
    if (serverId == null) return;
    try {
      await _api.deleteSet(serverId);
      if (mounted) await _load();
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(_error!, style: const TextStyle(color: AppTheme.muted)),
          const SizedBox(height: 12),
          FilledButton(onPressed: _load, child: const Text('重试')),
        ],
      );
    }
    final sets = _sets;
    return PagedListView<DemoWordSet>(
      items: sets,
      pageSize: 10,
      emptyLabel: '还没有词集，先新建一个吧',
      header: FilledButton.icon(
        onPressed: _createSet,
        icon: const Icon(Icons.add_rounded),
        label: const Text('新建词集'),
        style: FilledButton.styleFrom(
          backgroundColor: AppTheme.button,
          minimumSize: const Size(double.infinity, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      itemBuilder: (context, set, _) {
        final accent = _accentOf(set);
        return CartoonCard(
          onTap: () => _openSet(set),
          onLongPress: () => _showSetActions(set),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: accent.withValues(alpha: 0.15),
                ),
                child: Icon(Icons.folder_rounded, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      set.title,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _subtitleOf(set),
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppTheme.muted,
              ),
            ],
          ),
        );
      },
    );
  }

  Future<bool> _confirmDeleteSet(DemoWordSet set) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _MallActionDialog(
        title: '删除词集',
        message: '确定删除「${set.title}」吗？删除后不可恢复。',
        actionLabel: '删除',
        onAction: () => Navigator.pop(ctx, true),
      ),
    );
    return ok == true;
  }

  Future<void> _showSetActions(DemoWordSet set) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _WordSetActionSheet(title: set.title),
    );
    if (!mounted || action == null) return;
    if (action == 'open') {
      await _openSet(set);
    } else if (action == 'delete') {
      await _deleteSet(set);
    }
  }
}

/// 教师词集详情：结构对齐 [WordSetHubPage]，避免嵌套 Column/Expanded 布局问题。
class _TeacherWordSetPage extends StatefulWidget {
  const _TeacherWordSetPage({required this.setId, required this.api});

  final String setId;
  final WordSetApiService api;

  @override
  State<_TeacherWordSetPage> createState() => _TeacherWordSetPageState();
}

class _TeacherWordSetPageState extends State<_TeacherWordSetPage> {
  DemoWordSet? _set;
  var _loading = true;
  String? _error;

  int? get _serverId => parseTeacherWordSetId(widget.setId);

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final id = _serverId;
    if (id == null) {
      setState(() {
        _loading = false;
        _set = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final set = await widget.api.fetchOne(id);
      if (!mounted) return;
      setState(() {
        _set = set;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _set = null;
        _loading = false;
      });
    }
  }

  Future<void> _rename() async {
    final set = _set;
    final id = _serverId;
    if (set == null || id == null) return;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => _EditTextFieldDialog(
        title: '修改词集名称',
        initialValue: set.title,
        hintText: '输入词集名称',
        maxLength: 24,
      ),
    );
    if (result == null || result.trim().isEmpty || !mounted) return;
    try {
      final updated = await widget.api.updateMeta(
        setId: id,
        title: result.trim(),
      );
      if (!mounted) return;
      setState(() => _set = updated);
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    }
  }

  Future<void> _addWords() async {
    final set = _set;
    final id = _serverId;
    if (set == null || id == null) return;
    final picked = await showPickWordsDialog(
      context,
      excludeEns: set.words.map((w) => w.en).toSet(),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    try {
      final next = [...set.words, ...picked];
      await widget.api.replaceEntries(id, next);
      if (!mounted) return;
      await _reload();
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    }
  }

  Future<void> _removeWord(DemoWord word) async {
    final set = _set;
    final id = _serverId;
    if (set == null || id == null) return;
    if (set.words.length <= 1) {
      AppToast.show(context, '至少保留 1 个词');
      return;
    }
    try {
      final next = set.words.where((w) => w.en != word.en).toList();
      await widget.api.replaceEntries(id, next);
      if (!mounted) return;
      await _reload();
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    }
  }

  Future<void> _deleteSet() async {
    final set = _set;
    final id = _serverId;
    if (set == null || id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _MallActionDialog(
        title: '删除词集',
        message: '确定删除「${set.title}」吗？删除后不可恢复。',
        actionLabel: '删除',
        onAction: () => Navigator.pop(ctx, true),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.api.deleteSet(id);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) AppToast.show(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return CartoonBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: const Text('词集')),
          body: const Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final set = _set;
    if (set == null) {
      return CartoonBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: const Text('词集')),
          body: Center(
            child: Text(
              _error ?? '词集不存在',
              style: const TextStyle(color: AppTheme.muted),
            ),
          ),
        ),
      );
    }

    final words = set.words;
    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(set.title),
          actions: [
            TextButton(onPressed: _addWords, child: const Text('加词')),
            PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'rename') {
                  _rename();
                } else if (value == 'delete') {
                  _deleteSet();
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'rename', child: Text('重命名')),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    '删除词集',
                    style: TextStyle(color: Color(0xFFF07A9F)),
                  ),
                ),
              ],
            ),
          ],
        ),
        body: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          itemCount: words.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: CartoonCard(
                  child: Text(
                    '${set.wordCount} 词 · ${set.sourceLabel}',
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            }
            final word = words[i - 1];
            return Padding(
              padding: EdgeInsets.only(bottom: i == words.length ? 0 : 10),
              child: CartoonCard(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            word.en,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            word.zh,
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => _removeWord(word),
                      icon: const Icon(
                        Icons.remove_circle_outline_rounded,
                        color: Color(0xFFF07A9F),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _WordSetActionSheet extends StatelessWidget {
  const _WordSetActionSheet({required this.title});

  final String title;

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
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.folder_open_rounded),
                title: const Text('打开', style: TextStyle(fontWeight: FontWeight.w700)),
                onTap: () => Navigator.pop(context, 'open'),
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: Color(0xFFF07A9F),
                ),
                title: const Text(
                  '删除',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFF07A9F),
                  ),
                ),
                onTap: () => Navigator.pop(context, 'delete'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<DemoWordSet?> showCreateWordSetDialog(
  BuildContext context, {
  WordSetApiService? api,
}) async {
  final title = await showDialog<String>(
    context: context,
    builder: (ctx) => const _EditTextFieldDialog(
      title: '新建词集',
      initialValue: '',
      hintText: '词集名称',
      maxLength: 24,
    ),
  );
  if (title == null || title.trim().isEmpty || !context.mounted) return null;

  final words = await showPickWordsDialog(context);
  if (words == null || words.isEmpty || !context.mounted) {
    if (context.mounted) {
      AppToast.show(context, '请至少选择 1 个词');
    }
    return null;
  }

  final service = api ?? WordSetApiService();
  try {
    return await service.create(
      title: title.trim(),
      subtitle: '我的词集',
      entries: words,
    );
  } catch (e) {
    if (context.mounted) AppToast.show(context, e.toString());
    return null;
  }
}

Future<List<DemoWord>?> showPickWordsDialog(
  BuildContext context, {
  Set<String> excludeEns = const {},
}) {
  return showModalBottomSheet<List<DemoWord>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _PickWordsSheet(excludeEns: excludeEns),
  );
}

class _PickWordsSheet extends StatefulWidget {
  const _PickWordsSheet({this.excludeEns = const {}});

  final Set<String> excludeEns;

  @override
  State<_PickWordsSheet> createState() => _PickWordsSheetState();
}

class _PickWordsSheetState extends State<_PickWordsSheet> {
  final _selected = <String>{};
  String _keyword = '';

  List<DemoWord> get _pool {
    final catalog = StudyCatalogService.instance;
    final byEn = <String, DemoWord>{};
    for (final set in [
      ...catalog.homeworkSets,
      ...catalog.textbookSets,
      ...catalog.mineSets,
    ]) {
      for (final w in set.words) {
        byEn.putIfAbsent(w.en, () => w);
      }
    }
    return byEn.values.toList();
  }

  List<DemoWord> get _candidates {
    final keyword = _keyword.trim().toLowerCase();
    return _pool.where((w) {
      if (widget.excludeEns.contains(w.en)) return false;
      if (keyword.isEmpty) return true;
      return w.en.toLowerCase().contains(keyword) ||
          w.zh.toLowerCase().contains(keyword);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final candidates = _candidates;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Container(
        height: MediaQuery.sizeOf(context).height * 0.78,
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
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      '选择单词',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                onChanged: (v) => setState(() => _keyword = v),
                decoration: InputDecoration(
                  hintText: '搜索英文或中文',
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: const Color(0xFFEAF2FF),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: candidates.isEmpty
                  ? const Center(
                      child: Text(
                        '没有可添加的词',
                        style: TextStyle(color: AppTheme.muted),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      itemCount: candidates.length,
                      itemBuilder: (context, i) {
                        final word = candidates[i];
                        final checked = _selected.contains(word.en);
                        return CheckboxListTile(
                          value: checked,
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _selected.add(word.en);
                              } else {
                                _selected.remove(word.en);
                              }
                            });
                          },
                          title: Text(
                            word.en,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(word.zh),
                          controlAffinity: ListTileControlAffinity.trailing,
                        );
                      },
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: _selected.isEmpty
                        ? null
                        : () {
                            final words = _pool
                                .where((w) => _selected.contains(w.en))
                                .toList();
                            Navigator.pop(context, words);
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.button,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      _selected.isEmpty
                          ? '请选择单词'
                          : '添加 ${_selected.length} 个词',
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileBody extends StatelessWidget {
  const _ProfileBody({
    required this.session,
    required this.onSessionChanged,
  });

  final UserSession session;
  final ValueChanged<UserSession> onSessionChanged;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Center(
          child: Column(
            children: [
              ProfileAvatar(
                avatarId: session.avatarId,
                avatarPath: session.avatarPath,
                avatarUrl: session.avatarUrl,
                size: 96,
                onTap: () async {
                  final updated = await Navigator.of(context).push<UserSession>(
                    MaterialPageRoute(
                      builder: (_) => AvatarPreviewPage(
                        session: session,
                        onSessionChanged: onSessionChanged,
                      ),
                    ),
                  );
                  if (updated != null) onSessionChanged(updated);
                },
              ),
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: () async {
                  final updated = await Navigator.of(context).push<UserSession>(
                    MaterialPageRoute(
                      builder: (_) => AvatarPreviewPage(
                        session: session,
                        onSessionChanged: onSessionChanged,
                        startInPicker: true,
                      ),
                    ),
                  );
                  if (updated != null) onSessionChanged(updated);
                },
                icon: const Icon(Icons.photo_camera_rounded),
                label: const Text('更换头像'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        CartoonCard(
          onTap: () async {
            final updated = await showEditNicknameDialog(context, session);
            if (updated != null) onSessionChanged(updated);
          },
          child: Row(
            children: [
              const SizedBox(
                width: 88,
                child: Text('昵称', style: TextStyle(color: AppTheme.muted, fontWeight: FontWeight.w600)),
              ),
              Expanded(
                child: Text(session.displayName, style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              const Icon(Icons.edit_rounded, size: 18, color: AppTheme.muted),
            ],
          ),
        ),
        const SizedBox(height: 10),
        CartoonCard(
          child: Row(
            children: [
              const SizedBox(
                width: 88,
                child: Text('用户ID', style: TextStyle(color: AppTheme.muted, fontWeight: FontWeight.w600)),
              ),
              Expanded(
                child: Text(session.userId, style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        CartoonCard(
          child: Row(
            children: [
              const SizedBox(
                width: 88,
                child: Text('手机号', style: TextStyle(color: AppTheme.muted, fontWeight: FontWeight.w600)),
              ),
              Expanded(
                child: Text(session.maskedPhone, style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        CartoonCard(
          child: Row(
            children: [
              const SizedBox(
                width: 88,
                child: Text('角色', style: TextStyle(color: AppTheme.muted, fontWeight: FontWeight.w600)),
              ),
              Expanded(
                child: Text(session.roleLabel, style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        CartoonCard(
          onTap: () async {
            final updated = await showEditClassDialog(context, session);
            if (updated != null) onSessionChanged(updated);
          },
          child: Row(
            children: [
              const SizedBox(
                width: 88,
                child: Text('班级', style: TextStyle(color: AppTheme.muted, fontWeight: FontWeight.w600)),
              ),
              Expanded(
                child: Text(
                  (session.className == null || session.className!.isEmpty)
                      ? '未填写'
                      : session.className!,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: (session.className == null || session.className!.isEmpty)
                        ? AppTheme.muted
                        : AppTheme.ink,
                  ),
                ),
              ),
              const Icon(Icons.edit_rounded, size: 18, color: AppTheme.muted),
            ],
          ),
        ),
        const SizedBox(height: 10),
        CartoonCard(
          onTap: () async {
            final updated = await showEditAgeDialog(context, session);
            if (updated != null) onSessionChanged(updated);
          },
          child: Row(
            children: [
              const SizedBox(
                width: 88,
                child: Text('年龄', style: TextStyle(color: AppTheme.muted, fontWeight: FontWeight.w600)),
              ),
              Expanded(
                child: Text(
                  session.age == null ? '未填写' : '${session.age}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: session.age == null ? AppTheme.muted : AppTheme.ink,
                  ),
                ),
              ),
              const Icon(Icons.edit_rounded, size: 18, color: AppTheme.muted),
            ],
          ),
        ),
      ],
    );
  }
}

Future<UserSession?> showEditNicknameDialog(
  BuildContext context,
  UserSession session,
) async {
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => _EditTextFieldDialog(
      title: '修改昵称',
      initialValue: session.displayName,
      hintText: '输入你的昵称',
      maxLength: 16,
    ),
  );
  if (result == null) return null;
  return AuthService().updateProfile(session, nickname: result);
}

Future<UserSession?> showEditClassDialog(
  BuildContext context,
  UserSession session,
) async {
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => _EditTextFieldDialog(
      title: '修改班级',
      initialValue: session.className ?? '',
      hintText: '班级（选填）',
      maxLength: 20,
      allowEmpty: true,
    ),
  );
  if (result == null) return null;
  if (result.trim().isEmpty) {
    return AuthService().updateProfile(session, clearClassName: true);
  }
  return AuthService().updateProfile(session, className: result);
}

Future<UserSession?> showEditAgeDialog(
  BuildContext context,
  UserSession session,
) async {
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => _EditTextFieldDialog(
      title: '修改年龄',
      initialValue: session.age?.toString() ?? '',
      hintText: '请输入年龄（可留空）',
      maxLength: 3,
      keyboardType: TextInputType.number,
      allowEmpty: true,
      digitsOnly: true,
    ),
  );
  if (result == null) return null;
  if (result.trim().isEmpty) {
    return AuthService().updateProfile(session, clearAge: true);
  }
  final age = int.tryParse(result.trim());
  if (age == null || age <= 0 || age > 120) {
    if (context.mounted) {
      AppToast.show(context, '请输入 1–120 的有效年龄');
    }
    return null;
  }
  return AuthService().updateProfile(session, age: age);
}

class _EditTextFieldDialog extends StatefulWidget {
  const _EditTextFieldDialog({
    required this.title,
    required this.initialValue,
    required this.hintText,
    this.maxLength = 20,
    this.keyboardType,
    this.allowEmpty = false,
    this.digitsOnly = false,
  });

  final String title;
  final String initialValue;
  final String hintText;
  final int maxLength;
  final TextInputType? keyboardType;
  final bool allowEmpty;
  final bool digitsOnly;

  @override
  State<_EditTextFieldDialog> createState() => _EditTextFieldDialogState();
}

class _EditTextFieldDialogState extends State<_EditTextFieldDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    FocusScope.of(context).unfocus();
    final text = _controller.text.trim();
    if (!widget.allowEmpty && text.isEmpty) return;
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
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
            const SizedBox(height: 22),
            TextField(
              controller: _controller,
              autofocus: false,
              maxLength: widget.maxLength,
              keyboardType: widget.keyboardType,
              textAlign: TextAlign.center,
              inputFormatters: widget.digitsOnly
                  ? [FilteringTextInputFormatter.digitsOnly]
                  : null,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _confirm(),
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppTheme.ink,
              ),
              decoration: InputDecoration(
                hintText: widget.hintText,
                hintStyle: const TextStyle(
                  color: Color(0xFFB0B0B0),
                  fontWeight: FontWeight.w500,
                ),
                counterText: '',
                filled: true,
                fillColor: const Color(0xFFF3F3F3),
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                onPressed: _confirm,
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.button,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('确定'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AvatarPreviewPage extends StatefulWidget {
  const AvatarPreviewPage({
    super.key,
    required this.session,
    required this.onSessionChanged,
    this.startInPicker = false,
  });

  final UserSession session;
  final ValueChanged<UserSession> onSessionChanged;
  /// Kept for call-site compatibility; page always shows the picker layout.
  final bool startInPicker;

  @override
  State<AvatarPreviewPage> createState() => _AvatarPreviewPageState();
}

class _AvatarPreviewPageState extends State<AvatarPreviewPage> {
  static const _thumbKey = 'custom';

  bool _busy = false;
  String? _draftPath;
  late String _selectedKey;
  final _imageService = AvatarImageService();
  final _previewKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    final path = widget.session.avatarPath?.trim();
    final hasFile = path != null && path.isNotEmpty && File(path).existsSync();
    _draftPath = hasFile ? path : null;
    _selectedKey = hasFile ? _thumbKey : (widget.session.avatarId ?? avatarPresets.first.id);
  }

  bool get _hasDraftFile =>
      _draftPath != null && _draftPath!.isNotEmpty && File(_draftPath!).existsSync();

  bool get _selectingFile => _selectedKey == _thumbKey && _hasDraftFile;

  AvatarPreset get _selectedPreset => avatarPresetById(
        _selectedKey == _thumbKey ? widget.session.avatarId : _selectedKey,
      );

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final auth = AuthService();
      final UserSession updated;
      if (_selectingFile) {
        updated = await auth.uploadAvatar(widget.session, _draftPath!);
      } else {
        updated = await auth.updateProfile(
          widget.session,
          avatarId: _selectedKey,
          clearAvatarPath: true,
        );
      }
      if (!mounted) return;
      widget.onSessionChanged(updated);
      Navigator.pop(context, updated);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.show(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.show(context, '保存失败，请稍后重试');
    }
  }

  Future<void> _pick(ImageSource source) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await _imageService.pickAndSave(source);
      if (!mounted) return;
      if (path == null) {
        setState(() => _busy = false);
        return;
      }
      setState(() {
        _draftPath = path;
        _selectedKey = _thumbKey;
        _busy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.show(context, '无法获取图片，请检查相机/相册权限后重试');
    }
  }

  Future<void> _showUploadSheet() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_camera_rounded, color: Colors.white),
                title: const Text('拍照', style: TextStyle(color: Colors.white)),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_rounded, color: Colors.white),
                title: const Text('从相册选择', style: TextStyle(color: Colors.white)),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (source == null || !mounted) return;
    await _pick(source);
  }

  Future<void> _saveImage() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final granted = await Gal.hasPermission() || await Gal.requestPermission();
      if (!granted) {
        if (!mounted) return;
        setState(() => _busy = false);
        AppToast.show(context, '需要相册权限才能保存图片');
        return;
      }

      if (_selectingFile) {
        await Gal.putImage(_draftPath!);
      } else {
        final bytes = await _capturePreviewPng();
        if (bytes == null) throw Exception('capture failed');
        await Gal.putImageBytes(bytes, name: 'cici_avatar');
      }
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.show(context, '已保存到相册');
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppToast.show(context, '保存失败，请检查相册权限后重试');
    }
  }

  Future<Uint8List?> _capturePreviewPng() async {
    final boundary =
        _previewKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  Widget _buildAvatarFace({
    required double size,
    required bool selected,
    BorderRadius? radius,
  }) {
    final r = radius ?? BorderRadius.circular(8);
    final selectingFile = _selectingFile;
    final preset = selectingFile ? avatarPresetById(widget.session.avatarId) : _selectedPreset;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: selectingFile ? null : LinearGradient(colors: preset.colors),
        border: Border.all(
          color: selected ? Colors.white : Colors.transparent,
          width: selected ? 2 : 0,
        ),
        image: selectingFile
            ? DecorationImage(
                image: FileImage(File(_draftPath!)),
                fit: BoxFit.cover,
              )
            : null,
      ),
      child: selectingFile
          ? null
          : Icon(preset.icon, color: Colors.white, size: size * 0.42),
    );
  }

  Widget _buildThumb({
    required String id,
    required Widget child,
  }) {
    final selected = _selectedKey == id;
    return GestureDetector(
      onTap: _busy
          ? null
          : () => setState(() => _selectedKey = id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? Colors.white : Colors.white24,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }

  Widget _actionButton(String label, VoidCallback? onPressed) {
    return SizedBox(
      width: 220,
      height: 48,
      child: Material(
        color: const Color(0xFF2C2C2E),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(8),
          child: Center(
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxPreview = MediaQuery.sizeOf(context).width;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _busy ? null : _confirm,
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      disabledBackgroundColor: Colors.white24,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('确认'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                children: [
                  const Spacer(flex: 2),
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      RepaintBoundary(
                        key: _previewKey,
                        child: _buildAvatarFace(
                          size: maxPreview,
                          selected: false,
                          radius: BorderRadius.circular(4),
                        ),
                      ),
                      if (_busy)
                        const CircularProgressIndicator(color: Colors.white),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 56,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      children: [
                        if (_hasDraftFile)
                          _buildThumb(
                            id: _thumbKey,
                            child: Image.file(
                              File(_draftPath!),
                              fit: BoxFit.cover,
                              width: 56,
                              height: 56,
                            ),
                          ),
                        for (var i = 0; i < avatarPresets.length; i++) ...[
                          if (i > 0 || _hasDraftFile) const SizedBox(width: 10),
                          _buildThumb(
                            id: avatarPresets[i].id,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: avatarPresets[i].colors,
                                ),
                              ),
                              child: Center(
                                child: Icon(
                                  avatarPresets[i].icon,
                                  color: Colors.white,
                                  size: 26,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Spacer(flex: 1),
                  _actionButton('上传头像', _busy ? null : _showUploadSheet),
                  const SizedBox(height: 12),
                  _actionButton('保存图片', _busy ? null : _saveImage),
                  const SizedBox(height: 48),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
