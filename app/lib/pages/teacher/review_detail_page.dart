import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../models/teacher_review.dart';
import '../../services/teacher_review_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/profile_avatar.dart';
import '../study/speak_score_panel.dart' show speakScoreColor;
import '../study/word_pronounce_bar.dart';

class TeacherReviewDetailPage extends StatefulWidget {
  const TeacherReviewDetailPage({
    super.key,
    required this.reviewId,
    this.includeIncompleteHomework = false,
    this.advanceQueue = true,
  });

  final String reviewId;
  /// 与批次页「含进行中的零散录音」一致；队列下一条时沿用。
  final bool includeIncompleteHomework;
  /// 提交成功后是否自动进入同批次下一条待评。
  final bool advanceQueue;

  @override
  State<TeacherReviewDetailPage> createState() =>
      _TeacherReviewDetailPageState();
}

class _TeacherReviewDetailPageState extends State<TeacherReviewDetailPage> {
  final _commentController = TextEditingController();
  final _player = AudioPlayer();
  late String _reviewId;
  var _pointsDelta = 5;
  var _playingRecording = false;
  var _submitting = false;

  /// 老师当前在看的那次录音。
  TeacherReviewItem? _shown;

  TeacherReviewItem? get _item {
    final latest = TeacherReviewService.instance.byId(_reviewId);
    final shown = _shown;
    // 后台刷新拿到新录音时仍停在老师看过的那次，提交时由服务端拦下。
    if (latest != null &&
        shown != null &&
        shown.id == latest.id &&
        shown.isPending &&
        latest.isPending &&
        shown.recordingVersion != latest.recordingVersion) {
      return shown;
    }
    return latest;
  }

  @override
  void initState() {
    super.initState();
    _reviewId = widget.reviewId;
    _hydrateFromItem();
  }

  void _hydrateFromItem() {
    final item = TeacherReviewService.instance.byId(_reviewId);
    _shown = item;
    if (item == null) return;
    _commentController.text = item.comment ?? '';
    // 待点评默认 +5，已点评回看用当时发放值
    _pointsDelta = item.pointsDelta ?? 5;
  }

  @override
  void dispose() {
    _player.dispose();
    _commentController.dispose();
    super.dispose();
  }

