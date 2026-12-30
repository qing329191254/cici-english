import 'dart:convert';

import '../config/api_config.dart';
import '../data/demo_word_sets.dart'
    show kDefaultSpeakPassScore, parseSpeakPassScore;
import 'api_http.dart';
import 'auth_service.dart';
import 'speak_pass_score.dart';

class StudyEventRecord {
  const StudyEventRecord({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.result,
    required this.kind,
    required this.createdAt,
  });

  final int id;
  final String title;
  final String subtitle;
  final String result;
  final String kind;
  final DateTime createdAt;
}

class StudyEventPage {
  const StudyEventPage({
    required this.items,
    required this.hasMore,
    required this.offset,
    required this.limit,
  });

  final List<StudyEventRecord> items;
  final bool hasMore;
  final int offset;
  final int limit;
}

class SpeakScoreEventData {
  const SpeakScoreEventData({
    required this.id,
    required this.word,
    required this.score,
    required this.createdAt,
    this.wordSetId,
    this.pronunciation,
    this.fluency,
    this.integrity,
  });

  final int id;
  final String word;
  final String? wordSetId;
  final int score;
  final int? pronunciation;
  final int? fluency;
  final int? integrity;
  final DateTime createdAt;
}

class SpeechReportData {
  const SpeechReportData({
    required this.overallAvg,
    required this.sampleCount,
    required this.lowScoreWords,
    required this.wrongWords,
    this.pronunciationAvg,
    this.fluencyAvg,
    this.integrityAvg,
    this.dimensionSampleCount = 0,
    this.periodDays = 7,
    this.speakPassScore = kDefaultSpeakPassScore,
    this.recentEvents = const [],
  });

  final int speakPassScore;

  final double overallAvg;
  final double? pronunciationAvg;
  final double? fluencyAvg;
  final double? integrityAvg;
  final int sampleCount;
  final int dimensionSampleCount;
  final int periodDays;
  final List<String> lowScoreWords;
  final List<String> wrongWords;
  final List<SpeakScoreEventData> recentEvents;

  /// 报告用的真实维分（无假推算）。缺维则省略。
  Map<String, int> toDimensionMetrics() {
    final out = <String, int>{};
    final pronunciation = pronunciationAvg ?? overallAvg;
    if (sampleCount > 0) {
      out['发音'] = pronunciation.round().clamp(0, 100);
    }
    if (fluencyAvg != null) {
      out['流利度'] = fluencyAvg!.round().clamp(0, 100);
    }
    if (integrityAvg != null) {
      out['完整度'] = integrityAvg!.round().clamp(0, 100);
    }
    return out;
  }
}

class StudyApiService {
  StudyApiService({AuthService? auth}) : _auth = auth ?? AuthService();
  final AuthService _auth;

  Future<StudyEventPage> listEvents({
    int offset = 0,
    int limit = 20,
    String query = '',
  }) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final keyword = query.trim();
    final uri = ApiConfig.uri('/study/events').replace(
      queryParameters: {
        'offset': '$offset',
        'limit': '$limit',
        if (keyword.isNotEmpty) 'q': keyword,
      },
    );
    final response = await apiGet(token, uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final raw = jsonDecode(response.body);
    if (raw is! Map<String, dynamic>) {
      return StudyEventPage(
        items: const [],
        hasMore: false,
        offset: offset,
        limit: limit,
      );
    }
    final list = raw['items'];
    final out = <StudyEventRecord>[];
    if (list is List) {
      for (final item in list) {
        if (item is! Map<String, dynamic>) continue;
        final id = item['id'] as num?;
        if (id == null) continue;
        final createdRaw = item['created_at'] as String?;
        DateTime createdAt = DateTime.now();
        if (createdRaw != null) {
          createdAt = DateTime.tryParse(createdRaw) ?? createdAt;
        }
        out.add(
          StudyEventRecord(
            id: id.toInt(),
            title: (item['title'] as String?)?.trim() ?? '',
            subtitle: (item['subtitle'] as String?)?.trim() ?? '',
            result: (item['result'] as String?)?.trim() ?? '',
            kind: (item['kind'] as String?)?.trim() ?? '',
            createdAt: createdAt,
          ),
        );
      }
    }
    return StudyEventPage(
      items: out,
      hasMore: raw['has_more'] == true,
      offset: (raw['offset'] as num?)?.toInt() ?? offset,
      limit: (raw['limit'] as num?)?.toInt() ?? limit,
    );
  }

