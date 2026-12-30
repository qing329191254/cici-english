import '../data/demo_word_sets.dart';
import '../data/demo_words.dart';
import 'speak_pass_score.dart';
import 'study_progress_service.dart';

/// 薄弱词本上限：超出按优先级截断。
const kWeakWordsLimit = 50;

class _WeakAgg {
  _WeakAgg(this.word);

  final DemoWord word;
  CardFamiliarity? rating;
  int? speakScore;
  int wrongCount = 0;

  void merge({
    required CardFamiliarity? nextRating,
    required int? nextSpeak,
    required int nextWrong,
  }) {
    wrongCount = wrongCount > nextWrong ? wrongCount : nextWrong;
    if (nextSpeak != null) {
      speakScore = speakScore == null
          ? nextSpeak
          : (speakScore! < nextSpeak ? speakScore : nextSpeak);
    }
    rating = _worseRating(rating, nextRating);
  }
}

CardFamiliarity? _worseRating(CardFamiliarity? a, CardFamiliarity? b) {
  int rank(CardFamiliarity? v) => switch (v) {
        CardFamiliarity.fuzzy => 0,
        CardFamiliarity.unknown => 1,
        null => 2,
        CardFamiliarity.known => 3,
        CardFamiliarity.mastered => 4,
      };
  return rank(a) <= rank(b) ? a : b;
}

/// 是否算「练过」：未点开过的词不进薄弱词本。
bool hasPracticeSignal({
  required CardFamiliarity? rating,
  required int? speakScore,
  required int wrongCount,
}) {
  if (wrongCount > 0) return true;
  if (speakScore != null) return true;
  return rating == CardFamiliarity.fuzzy ||
      rating == CardFamiliarity.known ||
      rating == CardFamiliarity.mastered;
}

/// 达标出本：认识/掌握，且跟读未低于过关分（没有跟读记录也算出本）。
bool isGraduatedWeak({
  required CardFamiliarity? rating,
  required int? speakScore,
  int? passScore,
}) {
  final pass = passScore ?? SpeakPassScore.instance.value;
  final speakOk = speakScore == null || speakScore >= pass;
  return (rating == CardFamiliarity.known ||
          rating == CardFamiliarity.mastered) &&
      speakOk;
}

bool isCurrentlyWeak({
  required CardFamiliarity? rating,
  required int? speakScore,
  required int wrongCount,
  int? passScore,
}) {
  final pass = passScore ?? SpeakPassScore.instance.value;
  if (!hasPracticeSignal(
    rating: rating,
    speakScore: speakScore,
    wrongCount: wrongCount,
  )) {
    return false;
  }
  if (isGraduatedWeak(rating: rating, speakScore: speakScore, passScore: pass)) {
    return false;
  }
  final speakWeak = speakScore != null && speakScore < pass;
  final ratingWeak = rating == CardFamiliarity.fuzzy;
  final wrongWeak = wrongCount > 0;
  return ratingWeak || speakWeak || wrongWeak;
}

int _weakPriority(_WeakAgg item) {
  // 越大越优先：错得多 > 跟读分低 > 模糊。
  final wrongPart = item.wrongCount * 1000;
  final speakPart = item.speakScore == null ? 0 : (100 - item.speakScore!);
  final fuzzyPart = item.rating == CardFamiliarity.fuzzy ? 50 : 0;
  return wrongPart + speakPart + fuzzyPart;
}

/// 从多个词集汇总薄弱词，去重后按优先级截断。
List<DemoWord> collectWeakWords(
  Iterable<DemoWordSet> sets, {
  StudyProgressService? progress,
  int limit = kWeakWordsLimit,
}) {
  final p = progress ?? StudyProgressService.instance;
  final byEn = <String, _WeakAgg>{};

  for (final set in sets) {
    for (final word in set.words) {
      final rating = p.ratingOf(set.id, word.en);
      final speakScore = p.speakScore(set.id, word.en);
      final wrongCount = p.wrongCount(set.id, word.en);
      if (!isCurrentlyWeak(
        rating: rating,
        speakScore: speakScore,
        wrongCount: wrongCount,
      )) {
        continue;
      }
      final agg = byEn.putIfAbsent(word.en, () => _WeakAgg(word));
      agg.merge(
        nextRating: rating,
        nextSpeak: speakScore,
        nextWrong: wrongCount,
      );
    }
  }

  final items = byEn.values.toList()
    ..sort((a, b) {
      final cmp = _weakPriority(b).compareTo(_weakPriority(a));
      if (cmp != 0) return cmp;
      return a.word.en.toLowerCase().compareTo(b.word.en.toLowerCase());
    });

  final capped = limit > 0 ? items.take(limit) : items;
  return [for (final item in capped) item.word];
}

DemoWordSet buildWeakWordSet(
  Iterable<DemoWordSet> sourceSets, {
  StudyProgressService? progress,
  int limit = kWeakWordsLimit,
}) {
  final words = collectWeakWords(sourceSets, progress: progress, limit: limit);
  return DemoWordSet(
    id: 'weak_words',
    title: '薄弱词本',
    subtitle: words.isEmpty
        ? '练过后仍模糊、常错或跟读偏低的词会汇总到这里'
        : words.length >= limit
            ? '优先复习前 $limit 个薄弱词'
            : '自动汇总练过但仍薄弱的词',
    source: WordSetSource.demo,
    words: words,
  );
}