  String _timeLabel(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 60) return '${diff.inMinutes.clamp(1, 59)} 分钟前提交';
    if (diff.inHours < 24) return '${diff.inHours} 小时前提交';
    if (diff.inDays == 1) return '昨天提交';
    return '${diff.inDays} 天前提交';
  }

  Future<void> _playRecording(TeacherReviewItem item) async {
    final url = item.audioUrl?.trim() ?? '';
    if (url.isEmpty) {
      AppToast.show(context, '暂无录音文件');
      return;
    }
    if (_playingRecording) {
      await _player.stop();
      if (mounted) setState(() => _playingRecording = false);
      return;
    }
    setState(() => _playingRecording = true);
    try {
      await _player.stop();
      await _player.play(UrlSource(url));
      await _player.onPlayerComplete.first;
    } catch (_) {
      if (mounted) {
        AppToast.show(context, '录音播放失败，请稍后重试');
      }
    } finally {
      if (mounted) setState(() => _playingRecording = false);
    }
  }

  Future<void> _submit(TeacherReviewItem item) async {
    if (!item.isPending || _submitting) return;
    setState(() => _submitting = true);

    final ok = await TeacherReviewService.instance.submit(
      id: item.id,
      comment: _commentController.text,
      pointsDelta: _pointsDelta,
      recordingVersion: item.recordingVersion,
    );

    if (!mounted) return;
    setState(() => _submitting = false);

    if (!ok) {
      if (_item?.isPending == false) {
        setState(_hydrateFromItem);
        AppToast.show(context, '这条录音已经点评过了，积分没有重复变动');
        return;
      }
      if (TeacherReviewService.instance.recordingChanged) {
        if (_playingRecording) {
          await _player.stop();
          if (!mounted) return;
        }
        setState(() {
          _playingRecording = false;
          _hydrateFromItem();
        });
        AppToast.show(context, '学生已重新录音，已换成新录音，请重新点评');
        return;
      }
      AppToast.show(
        context,
        TeacherReviewService.instance.submitError ?? '提交失败，请重试',
      );
      return;
    }

    final pointsText = _pointsDelta == 0
        ? '未调整积分'
        : (_pointsDelta > 0 ? '已加 $_pointsDelta 积分' : '已扣 ${_pointsDelta.abs()} 积分');

    if (!widget.advanceQueue) {
      AppToast.show(context, '已提交对 ${item.studentName} 的点评 · $pointsText');
      Navigator.of(context).pop();
      return;
    }

    final next = TeacherReviewService.instance.nextPendingInQueue(
      batchId: item.batchId,
      afterStudentId: item.studentId,
      excludeId: item.id,
      includeIncompleteHomework: widget.includeIncompleteHomework,
    );
    if (next == null) {
      AppToast.show(
        context,
        '已提交对 ${item.studentName} 的点评 · $pointsText · 本批次待评已处理完',
      );
      Navigator.of(context).pop();
      return;
    }

    await _player.stop();
    if (!mounted) return;
    AppToast.show(
      context,
      '已提交对 ${item.studentName} 的点评 · $pointsText · 下一条',
    );
    setState(() {
      _reviewId = next.id;
      _playingRecording = false;
      _submitting = false;
      _hydrateFromItem();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TeacherReviewService.instance,
      builder: (context, _) {
        final item = _item;
        if (item == null) {
          return CartoonBackground(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(title: const Text('点评详情')),
              body: const Center(child: Text('录音不存在或已删除')),
            ),
          );
        }

        final readOnly = !item.isPending;
        final scoreColor = speakScoreColor(item.speakPassed);

        return CartoonBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              title: Text(item.isPending ? '听录音点评' : '点评详情'),
            ),
            body: SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  CartoonCard(
                    child: Row(
                      children: [
                        ProfileAvatar(
                          avatarId: item.studentAvatarId,
                          avatarUrl: item.studentAvatarUrl,
                          size: 56,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.studentName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 18,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                item.batchTitle,
                                style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${item.homeworkLabel} · ${item.progressLabel}',
                                style: TextStyle(
                                  color: item.homeworkCompleted
                                      ? AppTheme.muted
                                      : const Color(0xFFF0A85C),
                                  fontSize: 12,
                                  fontWeight: item.homeworkCompleted
                                      ? FontWeight.w400
                                      : FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _timeLabel(item.submittedAt),
                                style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: item.isPending
                                ? const Color(0xFFFFE8F2)
                                : const Color(0xFFE8F8F0),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            item.isPending ? '待点评' : '已点评',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: item.isPending
                                  ? const Color(0xFFF07A9F)
                                  : const Color(0xFF4EBEB2),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!item.homeworkCompleted) ...[
                    const SizedBox(height: 12),
                    CartoonCard(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            color: Color(0xFFF0A85C),
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '该生作业尚未交齐（${item.progressLabel}），这是零散提交的录音',
                              style: const TextStyle(
                                color: Color(0xFF8C6A1C),
                                fontSize: 12,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  CartoonCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '跟读内容',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          item.word,
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.wordZh,
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 16),
                        DefaultSpeakButton(text: item.word),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _playingRecording
                                ? null
                                : () => _playRecording(item),
                            icon: Icon(
                              _playingRecording
                                  ? Icons.graphic_eq_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                            label: Text(
                              _playingRecording ? '播放中…' : '听录音',
                            ),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(46),
                              backgroundColor: AppTheme.buttonPink,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  CartoonCard(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '口语评测分',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                item.speakPassed
                                    ? '已过关（过关分 ${item.speakPassScore}）'
                                    : '未过关（过关分 ${item.speakPassScore}），建议指出重音 / 尾音问题',
                                style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 12,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '${item.aiScore}',
                          style: TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.w800,
                            color: scoreColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  CartoonCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '评语',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _commentController,
                          enabled: !readOnly,
                          maxLines: 4,
                          minLines: 3,
                          decoration: const InputDecoration(
                            hintText: '写下对学生跟读的点评…',
                            alignLabelWithHint: true,
                          ),
                        ),
                        if (!readOnly) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final tip in const [
                                '发音清晰，继续保持',
                                '注意重音位置',
                                '尾音再拉长一点',
                                '先听示范再跟读',
                              ])
                                ActionChip(
                                  label: Text(tip),
                                  onPressed: () {
                                    final text = _commentController.text.trim();
                                    _commentController.text = text.isEmpty
                                        ? tip
                                        : '$text；$tip';
                                    _commentController.selection =
                                        TextSelection.collapsed(
                                      offset: _commentController.text.length,
                                    );
                                  },
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  CartoonCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '加减积分',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          '提交点评时入账，默认 +5，可自行调整',
                          style: TextStyle(
                            color: AppTheme.muted,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            _PointsButton(
                              icon: Icons.remove_rounded,
                              enabled: !readOnly && _pointsDelta > -20,
                              onTap: () => setState(() => _pointsDelta -= 1),
                            ),
                            Expanded(
                              child: Column(
                                children: [
                                  Text(
                                    _pointsDelta > 0
                                        ? '+$_pointsDelta'
                                        : '$_pointsDelta',
                                    style: TextStyle(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w800,
                                      color: _pointsDelta >= 0
                                          ? const Color(0xFF4EBEB2)
                                          : const Color(0xFFF07A9F),
                                    ),
                                  ),
                                  const Text(
                                    '积分变动',
                                    style: TextStyle(
                                      color: AppTheme.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            _PointsButton(
                              icon: Icons.add_rounded,
                              enabled: !readOnly && _pointsDelta < 20,
                              onTap: () => setState(() => _pointsDelta += 1),
                            ),
                          ],
                        ),
                        if (!readOnly) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final v in const [0, 3, 5, 8, 10])
                                ChoiceChip(
                                  label: Text(v == 0 ? '不加分' : '+$v'),
                                  selected: _pointsDelta == v,
                                  onSelected: (_) =>
                                      setState(() => _pointsDelta = v),
                                ),
                            ],
                          ),
                        ],
                        if (readOnly && item.pointsDelta != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            item.pointsDelta == 0
                                ? '当时未调整积分'
                                : (item.pointsDelta! > 0
                                    ? '已发放 +${item.pointsDelta} 积分'
                                    : '已扣减 ${item.pointsDelta} 积分'),
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!readOnly) ...[
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _submitting ? null : () => _submit(item),
                      child: Text(_submitting ? '提交中…' : '提交点评'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PointsButton extends StatelessWidget {
  const _PointsButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: enabled ? const Color(0xFFF0F4FF) : const Color(0xFFF5F5F5),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(
            icon,
            color: enabled ? AppTheme.primary : AppTheme.muted,
          ),
        ),
      ),
    );
  }
}
