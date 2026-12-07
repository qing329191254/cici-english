import 'package:flutter/material.dart';

import '../../data/demo_word_sets.dart';
import '../../data/demo_words.dart';
import '../../data/word_entry_adapter.dart';
import '../../services/homework_api_service.dart';
import '../../services/speech_eval_service.dart';
import '../../services/study_progress_service.dart';
import '../../theme/app_theme.dart';
import '../../services/api_http.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/favorite_star_button.dart';
import 'speak_score_panel.dart';
import 'speech_report_page.dart';
import 'study_audio.dart';
import 'word_pronounce_bar.dart';
import 'zh_meaning_row.dart';

class SpeakStudyPage extends StatefulWidget {
  const SpeakStudyPage({super.key, required this.wordSet});

  final DemoWordSet wordSet;

  @override
  State<SpeakStudyPage> createState() => _SpeakStudyPageState();
}

class _SpeakStudyPageState extends State<SpeakStudyPage> {
  final _speech = SpeechEvalService();
  late final List<DemoWord> _words;
  var _index = 0;
  var _recording = false;
  var _scoring = false;
  int? _lastScore;
  List<SpeechPhonemeScore> _lastPhonemes = const [];
  var _done = false;
  var _sum = 0;
  var _scoredCount = 0;

  DemoWord get _current => _words[_index];

  @override
  void initState() {
    super.initState();
    _words = List<DemoWord>.from(widget.wordSet.words);
    if (_words.isNotEmpty) {
      scheduleAutoDemoPronunciation(context, word: _words.first.en);
    }
  }

  @override
  void dispose() {
    _speech.dispose();
    super.dispose();
  }

  Future<void> _toggleRecord() async {
    if (_scoring) return;
    if (!_recording) {
      try {
        await _speech.startRecording();
      } on SpeechEvalException catch (e) {
        if (!mounted) return;
        AppToast.show(context, e.message);
        return;
      } catch (_) {
        if (!mounted) return;
        AppToast.show(context, '无法开始录音');
        return;
      }
      if (!mounted) return;
      setState(() {
        _recording = true;
        _lastScore = null;
        _lastPhonemes = const [];
      });
      return;
    }

    setState(() {
      _recording = false;
      _scoring = true;
    });

    try {
      final outcome = await _speech.stopAndEvaluate(refText: _current.en);
      if (!mounted) return;
      final result = outcome.result;
      final score = result.overall;
      StudyProgressService.instance.saveSpeakScore(
        widget.wordSet.id,
        _current.en,
        score,
        pronunciation: result.pronunciation ?? result.accuracy,
        fluency: result.fluency,
        integrity: result.integrity,
      );
      await _maybeUploadHomeworkSpeak(
        word: _current,
        score: score,
        audioBytes: outcome.audioBytes,
      );
      if (!mounted) return;
      setState(() {
        _scoring = false;
        _lastScore = score;
        _lastPhonemes = result.phonemes;
        _sum += score;
        _scoredCount += 1;
      });
    } on SpeechEvalException catch (e) {
      if (!mounted) return;
      setState(() => _scoring = false);
      AppToast.show(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _scoring = false);
      AppToast.show(context, '评测失败，请重试');
    }
  }

  Future<void> _maybeUploadHomeworkSpeak({
    required DemoWord word,
    required int score,
    required List<int> audioBytes,
  }) async {
    final hwId = parseHomeworkId(widget.wordSet.id);
    if (hwId == null) return;
    try {
      await HomeworkApiService().submitSpeakRecording(
        homeworkId: hwId,
        word: word.en,
        wordZh: word.zh,
        aiScore: score,
        audioBytes: audioBytes,
      );
    } on ApiHttpException catch (e) {
      if (!mounted) return;
      AppToast.show(context, '录音已评分，但未同步给老师：${e.message}');
    } catch (_) {
      if (!mounted) return;
      AppToast.show(context, '录音已评分，但未同步给老师');
    }
  }

  Future<void> _next() async {
    if (_recording) {
      await _speech.cancelRecording();
    }
    if (_index >= _words.length - 1) {
      setState(() => _done = true);
      return;
    }
    setState(() {
      _index += 1;
      _recording = false;
      _scoring = false;
      _lastScore = null;
      _lastPhonemes = const [];
    });
    if (!mounted) return;
    scheduleAutoDemoPronunciation(context, word: _current.en);
  }

