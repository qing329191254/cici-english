enum TeacherReviewStatus { pending, done }

/// 作业发送批次汇总（点评 Tab 一级入口）
class TeacherReviewBatch {
  const TeacherReviewBatch({
    required this.id,
    required this.title,
    required this.pendingCount,
    required this.doneCount,
    required this.latestSubmittedAt,
    required this.studentPreview,
    this.pendingFromCompleted = 0,
    this.pendingFromIncomplete = 0,
  });

  final String id;
  final String title;
  final int pendingCount;
  final int doneCount;
  final DateTime latestSubmittedAt;
  final List<({String name, String avatarId, String? avatarUrl})> studentPreview;
  /// 作业已完成学生的待评条数
  final int pendingFromCompleted;
  /// 作业未完成学生的零散待评条数
  final int pendingFromIncomplete;

  int get totalCount => pendingCount + doneCount;
  bool get hasPending => pendingCount > 0;
  double get progress => totalCount == 0 ? 0 : doneCount / totalCount;
}

/// 历史批次分页结果（默认近 N 天 + 按需加载更早）
class TeacherReviewHistoryPage {
  const TeacherReviewHistoryPage({
    required this.items,
    required this.recentTotal,
    required this.olderTotal,
    required this.recentShown,
    required this.olderShown,
    required this.recentDays,
  });

  final List<TeacherReviewBatch> items;
  final int recentTotal;
  final int olderTotal;
  final int recentShown;
  final int olderShown;
  final int recentDays;

  int get total => recentTotal + olderTotal;
  bool get hasMoreRecent => recentShown < recentTotal;
  bool get hasOlder => olderTotal > 0;
  bool get hasMoreOlder => olderShown < olderTotal;
  bool get hasMore => hasMoreRecent || hasMoreOlder;
  int get remainingOlder => (olderTotal - olderShown).clamp(0, olderTotal);
}

/// 同一批次下按学生聚合的点评入口
class TeacherReviewStudentGroup {
  const TeacherReviewStudentGroup({
    required this.batchId,
    required this.batchTitle,
    required this.studentId,
    required this.studentName,
    required this.studentAvatarId,
    required this.homeworkCompleted,
    required this.spokenCount,
    required this.homeworkWordCount,
    required this.items,
    this.studentAvatarUrl,
  });

  final String batchId;
  final String batchTitle;
  final String studentId;
  final String studentName;
  final String studentAvatarId;
  final String? studentAvatarUrl;
  final bool homeworkCompleted;
  final int spokenCount;
  final int homeworkWordCount;
  final List<TeacherReviewItem> items;

  int get pendingCount => items.where((e) => e.isPending).length;
  int get doneCount => items.length - pendingCount;
  bool get hasPending => pendingCount > 0;

  String get progressLabel =>
      '已跟读 $spokenCount/$homeworkWordCount';

  String get homeworkLabel => homeworkCompleted ? '作业已完成' : '作业未完成';
}

/// 学生提交的跟读录音待老师点评（按作业发送批次归档）
class TeacherReviewItem {
  const TeacherReviewItem({
    required this.id,
    required this.batchId,
    required this.batchTitle,
    required this.studentId,
    required this.studentName,
    required this.studentAvatarId,
    required this.word,
    required this.wordZh,
    required this.aiScore,
    required this.submittedAt,
    required this.status,
    required this.homeworkWordCount,
    required this.spokenCount,
    required this.homeworkCompleted,
    this.speakPassScore = 60,
    this.speakPassed = false,
    this.audioUrl,
    this.recordingVersion,
    this.studentAvatarUrl,
    this.comment,
    this.pointsDelta,
    this.reviewedAt,
  });

  final String id;
  final String batchId;
  final String batchTitle;
  final String studentId;
  final String studentName;
  final String studentAvatarId;
  final String word;
  final String wordZh;
  final int aiScore;
  final int speakPassScore;
  /// 这次跟读是否达到过关分。
  final bool speakPassed;
  final DateTime submittedAt;
  final TeacherReviewStatus status;
  /// 该份作业总词数
  final int homeworkWordCount;
  /// 该生目前已跟读条数（可小于总词数）
  final int spokenCount;
  /// 该生这份作业是否已全部完成
  final bool homeworkCompleted;
  /// 跟读录音签名 URL（限时）
  final String? audioUrl;
  /// 这次录音的版本，学生重录后会变。
  final String? recordingVersion;
  final String? studentAvatarUrl;
  final String? comment;
  final int? pointsDelta;
  final DateTime? reviewedAt;

  bool get isPending => status == TeacherReviewStatus.pending;

  String get progressLabel =>
      '已跟读 $spokenCount/$homeworkWordCount';

  String get homeworkLabel => homeworkCompleted ? '作业已完成' : '作业未完成';

  TeacherReviewItem copyWith({
    TeacherReviewStatus? status,
    String? comment,
    int? pointsDelta,
    DateTime? reviewedAt,
    String? audioUrl,
  }) {
    return TeacherReviewItem(
      id: id,
      batchId: batchId,
      batchTitle: batchTitle,
      studentId: studentId,
      studentName: studentName,
      studentAvatarId: studentAvatarId,
      word: word,
      wordZh: wordZh,
      aiScore: aiScore,
      speakPassScore: speakPassScore,
      speakPassed: speakPassed,
      submittedAt: submittedAt,
      status: status ?? this.status,
      homeworkWordCount: homeworkWordCount,
      spokenCount: spokenCount,
      homeworkCompleted: homeworkCompleted,
      audioUrl: audioUrl ?? this.audioUrl,
      recordingVersion: recordingVersion,
      studentAvatarUrl: studentAvatarUrl,
      comment: comment ?? this.comment,
      pointsDelta: pointsDelta ?? this.pointsDelta,
      reviewedAt: reviewedAt ?? this.reviewedAt,
    );
  }
}
