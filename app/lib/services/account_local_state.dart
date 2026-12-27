import '../data/demo_word_sets.dart';
import '../models/user_session.dart';
import '../utils/signed_url_cache.dart';
import 'account_scope.dart';
import 'favorite_words_service.dart';
import 'points_mall_service.dart';
import 'study_catalog_service.dart';
import 'study_progress_service.dart';
import 'teacher_groups_api_service.dart';
import 'teacher_homework_service.dart';
import 'teacher_review_service.dart';
import 'user_directory_service.dart';

/// 登录或恢复会话后调用：之后的本机数据都记在这个账号名下。
void enterAccountLocalState(UserSession session) {
  AccountScope.enter(session.username);
}

/// 退出、被踢、会话失效时调用：清掉内存里上一个账号的数据。
void leaveAccountLocalState() {
  PointsMallService.instance.resetLocalState();
  FavoriteWordsService.instance.resetLocalState();
  StudyCatalogService.instance.resetLocalState();
  TeacherHomeworkService.instance.resetLocalState();
  TeacherReviewService.instance.resetLocalState();
  UserDirectoryService.instance.resetLocalState();
  TeacherGroupsApiService.instance.resetLocalState();
  StudyProgressService.instance.resetLocalState();
  resetWordSetMemory();
  SignedUrlCache.clear();
  AccountScope.leave();
}
