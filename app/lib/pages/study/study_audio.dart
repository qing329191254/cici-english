import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../services/speak_text.dart';
import '../../services/tts_service.dart';
import '../../widgets/app_toast.dart';

Future<void> showDemoPronunciation(
  BuildContext context, {
  required String word,
  String? accent,
  String? gender,
  String? languageCode,
  bool asEntry = true,
}) async {
  try {
    // 词条示范音和跟读评分用同一份朗读文本。
    final text = asEntry && languageCode == null ? speakableText(word) : word;
    // 未传口音/性别时，走「我的」默认设置（AI 对话、单喇叭、自动播报）
    await TtsService.instance.speak(
      text,
      accent: accent,
      gender: gender,
      languageCode: languageCode,
    );
  } on TtsException catch (e) {
    if (!context.mounted) return;
    AppToast.show(context, e.message);
  } catch (_) {
    if (!context.mounted) return;
    AppToast.show(context, '「$word」暂无法播放');
  }
}

Future<void> showZhPronunciation(
  BuildContext context, {
  required String text,
}) async {
  final zh = text.trim();
  if (zh.isEmpty) return;
  await showDemoPronunciation(
    context,
    word: zh,
    languageCode: 'zh-CN',
  );
}

/// 进入下一词后，用默认音色自动播报（英/美/全球对比仍需手动点）。
void scheduleAutoDemoPronunciation(
  BuildContext context, {
  required String word,
  String? languageCode,
}) {
  final text = word.trim();
  if (text.isEmpty) return;
  SchedulerBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    showDemoPronunciation(
      context,
      word: text,
      languageCode: languageCode,
    );
  });
}

void scheduleAutoZhPronunciation(
  BuildContext context, {
  required String text,
}) {
  scheduleAutoDemoPronunciation(
    context,
    word: text,
    languageCode: 'zh-CN',
  );
}
