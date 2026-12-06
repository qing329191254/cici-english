import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../services/tts_service.dart';
import '../../widgets/app_toast.dart';

Future<void> showDemoPronunciation(
  BuildContext context, {
  required String word,
  String? accent,
  String? gender,
}) async {
  try {
    // 未传口音/性别时，走「我的」默认设置（AI 对话、单喇叭、自动播报）
    await TtsService.instance.speak(word, accent: accent, gender: gender);
  } on TtsException catch (e) {
    if (!context.mounted) return;
    AppToast.show(context, e.message);
  } catch (_) {
    if (!context.mounted) return;
    AppToast.show(context, '「$word」暂无法播放');
  }
}

/// 进入下一词后，用默认音色自动播报（英/美/全球对比仍需手动点）。
void scheduleAutoDemoPronunciation(
  BuildContext context, {
  required String word,
}) {
  final text = word.trim();
  if (text.isEmpty) return;
  SchedulerBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    showDemoPronunciation(context, word: text);
  });
}
