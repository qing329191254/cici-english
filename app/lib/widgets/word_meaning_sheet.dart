import 'package:flutter/material.dart';

import '../pages/study/speak_score_panel.dart';
import '../services/ai_chat_service.dart';
import '../services/speech_eval_service.dart';
import '../services/study_progress_service.dart';
import '../services/tts_service.dart';
import '../theme/app_theme.dart';
import 'app_toast.dart';

final Map<String, WordDefinition> _defineCache = {};

Future<void> showWordMeaningSheet(
  BuildContext context, {
  required String word,
}) async {
  final cleaned = word.trim();
  if (cleaned.isEmpty) return;

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    enableDrag: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      final height = MediaQuery.sizeOf(ctx).height * 0.68;
      return SizedBox(
        height: height,
        child: _WordMeaningSheetBody(word: cleaned),
      );
    },
  );
}

class _WordMeaningSheetBody extends StatefulWidget {
  const _WordMeaningSheetBody({required this.word});

  final String word;

  @override
  State<_WordMeaningSheetBody> createState() => _WordMeaningSheetBodyState();
}

class _WordMeaningSheetBodyState extends State<_WordMeaningSheetBody> {
  static const _speakSetId = 'ai_chat';

  final _ai = AiChatService();
  final _speech = SpeechEvalService();
  WordDefinition? _def;
  var _loading = true;
  String? _error;

  var _recording = false;
  var _scoring = false;
  int? _lastScore;
  String? _qualityHint;
  List<SpeechPhonemeScore> _lastPhonemes = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _speech.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final key = widget.word.toLowerCase();
    final cached = _defineCache[key];
    if (cached != null) {
      setState(() {
        _def = cached;
        _loading = false;
      });
      return;
    }

    try {
      final def = await _ai.define(widget.word);
      _defineCache[key] = def;
      if (!mounted) return;
      setState(() {
        _def = def;
        _loading = false;
      });
    } on AiChatException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '查词失败';
        _loading = false;
      });
    }
  }

  Future<void> _playDemo({required String accent}) async {
    final w = _def?.word ?? widget.word;
    try {
      await TtsService.instance.speak(w, accent: accent);
    } on TtsException catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.message);
    } catch (_) {}
  }

  Future<void> _toggleFollowRead() async {
    if (_scoring || _loading || _error != null) return;
    final text = (_def?.word ?? widget.word).trim();
    if (text.isEmpty) return;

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
        _qualityHint = null;
        _lastPhonemes = const [];
      });
      return;
    }

    setState(() {
      _recording = false;
      _scoring = true;
    });

    try {
      final outcome = await _speech.stopAndEvaluate(refText: text);
      if (!mounted) return;
      final result = outcome.result;
      StudyProgressService.instance.saveSpeakScore(
        _speakSetId,
        text,
        result.overall,
        pronunciation: result.pronunciation ?? result.accuracy,
        fluency: result.fluency,
        integrity: result.integrity,
      );
      setState(() {
        _scoring = false;
        _lastScore = result.overall;
        _lastPhonemes = result.phonemes;
      });
    } on SpeechEvalException catch (e) {
      if (!mounted) return;
      setState(() {
        _scoring = false;
        if (e.audioQuality) _qualityHint = e.message;
      });
      if (!e.audioQuality) AppToast.show(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _scoring = false);
      AppToast.show(context, '评测失败，请重试');
    }
  }

  String get _phoneticUk {
    final def = _def;
    if (def == null) return '';
    if (def.phoneticUk.isNotEmpty) return def.phoneticUk;
    return def.phonetic;
  }

  String get _phoneticUs {
    final def = _def;
    if (def == null) return '';
    if (def.phoneticUs.isNotEmpty) return def.phoneticUs;
    return def.phonetic;
  }

  String get _followButtonLabel {
    if (_scoring) return '正在评分…';
    if (_recording) return '结束录音';
    if (_lastScore != null || _qualityHint != null) return '再录一次';
    return '点击跟读';
  }

  @override
  Widget build(BuildContext context) {
    final def = _def;
    final word = def?.word ?? widget.word;

    return Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: const Color(0xFFE5EAF2),
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  word,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, color: AppTheme.muted),
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : _error != null
                    ? Center(
                        child: Text(
                          _error!,
                          style: const TextStyle(color: Color(0xFFF07A9F)),
                        ),
                      )
                    : ListView(
                        children: [
                          if (_phoneticUk.isNotEmpty) ...[
                            _PhoneticRow(
                              label: '英',
                              phonetic: _phoneticUk,
                              onPlay: () => _playDemo(accent: '英式'),
                            ),
                            const SizedBox(height: 8),
                          ],
                          if (_phoneticUs.isNotEmpty) ...[
                            _PhoneticRow(
                              label: '美',
                              phonetic: _phoneticUs,
                              onPlay: () => _playDemo(accent: '美式'),
                            ),
                            const SizedBox(height: 8),
                          ],
                          if (_phoneticUk.isNotEmpty ||
                              _phoneticUs.isNotEmpty)
                            const SizedBox(height: 10),
                          const Text(
                            '释义',
                            style: TextStyle(
                              color: Color(0xFF5B8DEF),
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            def?.meaning ?? '',
                            style: const TextStyle(
                              fontSize: 15,
                              height: 1.55,
                              fontWeight: FontWeight.w500,
                              color: AppTheme.ink,
                            ),
                          ),
                          if (def != null && def.tags.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            Text(
                              def.tags,
                              style: const TextStyle(
                                color: AppTheme.muted,
                                fontSize: 13,
                              ),
                            ),
                          ],
                          if (_lastScore != null) ...[
                            const SizedBox(height: 18),
                            SpeakScorePanel(
                              overall: _lastScore!,
                              phonemes: _lastPhonemes,
                            ),
                          ] else if (_qualityHint != null) ...[
                            const SizedBox(height: 18),
                            SpeakQualityHint(message: _qualityHint!),
                          ] else if (_recording) ...[
                            const SizedBox(height: 18),
                            const Text(
                              '录音中… 再说一遍后点下方结束',
                              style: TextStyle(
                                color: Color(0xFFF07A9F),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                        ],
                      ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(
                    colors: _recording
                        ? const [Color(0xFFF07A9F), Color(0xFFF0A85C)]
                        : const [Color(0xFFC4A8F0), Color(0xFF5B84EA)],
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: (_scoring || _loading || _error != null)
                        ? null
                        : _toggleFollowRead,
                    child: Center(
                      child: _scoring
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              _followButtonLabel,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PhoneticRow extends StatelessWidget {
  const _PhoneticRow({
    required this.label,
    required this.phonetic,
    required this.onPlay,
  });

  final String label;
  final String phonetic;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final ipa = phonetic.trim();
    final hasIpa = ipa.isNotEmpty;
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppTheme.muted,
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            hasIpa ? ipa : '—',
            style: const TextStyle(
              fontSize: 15,
              color: AppTheme.ink,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        if (hasIpa)
          IconButton(
            tooltip: '播放$label音',
            onPressed: onPlay,
            visualDensity: VisualDensity.compact,
            icon: const Icon(
              Icons.volume_up_rounded,
              color: Color(0xFF7EB6FF),
              size: 22,
            ),
          ),
      ],
    );
  }
}
