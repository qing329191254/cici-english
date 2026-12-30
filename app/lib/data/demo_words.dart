import '../services/practice_voice_settings.dart';

/// 与后端 `WordEntryKind` 对齐：内容类型，不是学习模式入口。
enum WordEntryKind {
  word,
  phrase,
  sentence;

  static WordEntryKind parse(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'phrase':
        return WordEntryKind.phrase;
      case 'sentence':
        return WordEntryKind.sentence;
      default:
        return WordEntryKind.word;
    }
  }

  String get apiValue => name;

  String get labelZh => switch (this) {
        WordEntryKind.word => '单词',
        WordEntryKind.phrase => '短语',
        WordEntryKind.sentence => '句子',
      };
}

class DemoWord {
  const DemoWord({
    required this.en,
    required this.zh,
    this.ipaUk,
    this.ipaUs,
    this.exampleEn,
    this.exampleZh,
    this.imageKey,
    this.imageUrl,
    this.kind = WordEntryKind.word,
  });

  final String en;
  final String zh;
  final String? ipaUk;
  final String? ipaUs;
  final String? exampleEn;
  final String? exampleZh;
  final String? imageKey;
  final String? imageUrl;
  final WordEntryKind kind;

  bool get hasImage => imageUrl != null && imageUrl!.trim().isNotEmpty;

  /// 跟随「我的 → 设置」里的默认口音，缺对应音标时用另一种。
  String get displayIpa {
    final uk = ipaUk ?? '';
    final us = ipaUs ?? '';
    if (PracticeVoiceSettings.instance.prefersUsIpa) {
      return us.isNotEmpty ? us : uk;
    }
    return uk.isNotEmpty ? uk : us;
  }

  bool get hasExample =>
      exampleEn != null && exampleEn!.trim().isNotEmpty;

  /// 句子一般不展示音标；短语/单词有音标才显示。
  bool get showIpa =>
      kind != WordEntryKind.sentence && displayIpa.isNotEmpty;

  double get primaryEnFontSize => switch (kind) {
        WordEntryKind.sentence => 22,
        WordEntryKind.phrase => 26,
        WordEntryKind.word => 34,
      };

  /// 长句 / 较长短语用挖空拼写，避免整句默写。
  bool get usesClozeSpelling {
    if (kind == WordEntryKind.sentence) return true;
    if (kind == WordEntryKind.phrase) {
      return en.trim().split(RegExp(r'\s+')).length >= 4;
    }
    return false;
  }

  static const _clozeStopwords = {
    'a',
    'an',
    'the',
    'is',
    'are',
    'am',
    'was',
    'were',
    'be',
    'to',
    'of',
    'in',
    'on',
    'at',
    'for',
    'and',
    'or',
    'but',
    'with',
    'my',
    'your',
    'his',
    'her',
    'its',
    'our',
    'their',
    'i',
    'you',
    'he',
    'she',
    'it',
    'we',
    'they',
    'this',
    'that',
    'these',
    'those',
  };

  /// 挖空目标词（原大小写尽量保留自源句分词）。
  String? get clozeBlankWord {
    final tokens = en
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return null;

    String stripPunct(String t) =>
        t.replaceAll(RegExp(r'''^[^A-Za-z']+|[^A-Za-z']+$'''), '');

    var best = tokens.first;
    var bestScore = -1;
    for (final token in tokens) {
      final core = stripPunct(token);
      if (core.isEmpty) continue;
      final lower = core.toLowerCase();
      final score = _clozeStopwords.contains(lower)
          ? core.length
          : core.length + 100;
      if (score > bestScore) {
        bestScore = score;
        best = core;
      }
    }
    return best;
  }

  /// 拼写题展示用：句子挖空后的英文。
  String get clozePromptEn {
    final blank = clozeBlankWord;
    if (blank == null || blank.isEmpty) return en;
    return en.replaceFirst(
      RegExp(RegExp.escape(blank), caseSensitive: false),
      '______',
    );
  }

  /// 拼写 / 例句填空应对的答案。
  String get spellAnswer {
    if (usesClozeSpelling) return clozeBlankWord ?? en;
    return en;
  }

  /// 例句挖空目标（句子用关键词；单词/短语用整条英文）。
  String get exampleBlankTarget => spellAnswer;

  String get exampleBlankedText {
    final source = hasExample ? exampleEn!.trim() : en;
    return source.replaceFirst(
      RegExp(RegExp.escape(exampleBlankTarget), caseSensitive: false),
      '______',
    );
  }

  String get spellHintText =>
      usesClozeSpelling ? '补全空缺的英文词' : '输入英文';

  String get spellFieldHint =>
      usesClozeSpelling ? '输入空缺词' : '输入英文';

  bool matchesSpellInput(String input) {
    String norm(String s) =>
        s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    return norm(input) == norm(spellAnswer);
  }
}

/// 本地不再内置 mock 词表；词条一律来自线上接口。
const demoWords = <DemoWord>[];
