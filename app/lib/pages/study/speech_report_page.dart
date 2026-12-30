import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/demo_word_sets.dart' show kDefaultSpeakPassScore;
import '../../services/study_progress_service.dart';
import '../../theme/app_theme.dart';

/// 从跟读事件汇总真实维分；缺维则省略，不做假推算。
Map<String, int> metricsFromSpeakEvents(List<StudySpeakEvent> events) {
  if (events.isEmpty) return const {};
  final overall =
      (events.map((e) => e.score).reduce((a, b) => a + b) / events.length)
          .round()
          .clamp(0, 100);
  final pronunciation = _avgDim(events.map((e) => e.pronunciation));
  final fluency = _avgDim(events.map((e) => e.fluency));
  final integrity = _avgDim(events.map((e) => e.integrity));
  return {
    '发音': pronunciation ?? overall,
    '流利度': ?fluency,
    '完整度': ?integrity,
  };
}

int? _avgDim(Iterable<int?> values) {
  final nums = [for (final v in values) ?v];
  if (nums.isEmpty) return null;
  return (nums.reduce((a, b) => a + b) / nums.length).round().clamp(0, 100);
}

class SpeechReportPage extends StatelessWidget {
  const SpeechReportPage({
    super.key,
    required this.title,
    this.metrics = const {},
    this.summary,
    this.highlights = const [],
    this.lowScoreWords = const [],
    this.wrongWords = const [],
    this.events = const [],
    this.passScore = kDefaultSpeakPassScore,
    this.onHighlightTap,
  });