  Future<void> recordEvent({
    required String title,
    String subtitle = '',
    String result = '',
    String kind = '',
  }) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final response = await apiPost(
      token,
      ApiConfig.uri('/study/events'),
      body: {
        'title': title.trim(),
        'subtitle': subtitle.trim(),
        'result': result.trim(),
        'kind': kind.trim(),
      },
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
  }

  Future<void> uploadSpeakScore({
    required String word,
    required int score,
    int? wordSetId,
    int wrongCount = 0,
    int? pronunciation,
    int? fluency,
    int? integrity,
  }) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) return;
    final response = await apiPost(
      token,
      ApiConfig.uri('/study/speak-scores'),
      body: {
        'word': word.trim(),
        'score': score.clamp(0, 100),
        'word_set_id': ?wordSetId,
        'wrong_count': wrongCount < 0 ? 0 : wrongCount,
        if (pronunciation != null) 'pronunciation': pronunciation.clamp(0, 100),
        if (fluency != null) 'fluency': fluency.clamp(0, 100),
        if (integrity != null) 'integrity': integrity.clamp(0, 100),
      },
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      // 跟读上报失败不打断练习
      return;
    }
  }

  Future<SpeechReportData> fetchSpeechReport({int days = 7}) async {
    final session = await _auth.restoreSession();
    final token = session?.token;
    if (token == null || token.isEmpty) {
      throw ApiHttpException('请先登录');
    }
    final period = days.clamp(1, 90);
    final uri = ApiConfig.uri('/study/speech-report').replace(
      queryParameters: {
        'days': '$period',
      },
    );
    final response = await apiGet(token, uri);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiHttpException(parseApiDetail(response));
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    SpeakPassScore.instance.update(data['speak_pass_score']);
    List<String> words(dynamic raw) {
      if (raw is! List) return const [];
      return [
        for (final w in raw)
          if (w is String && w.trim().isNotEmpty) w.trim(),
      ];
    }

    double? dim(String key) {
      final raw = data[key];
      if (raw is! num) return null;
      return raw.toDouble();
    }

    final overall = (data['overall_avg'] as num?)?.toDouble() ??
        (data['pronunciation_avg'] as num?)?.toDouble() ??
        0;
    final eventsRaw = data['recent_events'];
    final recentEvents = <SpeakScoreEventData>[];
    if (eventsRaw is List) {
      for (final item in eventsRaw) {
        if (item is! Map<String, dynamic>) continue;
        final id = (item['id'] as num?)?.toInt();
        if (id == null) continue;
        final createdRaw = item['created_at'] as String?;
        final createdAt = createdRaw != null
            ? (DateTime.tryParse(createdRaw) ?? DateTime.now())
            : DateTime.now();
        final setId = (item['word_set_id'] as num?)?.toInt();
        recentEvents.add(
          SpeakScoreEventData(
            id: id,
            word: (item['word'] as String?)?.trim() ?? '',
            wordSetId: setId?.toString(),
            score: (item['score'] as num?)?.round() ?? 0,
            pronunciation: (item['pronunciation'] as num?)?.round(),
            fluency: (item['fluency'] as num?)?.round(),
            integrity: (item['integrity'] as num?)?.round(),
            createdAt: createdAt,
          ),
        );
      }
    }
    return SpeechReportData(
      overallAvg: overall,
      pronunciationAvg: dim('pronunciation_avg'),
      fluencyAvg: dim('fluency_avg'),
      integrityAvg: dim('integrity_avg'),
      sampleCount: (data['sample_count'] as num?)?.toInt() ?? 0,
      dimensionSampleCount:
          (data['dimension_sample_count'] as num?)?.toInt() ?? 0,
      periodDays: (data['period_days'] as num?)?.toInt() ?? period,
      speakPassScore: parseSpeakPassScore(data['speak_pass_score']),
      lowScoreWords: words(data['low_score_words']),
      wrongWords: words(data['wrong_words']),
      recentEvents: recentEvents,
    );
  }
}