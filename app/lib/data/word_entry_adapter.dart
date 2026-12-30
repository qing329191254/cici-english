import 'demo_word_sets.dart';
import 'demo_words.dart';
import 'homework_modes.dart';

DemoWord demoWordFromJson(Map<String, dynamic> json) {
  String str(String key) => (json[key] as String?)?.trim() ?? '';
  final imageUrl = str('image_url');
  final imageKey = str('image_key');
  return DemoWord(
    en: str('en'),
    zh: str('zh'),
    ipaUk: str('ipa_uk').isEmpty ? null : str('ipa_uk'),
    ipaUs: str('ipa_us').isEmpty ? null : str('ipa_us'),
    exampleEn: str('example_en').isEmpty ? null : str('example_en'),
    exampleZh: str('example_zh').isEmpty ? null : str('example_zh'),
    imageKey: imageKey.isEmpty ? null : imageKey,
    imageUrl: imageUrl.isEmpty ? null : imageUrl,
    kind: WordEntryKind.parse(str('kind')),
  );
}

List<DemoWord> demoWordsFromJsonList(dynamic raw) {
  if (raw is! List) return const [];
  final out = <DemoWord>[];
  for (final item in raw) {
    if (item is Map<String, dynamic>) {
      final word = demoWordFromJson(item);
      if (word.en.isNotEmpty) out.add(word);
    }
  }
  return out;
}

DemoWordSet homeworkToWordSet(Map<String, dynamic> json) {
  final id = json['id'] as num?;
  final done = json['done'] as bool? ?? false;
  final subtitle = (json['subtitle'] as String?)?.trim() ?? '';
  return DemoWordSet(
    id: id == null ? 'hw_unknown' : 'hw_$id',
    title: (json['title'] as String?)?.trim().isNotEmpty == true
        ? (json['title'] as String).trim()
        : '作业',
    subtitle: subtitle.isNotEmpty
        ? subtitle
        : (done ? '已交作业' : '未交作业'),
    source: WordSetSource.homework,
    words: demoWordsFromJsonList(json['words']),
    allowedModes: parseHomeworkModes(json['allowed_modes']),
    homeworkDone: done,
    homeworkMasteryReady: json['mastery_ready'] as bool?,
    homeworkMasteredCount: (json['mastered_count'] as num?)?.toInt(),
    homeworkMasteryWordCount: (json['mastery_word_count'] as num?)?.toInt(),
    homeworkWordMastery: homeworkWordMasteryFromJson(json['word_mastery']),
    speakPassScore: parseSpeakPassScore(json['speak_pass_score']),
  );
}

List<HomeworkWordMastery> homeworkWordMasteryFromJson(dynamic raw) {
  if (raw is! List) return const [];
  final out = <HomeworkWordMastery>[];
  for (final item in raw) {
    if (item is! Map<String, dynamic>) continue;
    final word = (item['word'] as String?)?.trim() ?? '';
    if (word.isEmpty) continue;
    out.add(
      HomeworkWordMastery(
        word: word,
        cardsDone: item['cards_done'] as bool? ?? false,
        choicePassed: item['choice_passed'] as bool? ?? false,
        spellPassed: item['spell_passed'] as bool? ?? false,
        speakScore: (item['speak_score'] as num?)?.toDouble(),
        speakWaived: item['speak_waived'] as bool? ?? false,
        mastered: item['mastered'] as bool? ?? false,
      ),
    );
  }
  return out;
}

DemoWordSet teacherWordSetToDemo(Map<String, dynamic> json) {
  final id = json['id'] as num?;
  return DemoWordSet(
    id: id == null ? 'tws_unknown' : 'tws_$id',
    title: (json['title'] as String?)?.trim().isNotEmpty == true
        ? (json['title'] as String).trim()
        : '词集',
    subtitle: (json['subtitle'] as String?)?.trim().isNotEmpty == true
        ? (json['subtitle'] as String).trim()
        : '我的词集',
    source: WordSetSource.mine,
    words: demoWordsFromJsonList(json['entries']),
  );
}

DemoWordSet textbookUnitToWordSet({
  required int bookId,
  required String bookTitle,
  required Map<String, dynamic> unit,
}) {
  final unitId = unit['id'] as num?;
  final unitTitle = (unit['title'] as String?)?.trim().isNotEmpty == true
      ? (unit['title'] as String).trim()
      : 'Unit';
  final words = demoWordsFromJsonList(unit['entries']);
  return DemoWordSet(
    id: unitId == null ? 'tb_${bookId}_u' : 'tb_${bookId}_$unitId',
    title: '$bookTitle · $unitTitle',
    subtitle: '${words.length} 词',
    source: WordSetSource.textbook,
    words: words,
    bookId: bookId,
    bookTitle: bookTitle,
    unitTitle: unitTitle,
  );
}

int? parsePrefixedId(String id, String prefix) {
  if (!id.startsWith(prefix)) return null;
  return int.tryParse(id.substring(prefix.length));
}

int? parseHomeworkId(String setId) => parsePrefixedId(setId, 'hw_');

int? parseTeacherWordSetId(String setId) => parsePrefixedId(setId, 'tws_');

Map<String, dynamic> demoWordToEntryJson(DemoWord word) => {
      'en': word.en,
      'zh': word.zh,
      'kind': word.kind.apiValue,
      if (word.ipaUk != null && word.ipaUk!.isNotEmpty) 'ipa_uk': word.ipaUk,
      if (word.ipaUs != null && word.ipaUs!.isNotEmpty) 'ipa_us': word.ipaUs,
      if (word.exampleEn != null && word.exampleEn!.isNotEmpty)
        'example_en': word.exampleEn,
      if (word.exampleZh != null && word.exampleZh!.isNotEmpty)
        'example_zh': word.exampleZh,
      if (word.imageKey != null && word.imageKey!.isNotEmpty)
        'image_key': word.imageKey,
      if (word.imageUrl != null && word.imageUrl!.isNotEmpty)
        'image_url': word.imageUrl,
    };