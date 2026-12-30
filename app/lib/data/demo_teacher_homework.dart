import 'demo_word_sets.dart';
import 'homework_modes.dart';

enum TeacherHomeworkStatus { active, done }

class HomeworkStudentProgress {
  const HomeworkStudentProgress({
    required this.userId,
    required this.displayName,
    required this.avatarId,
    this.avatarUrl,
    required this.completed,
    this.accuracy,
    this.speakScore,
    this.recordingCount = 0,
    this.pendingReviewCount = 0,
    this.allowedModes = const {},
    this.masteredCount = 0,
    this.masteryWordCount = 0,
    this.speakUnpassedCount = 0,
  });

  final String userId;
  final String displayName;
  final String avatarId;
  final String? avatarUrl;
  final bool completed;
  /// 0–1
  final double? accuracy;
  /// 0–100
  final double? speakScore;
  final int recordingCount;
  final int pendingReviewCount;
  final Set<HomeworkMode> allowedModes;
  final int masteredCount;
  final int masteryWordCount;
  final int speakUnpassedCount;

  HomeworkStudentProgress copyWith({
    bool? completed,
    double? accuracy,
    double? speakScore,
    int? recordingCount,
    int? pendingReviewCount,
    Set<HomeworkMode>? allowedModes,
    int? masteredCount,
    int? masteryWordCount,
    int? speakUnpassedCount,
  }) {
    return HomeworkStudentProgress(
      userId: userId,
      displayName: displayName,
      avatarId: avatarId,
      avatarUrl: avatarUrl,
      completed: completed ?? this.completed,
      accuracy: accuracy ?? this.accuracy,
      speakScore: speakScore ?? this.speakScore,
      recordingCount: recordingCount ?? this.recordingCount,
      pendingReviewCount: pendingReviewCount ?? this.pendingReviewCount,
      allowedModes: allowedModes ?? this.allowedModes,
      masteredCount: masteredCount ?? this.masteredCount,
      masteryWordCount: masteryWordCount ?? this.masteryWordCount,
      speakUnpassedCount: speakUnpassedCount ?? this.speakUnpassedCount,
    );
  }
}

class TeacherHomeworkBatch {
  const TeacherHomeworkBatch({
    required this.id,
    required this.title,
    required this.wordSetId,
    required this.wordSetTitle,
    required this.wordCount,
    required this.sentAt,
    this.students = const [],
    this.subtitle = '',
    this.className,
    this.recipientCountOverride,
    this.completedCountOverride,
    this.pendingReviewCountOverride,
    this.avgSpeakScoreOverride,
    this.avgAccuracyOverride,
    this.modesSummary = const {},
    this.speakPassScore = kDefaultSpeakPassScore,
  });

  final String id;
  final String title;
  final String wordSetId;
  final String wordSetTitle;
  final int wordCount;
  final DateTime sentAt;
  final List<HomeworkStudentProgress> students;
  final String subtitle;
  /// 布置目标班级；空表示不限班级（后端 class_name 为 null）
  final String? className;
  final int? recipientCountOverride;
  final int? completedCountOverride;
  final int? pendingReviewCountOverride;
  /// 列表摘要接口直接给出的跟读均分（0–100）
  final double? avgSpeakScoreOverride;
  /// 列表摘要接口直接给出的平均正确率（0–1）
  final double? avgAccuracyOverride;
  /// 列表摘要：收件人开放模式的并集
  final Set<HomeworkMode> modesSummary;
  final int speakPassScore;