  final int passScore;
  final String title;
  final Map<String, int> metrics;
  final String? summary;
  final List<String> highlights;
  final List<String> lowScoreWords;
  final List<String> wrongWords;
  final List<StudySpeakEvent> events;
  final VoidCallback? onHighlightTap;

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
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SpeechReportBody(
                  metrics: metrics,
                  summary: summary,
                  highlights: highlights,
                  lowScoreWords: lowScoreWords,
                  wrongWords: wrongWords,
                  events: events,
                  passScore: passScore,
                  onHighlightTap: onHighlightTap,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SpeechReportBody extends StatefulWidget {
  const SpeechReportBody({
    super.key,
    this.metrics = const {},
    this.summary,
    this.highlights = const [],
    this.lowScoreWords = const [],
    this.wrongWords = const [],
    this.events = const [],
    this.days = 7,
    this.passScore = kDefaultSpeakPassScore,
    this.sampleCount,
    this.periodAverage,
    this.rangeLoading = false,
    this.onDaysChanged,
    this.onHighlightTap,
  });

  final Map<String, int> metrics;
  final String? summary;
  final List<String> highlights;
  final List<String> lowScoreWords;
  final List<String> wrongWords;
  final List<StudySpeakEvent> events;
  /// 当前时间窗（服务端驱动时由父组件传入）。
  final int days;
  /// 跟读过关分：低分词、平均分提示和分数说明都按它判断。
  final int passScore;
  /// 服务端该窗内总跟读次数（可大于 events 条数上限）。
  final int? sampleCount;
  /// 服务端该窗内平均分。
  final int? periodAverage;
  final bool rangeLoading;
  /// 非空时切 7/30 天交给父组件拉服务端；为空则本地按事件过滤。
  final ValueChanged<int>? onDaysChanged;
  final VoidCallback? onHighlightTap;

  bool get serverDriven => onDaysChanged != null;

  @override
  State<SpeechReportBody> createState() => _SpeechReportBodyState();
}

class _SpeechReportBodyState extends State<SpeechReportBody> {
  int _localDays = 7;

  int get _days => widget.serverDriven ? widget.days : _localDays;

  void _setDays(int days) {
    if (widget.onDaysChanged != null) {
      widget.onDaysChanged!(days);
      return;
    }
    setState(() => _localDays = days);
  }

  List<StudySpeakEvent> get _filteredEvents {
    if (widget.events.isEmpty) return const [];
    // 服务端已按 days 汇总并返回该窗内事件，不再本地截断。
    if (widget.serverDriven) return widget.events;
    final cutoff = DateTime.now().subtract(Duration(days: _days));
    return widget.events.where((e) => e.createdAt.isAfter(cutoff)).toList();
  }

  Map<String, int> get _metrics {
    if (widget.serverDriven) return widget.metrics;
    // 本地报告：有时间窗内事件时用真实维分重算。
    if (_filteredEvents.isEmpty) return widget.metrics;
    final fromEvents = metricsFromSpeakEvents(_filteredEvents);
    if (fromEvents.isEmpty) return widget.metrics;
    return {
      ...widget.metrics,
      ...fromEvents,
    };
  }

  List<StudySpeakEvent> get _trendEvents {
    final source = _filteredEvents;
    if (source.isEmpty) return const [];
    final chronological = [...source]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return chronological.length <= 7
        ? chronological
        : chronological.sublist(chronological.length - 7);
  }

  int? get _periodAverage {
    if (widget.serverDriven) {
      if (widget.sampleCount != null && widget.sampleCount! <= 0) return null;
      return widget.periodAverage;
    }
    if (_filteredEvents.isEmpty) return null;
    return (_filteredEvents.map((e) => e.score).reduce((a, b) => a + b) /
            _filteredEvents.length)
        .round();
  }

  int get _periodSampleCount {
    if (widget.serverDriven && widget.sampleCount != null) {
      return widget.sampleCount!;
    }
    return _filteredEvents.length;
  }

  int? get _averageDelta {
    final events = [..._filteredEvents]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    if (events.length < 4) return null;
    final mid = events.length ~/ 2;
    final earlier = events.sublist(0, mid);
    final later = events.sublist(mid);
    final earlyAvg =
        earlier.map((e) => e.score).reduce((a, b) => a + b) / earlier.length;
    final laterAvg =
        later.map((e) => e.score).reduce((a, b) => a + b) / later.length;
    return (laterAvg - earlyAvg).round();
  }

  List<String> get _periodLowScoreWords {
    if (widget.serverDriven) {
      return widget.lowScoreWords.take(8).toList();
    }
    if (_filteredEvents.isEmpty) return widget.lowScoreWords;
    final latest = <String, int>{};
    for (final event in _filteredEvents) {
      latest[event.word] = event.score;
    }
    final words = latest.entries
        .where((e) => e.value < widget.passScore)
        .map((e) => e.key)
        .toList();
    return words.isEmpty ? widget.lowScoreWords : words.take(8).toList();
  }

  ({String? improved, int? improvedDelta, String? declined, int? declinedDelta})
      get _progressInsight {
    final byWord = <String, List<StudySpeakEvent>>{};
    for (final event in _filteredEvents) {
      byWord.putIfAbsent(event.word, () => []).add(event);
    }

    String? improved;
    int? improvedDelta;
    String? declined;
    int? declinedDelta;

    for (final entry in byWord.entries) {
      if (entry.value.length < 2) continue;
      final sorted = [...entry.value]
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      final delta = sorted.last.score - sorted.first.score;
      if (delta > 0 && (improvedDelta == null || delta > improvedDelta)) {
        improved = entry.key;
        improvedDelta = delta;
      }
      if (delta < 0 && (declinedDelta == null || delta < declinedDelta)) {
        declined = entry.key;
        declinedDelta = delta;
      }
    }

    return (
      improved: improved,
      improvedDelta: improvedDelta,
      declined: declined,
      declinedDelta: declinedDelta,
    );
  }

  List<String> get _suggestions {
    final tips = <String>[];
    final low = _periodLowScoreWords;
    final insight = _progressInsight;
    final avg = _periodAverage;
    final delta = _averageDelta;

    final pass = widget.passScore;
    if (low.isNotEmpty) {
      tips.add('优先练低分词 ${low.take(3).join('、')}，争取读到 $pass 分及以上。');
    }
    if (avg != null && avg < pass) {
      tips.add('近期平均分低于 $pass 分，每天跟读 5-8 个词比一次刷很多更稳。');
    }
    if (insight.declined != null) {
      tips.add('${insight.declined} 近期分数下滑，建议先听示范音再跟读。');
    }
    if (insight.improved != null) {
      tips.add('${insight.improved} 进步明显，可换成例句跟读巩固。');
    }
    if (widget.wrongWords.isNotEmpty) {
      tips.add('常错词建议回到卡片模式，先标熟悉度再做选择题。');
    }
    if ((avg == null || avg >= pass) && delta != null && delta >= 3) {
      tips.add('近段时间分数在上升，保持当前节奏即可。');
    }
    if (tips.isEmpty) {
      tips.addAll([
        '低于 $pass 分的词建议多听示范音、多跟读几遍。',
        '跟读前先听示范音，注意重音和停顿。',
        '多跟读几次，会有更具体的建议。',
      ]);
    }
    return tips.take(3).toList();
  }

  void _showMetricHelp(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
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
                    const Expanded(
                      child: Text(
                        '评分说明',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  '跟读后由口语评测给出各维度分数，帮助你了解自己的发音情况。',
                  style: TextStyle(color: AppTheme.muted, height: 1.4),
                ),
                const SizedBox(height: 14),
                for (final item in _metricHelpItems) ...[
                  _HelpItem(
                    title: item.$1,
                    body: item.$2,
                  ),
                  const SizedBox(height: 12),
                ],
                _HelpItem(
                  title: '分数参考',
                  body: '${widget.passScore} 分及以上算过关；'
                      '低于 ${widget.passScore} 分的词会列进低分词，建议多练几遍。',
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = _metrics.entries.toList();
    final insight = _progressInsight;
    final avg = _periodAverage;
    final delta = _averageDelta;
    final lowWords = _periodLowScoreWords;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        CartoonCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    '综合评估',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFE9C8),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      '持续更新',
                      style: TextStyle(
                        color: Color(0xFF8C6A1C),
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '评分说明',
                    onPressed: () => _showMetricHelp(context),
                    icon: const Icon(
                      Icons.help_outline_rounded,
                      color: AppTheme.muted,
                    ),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                widget.summary ?? '近期跟读个人评估',
                style: const TextStyle(color: AppTheme.muted, height: 1.4),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  _RangeChip(
                    label: '最近 7 天',
                    selected: _days == 7,
                    onTap: widget.rangeLoading ? null : () => _setDays(7),
                  ),
                  const SizedBox(width: 8),
                  _RangeChip(
                    label: '最近 30 天',
                    selected: _days == 30,
                    onTap: widget.rangeLoading ? null : () => _setDays(30),
                  ),
                  if (widget.rangeLoading) ...[
                    const SizedBox(width: 12),
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ],
                ],
              ),
              if (avg != null) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      '平均分 $avg',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    if (delta != null) ...[
                      const SizedBox(width: 10),
                      _DeltaBadge(delta: delta),
                    ],
                    const Spacer(),
                    Text(
                      '共 $_periodSampleCount 次跟读',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              if (entries.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      widget.serverDriven
                          ? '近 $_days 天还没有评分，去跟读几个词再来看'
                          : '还没有评分，去跟读几个词再来看',
                      style: const TextStyle(color: AppTheme.muted),
                    ),
                  ),
                )
              else if (entries.length >= 3)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 5,
                      child: SizedBox(
                        height: 210,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                          child: CustomPaint(
                            painter: _RadarPainter(entries),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 4,
                      child: Column(
                        children: [
                          for (var i = 0; i < entries.length; i++) ...[
                            _MetricTile(
                              label: entries[i].key,
                              value: entries[i].value,
                              passScore: widget.passScore,
                            ),
                            if (i != entries.length - 1)
                              const SizedBox(height: 10),
                          ],
                        ],
                      ),
                    ),
                  ],
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (entries.length < 3)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: Text(
                          '流利度、完整度会在新跟读评测后出现',
                          style: TextStyle(
                            color: AppTheme.muted,
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ),
                    for (var i = 0; i < entries.length; i++) ...[
                      _MetricTile(
                        label: entries[i].key,
                        value: entries[i].value,
                        passScore: widget.passScore,
                      ),
                      if (i != entries.length - 1) const SizedBox(height: 10),
                    ],
                  ],
                ),
            ],
          ),
        ),
        if (insight.improved != null || insight.declined != null) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              if (insight.improved != null)
                Expanded(
                  child: _InsightCard(
                    title: '进步最大',
                    word: insight.improved!,
                    delta: insight.improvedDelta ?? 0,
                    positive: true,
                    onTap: widget.onHighlightTap,
                  ),
                ),
              if (insight.improved != null && insight.declined != null)
                const SizedBox(width: 12),
              if (insight.declined != null)
                Expanded(
                  child: _InsightCard(
                    title: '退步最多',
                    word: insight.declined!,
                    delta: insight.declinedDelta ?? 0,
                    positive: false,
                    onTap: widget.onHighlightTap,
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        CartoonCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '趋势',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 120,
                child: _trendEvents.isEmpty
                    ? const Center(
                        child: Text(
                          '再跟读几次后显示趋势',
                          style: TextStyle(color: AppTheme.muted),
                        ),
                      )
                    : _TrendChart(events: _trendEvents),
              ),
            ],
          ),
        ),
        if (lowWords.isNotEmpty) ...[
          const SizedBox(height: 16),
          CartoonCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '低分词',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in lowWords)
                      _WordChip(
                        label: item,
                        background: const Color(0xFFFFE8F2),
                        foreground: const Color(0xFFF07A9F),
                        onTap: widget.onHighlightTap,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (widget.wrongWords.isNotEmpty) ...[
          const SizedBox(height: 16),
          CartoonCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '常错词',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in widget.wrongWords)
                      _WordChip(
                        label: item,
                        background: const Color(0xFFFFF5EC),
                        foreground: const Color(0xFFF0A85C),
                        onTap: widget.onHighlightTap,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (widget.highlights.isNotEmpty &&
            lowWords.isEmpty &&
            widget.wrongWords.isEmpty) ...[
          const SizedBox(height: 16),
          CartoonCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '重点关注',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in widget.highlights)
                      _WordChip(
                        label: item,
                        background: const Color(0xFFFFE8F2),
                        foreground: const Color(0xFFF07A9F),
                        onTap: widget.onHighlightTap,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        CartoonCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '建议',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < _suggestions.length; i++) ...[
                Text(
                  '${i + 1}. ${_suggestions[i]}',
                  style: const TextStyle(color: AppTheme.muted, height: 1.5),
                ),
                if (i != _suggestions.length - 1) const SizedBox(height: 6),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

const _metricHelpItems = <(String, String)>[
  (
    '发音',
    '看单词读得准不准，比如音标、重音有没有读对。',
  ),
  (
    '流利度',
    '看读得顺不顺、卡不卡顿。多跟读几次后才会出现这项分数。',
  ),
  (
    '完整度',
    '看有没有把词读完整、有没有漏音。多跟读几次后才会出现这项分数。',
  ),
];

class _HelpItem extends StatelessWidget {
  const _HelpItem({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          body,
          style: const TextStyle(
            color: AppTheme.muted,
            height: 1.45,
            fontSize: 13,
          ),
        ),
      ],
    );
  }
}

class _RangeChip extends StatelessWidget {
  const _RangeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // Same pattern as word_set_list_page: no checkmark, so selected
    // state does not push the label sideways.
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: onTap == null ? null : (_) => onTap!(),
      showCheckmark: false,
      selectedColor: const Color(0xFFEAF2FF),
      side: BorderSide(
        color: selected ? AppTheme.primary : const Color(0xFFE6EAF5),
      ),
      labelStyle: TextStyle(
        color: selected ? AppTheme.primary : AppTheme.ink,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _DeltaBadge extends StatelessWidget {
  const _DeltaBadge({required this.delta});

  final int delta;

  @override
  Widget build(BuildContext context) {
    final up = delta >= 0;
    final color = up ? const Color(0xFF4EBEB2) : const Color(0xFFF07A9F);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '${up ? '+' : ''}$delta',
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _InsightCard extends StatelessWidget {
  const _InsightCard({
    required this.title,
    required this.word,
    required this.delta,
    required this.positive,
    this.onTap,
  });

  final String title;
  final String word;
  final int delta;
  final bool positive;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = positive ? const Color(0xFF4EBEB2) : const Color(0xFFF07A9F);
    return CartoonCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            word,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${delta > 0 ? '+' : ''}$delta 分',
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _WordChip extends StatelessWidget {
  const _WordChip({
    required this.label,
    required this.background,
    required this.foreground,
    this.onTap,
  });

  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: foreground,
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.passScore,
  });

  final String label;
  final int value;
  final int passScore;

  @override
  Widget build(BuildContext context) {
    final color = value >= passScore
        ? const Color(0xFF4EBEB2)
        : const Color(0xFFF07A9F);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            '$value',
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendChart extends StatelessWidget {
  const _TrendChart({required this.events});

  final List<StudySpeakEvent> events;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final event in events) ...[
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    '${event.score}',
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    height: (event.score.clamp(0, 100)).toDouble() * 0.7,
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${event.createdAt.month}/${event.createdAt.day}',
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter(this.entries);

  final List<MapEntry<String, int>> entries;

  String _shortLabel(String label) {
    return switch (label) {
      '流利度' => '流利',
      '完整度' => '完整',
      '词汇掌握' => '词汇',
      _ => label,
    };
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    // Keep room for labels so CartoonCard clip won't cut them off.
    final radius = math.min(size.width, size.height) * 0.28;
    final count = entries.length;
    if (count < 3) return;

    final gridPaint = Paint()
      ..color = const Color(0xFFB8C0D6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final fillPaint = Paint()
      ..color = AppTheme.primary.withValues(alpha: 0.22)
      ..style = PaintingStyle.fill;
    final linePaint = Paint()
      ..color = AppTheme.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final textPainter = TextPainter(textDirection: TextDirection.ltr);

    List<Offset> polygon(double scale) {
      return List.generate(count, (i) {
        final angle = -math.pi / 2 + (math.pi * 2 / count) * i;
        return Offset(
          center.dx + math.cos(angle) * radius * scale,
          center.dy + math.sin(angle) * radius * scale,
        );
      });
    }

    for (final scale in [1.0, 0.75, 0.5, 0.25]) {
      final pts = polygon(scale);
      final path = Path()..addPolygon(pts, true);
      canvas.drawPath(path, gridPaint);
    }

    for (var i = 0; i < count; i++) {
      final outer = polygon(1.0)[i];
      canvas.drawLine(center, outer, gridPaint);
    }

    final scorePts = List.generate(count, (i) {
      final scale = (entries[i].value.clamp(0, 100)) / 100;
      final angle = -math.pi / 2 + (math.pi * 2 / count) * i;
      return Offset(
        center.dx + math.cos(angle) * radius * scale,
        center.dy + math.sin(angle) * radius * scale,
      );
    });
    final scorePath = Path()..addPolygon(scorePts, true);
    canvas.drawPath(scorePath, fillPaint);
    canvas.drawPath(scorePath, linePaint);

    for (var i = 0; i < count; i++) {
      final label = _shortLabel(entries[i].key);
      final angle = -math.pi / 2 + (math.pi * 2 / count) * i;
      textPainter.text = TextSpan(
        text: label,
        style: const TextStyle(
          color: AppTheme.ink,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      );
      textPainter.layout();

      final labelRadius = radius + 16;
      var dx = center.dx + math.cos(angle) * labelRadius - textPainter.width / 2;
      var dy =
          center.dy + math.sin(angle) * labelRadius - textPainter.height / 2;
      dx = dx.clamp(0.0, size.width - textPainter.width);
      dy = dy.clamp(0.0, size.height - textPainter.height);
      textPainter.paint(canvas, Offset(dx, dy));
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) =>
      oldDelegate.entries != entries;
}