  @override
  Widget build(BuildContext context) {
    return CartoonBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('跟读测评'),
          actions: [
            if (!_done) ...[
              FavoriteStarButton(
                word: _current,
                wordSet: widget.wordSet,
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(
                    '${_index + 1}/${_words.length}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppTheme.muted,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        body: SafeArea(
          child: _done ? _buildDone() : _buildBody(),
        ),
      ),
    );
  }

  Widget _buildDone() {
    final avg = _scoredCount == 0 ? 0 : (_sum / _scoredCount).round();
    final lowWords = <String>[];
    for (final word in _words) {
      final score = StudyProgressService.instance.speakScore(widget.wordSet.id, word.en);
      if (score != null && score < 85) {
        lowWords.add(word.en);
      }
    }
    final reportMetrics = metricsFromSpeakEvents(
      StudyProgressService.instance
          .speakEvents()
          .where((e) => e.wordSetId == widget.wordSet.id)
          .toList(),
    );
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          const Spacer(),
          CartoonCard(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
            child: Column(
              children: [
                const Text(
                  '跟读完成',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
                ),
                const SizedBox(height: 10),
                Text(
                  '已测 $_scoredCount 条 · 平均分 $avg',
                  style: const TextStyle(color: AppTheme.muted),
                ),
                const SizedBox(height: 8),
                const Text(
                  '完成后可查看本次评估',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
                const SizedBox(height: 14),
                OutlinedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SpeechReportPage(
                          title: '本次评估报告',
                          metrics: reportMetrics,
                          summary: '根据本次跟读测评结果生成的单次报告',
                          lowScoreWords: lowWords,
                          events: StudyProgressService.instance
                              .speakEvents()
                              .where((e) => e.wordSetId == widget.wordSet.id)
                              .toList(),
                        ),
                      ),
                    );
                  },
                  child: const Text('查看本次评估'),
                ),
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('返回词集'),
                ),
              ],
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }

  Widget _buildBody() {
    final w = _current;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: (_index + 1) / _words.length,
              minHeight: 6,
              backgroundColor: const Color(0xFFEAF2FF),
              color: const Color(0xFFF07A9F),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: CartoonCard(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
              child: Column(
                children: [
                  const Text(
                    '听示范后跟读',
                    style: TextStyle(
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEAF2FF),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      w.kind.labelZh,
                      style: const TextStyle(
                        color: AppTheme.primary,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  if (w.hasImage) ...[
                    const SizedBox(height: 10),
                    WordFlashImage(url: w.imageUrl!, maxHeight: 120),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    w.en,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: w.hasImage
                          ? (w.kind == WordEntryKind.sentence ? 20 : 26)
                          : w.primaryEnFontSize,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
                    ),
                  ),
                  if (w.showIpa) ...[
                    const SizedBox(height: 8),
                    Text(
                      w.displayIpa,
                      style: const TextStyle(color: AppTheme.muted, fontSize: 16),
                    ),
                  ],
                  const SizedBox(height: 8),
                  ZhMeaningRow(
                    zh: w.zh,
                    fontSize: w.kind == WordEntryKind.sentence ? 16 : 18,
                  ),
                  const SizedBox(height: 18),
                  EntryPronounceControl(text: w.en, kind: w.kind),
                  const Spacer(),
                  if (_lastScore != null) ...[
                    SpeakScorePanel(
                      overall: _lastScore!,
                      phonemes: _lastPhonemes,
                    ),
                    const SizedBox(height: 16),
                  ] else if (_scoring) ...[
                    const CircularProgressIndicator(),
                    const SizedBox(height: 12),
                    const Text(
                      '正在评分…',
                      style: TextStyle(color: AppTheme.muted),
                    ),
                    const SizedBox(height: 16),
                  ] else if (_recording) ...[
                    const Text(
                      '录音中… 再点一次结束',
                      style: TextStyle(
                        color: Color(0xFFF07A9F),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 52,
                          child: FilledButton(
                            onPressed: _scoring ? null : _toggleRecord,
                            style: FilledButton.styleFrom(
                              backgroundColor: _recording
                                  ? const Color(0xFFF07A9F)
                                  : const Color(0xFFF07A9F),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            child: Text(
                              _recording
                                  ? '结束录音'
                                  : (_lastScore == null ? '开始跟读' : '再录一次'),
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                      if (_lastScore != null) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: FilledButton(
                              onPressed: _next,
                              style: FilledButton.styleFrom(
                                backgroundColor: AppTheme.button,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: Text(
                                _index >= _words.length - 1 ? '完成' : '下一个',
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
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