  int? get serverHomeworkId {
    final m = RegExp(r'^hw_(\d+)$').firstMatch(id);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  String get audienceSummary {
    final n = recipientCount;
    if (n > 0) return '$n 名学生';
    final cls = className?.trim();
    if (cls != null && cls.isNotEmpty) return '班级：$cls';
    return '0 名学生';
  }

  int get recipientCount => recipientCountOverride ?? students.length;

  int get completedCount =>
      completedCountOverride ?? students.where((s) => s.completed).length;

  double get completionRate =>
      recipientCount == 0 ? 0 : completedCount / recipientCount;

  double? get avgAccuracy {
    if (avgAccuracyOverride != null) return avgAccuracyOverride;
    final values = students
        .map((s) => s.accuracy)
        .whereType<double>()
        .toList();
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }

  double? get avgSpeakScore {
    if (avgSpeakScoreOverride != null) return avgSpeakScoreOverride;
    final values = students
        .map((s) => s.speakScore)
        .whereType<double>()
        .toList();
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }

  int get pendingReviewCount =>
      pendingReviewCountOverride ??
      students.fold(0, (sum, s) => sum + s.pendingReviewCount);

  TeacherHomeworkStatus get status {
    if (recipientCount == 0) return TeacherHomeworkStatus.active;
    return completedCount >= recipientCount
        ? TeacherHomeworkStatus.done
        : TeacherHomeworkStatus.active;
  }

  String get sentAtLabel {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(sentAt.year, sentAt.month, sentAt.day);
    final hh = sentAt.hour.toString().padLeft(2, '0');
    final mm = sentAt.minute.toString().padLeft(2, '0');
    if (day == today) return '今天 $hh:$mm';
    if (day == today.subtract(const Duration(days: 1))) {
      return '昨天 $hh:$mm';
    }
    return '${sentAt.month}/${sentAt.day} $hh:$mm';
  }

  TeacherHomeworkBatch copyWith({
    List<HomeworkStudentProgress>? students,
    int? recipientCountOverride,
    int? completedCountOverride,
    int? pendingReviewCountOverride,
    int? wordCount,
    Set<HomeworkMode>? modesSummary,
  }) {
    return TeacherHomeworkBatch(
      id: id,
      title: title,
      wordSetId: wordSetId,
      wordSetTitle: wordSetTitle,
      wordCount: wordCount ?? this.wordCount,
      sentAt: sentAt,
      students: students ?? this.students,
      subtitle: subtitle,
      className: className,
      recipientCountOverride:
          recipientCountOverride ?? this.recipientCountOverride,
      completedCountOverride:
          completedCountOverride ?? this.completedCountOverride,
      pendingReviewCountOverride:
          pendingReviewCountOverride ?? this.pendingReviewCountOverride,
      avgAccuracyOverride: students == null ? avgAccuracyOverride : null,
      modesSummary: modesSummary ?? this.modesSummary,
      speakPassScore: speakPassScore,
    );
  }
}

class TeacherHomeworkCounts {
  const TeacherHomeworkCounts({
    this.active = 0,
    this.doneRecent = 0,
    this.doneOlder = 0,
    this.pendingReview = 0,
  });

  final int active;
  final int doneRecent;
  final int doneOlder;
  final int pendingReview;
}

class TeacherHomeworkListPage {
  const TeacherHomeworkListPage({
    required this.items,
    required this.total,
    required this.hasMore,
    required this.counts,
  });

  final List<TeacherHomeworkBatch> items;
  final int total;
  final bool hasMore;
  final TeacherHomeworkCounts counts;
}

/// 已完成作业分页（近 N 天 + 更早）
class TeacherHomeworkDonePage {
  const TeacherHomeworkDonePage({
    required this.items,
    required this.recentTotal,
    required this.olderTotal,
    required this.recentShown,
    required this.olderShown,
    required this.recentDays,
    required this.hasMoreRecent,
    required this.hasMoreOlder,
  });

  final List<TeacherHomeworkBatch> items;
  final int recentTotal;
  final int olderTotal;
  final int recentShown;
  final int olderShown;
  final int recentDays;
  final bool hasMoreRecent;
  final bool hasMoreOlder;

  int get total => recentTotal + olderTotal;
  bool get hasOlder => olderTotal > 0;
  bool get hasMore => hasMoreRecent || hasMoreOlder;
  int get remainingOlder => (olderTotal - olderShown).clamp(0, olderTotal);
}
