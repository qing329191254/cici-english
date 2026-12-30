/// 作业练习模式（与后端 `homework_modes.py` 对齐）。
/// 仅用于「老师作业」Hub 过滤；课本/词集不受影响。
enum HomeworkMode {
  cards,
  speak,
  meaningChoice,
  zhToEn,
  spelling,
  listenMeaning,
  exampleSpelling,
}

extension HomeworkModeX on HomeworkMode {
  String get apiValue => switch (this) {
        HomeworkMode.cards => 'cards',
        HomeworkMode.speak => 'speak',
        HomeworkMode.meaningChoice => 'meaningChoice',
        HomeworkMode.zhToEn => 'zhToEn',
        HomeworkMode.spelling => 'spelling',
        HomeworkMode.listenMeaning => 'listenMeaning',
        HomeworkMode.exampleSpelling => 'exampleSpelling',
      };

  String get label => switch (this) {
        HomeworkMode.cards => '认读',
        HomeworkMode.speak => '跟读',
        HomeworkMode.meaningChoice => '解释选择',
        HomeworkMode.zhToEn => '中文选义',
        HomeworkMode.spelling => '拼写',
        HomeworkMode.listenMeaning => '听音辨意',
        HomeworkMode.exampleSpelling => '例句填空',
      };

  static HomeworkMode? tryParse(String raw) {
    final key = raw.trim();
    for (final m in HomeworkMode.values) {
      if (m.apiValue == key) return m;
    }
    return null;
  }
}

const List<HomeworkMode> kAllHomeworkModes = HomeworkMode.values;

Set<HomeworkMode> parseHomeworkModes(dynamic raw) {
  if (raw is! List || raw.isEmpty) {
    return Set<HomeworkMode>.from(kAllHomeworkModes);
  }
  final out = <HomeworkMode>{};
  for (final item in raw) {
    final m = HomeworkModeX.tryParse('$item');
    if (m != null) out.add(m);
  }
  return out.isEmpty ? Set<HomeworkMode>.from(kAllHomeworkModes) : out;
}

/// 是否开放了计入作业正确率的选择或拼写；空集合按全部模式处理。
bool homeworkModesHaveAccuracy(Set<HomeworkMode> modes) =>
    modes.isEmpty ||
    modes.any((m) => m != HomeworkMode.cards && m != HomeworkMode.speak);

String homeworkModesSummary(Iterable<HomeworkMode> modes) {
  final list = modes.toList()
    ..sort((a, b) => a.index.compareTo(b.index));
  if (list.length >= kAllHomeworkModes.length) return '全部模式';
  if (list.isEmpty) return '未开放';
  return list.map((m) => m.label).join(' · ');
}
