import 'package:cici_english_app/config/api_config.dart';
import 'package:cici_english_app/services/teacher_review_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support.dart';

void main() {
  ensureUiTestBinding();

  testWidgets('老师点评时学生重录，提交被拦下并换成新录音', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final account = await apiCreateStudent(nickname: 'UI重录$stamp');
    addTearDown(() async {
      final again = await apiLogin('admin', password: 'test-only-pass');
      await http.delete(
        ApiConfig.uri('/admin/users/${account['id']}'),
        headers: {'Authorization': 'Bearer ${again['access_token']}'},
      );
    });
    final nickname = account['nickname'] as String;
    final admin = await apiLogin('admin', password: 'test-only-pass');
    final adminToken = admin['access_token'] as String;
    final teacher = await apiLogin(teacherUser);
    final title = 'UI重录-$stamp';
    final created = await apiPost(
      '/teacher/homework',
      teacher['access_token'] as String,
      {
        'title': title,
        'words': [
          {'en': 'cat', 'zh': '猫'},
        ],
        'recipients': [
          {
            'student_id': account['id'],
            'modes': ['speak'],
          },
        ],
      },
      expectStatus: 201,
    );
    final hwId = created['id'] as int;
    addTearDown(() => apiDeleteHomework(adminToken, hwId));

    final student = await apiLogin(account['username'] as String);
    final studentToken = student['access_token'] as String;
    Future<int> record(int score) async => (await apiUploadSpeak(
          token: studentToken,
          homeworkId: hwId,
          word: 'cat',
          wordZh: '猫',
          aiScore: score,
        ))['id'] as int;
    Future<int> points() async =>
        (await apiGet('/auth/me', studentToken))['points'] as int;

    final reviewId = await record(72);
    final reviewPath = '/teacher/reviews/$reviewId';
    final start = await points();

    await loginAsTeacher(tester);
    await openTab(tester, '点评');
    await pumpUntil(tester, find.text('按作业批次点评'));
    if (!hasFinder(find.text(title))) {
      await tapVisible(tester, find.textContaining(RegExp('查看(更多|全部)待办')));
    }
    await tapVisible(tester, find.text(title));
    await tapVisible(tester, find.text(nickname));
    await tapVisible(tester, find.textContaining('cat · 猫'));
    await pumpUntil(tester, find.text('听录音点评'));
    await scrollTo(tester, find.text('72'));
    await tester.enterText(find.byType(TextField).last, '给旧录音的点评');
    await tester.pump();

    expect(await record(93), reviewId);
    // 回到前台时列表会在后台刷新，提交仍按老师看到的那次录音。
    await TeacherReviewService.instance.refresh();
    await pumpCycle(tester);
    expect(TeacherReviewService.instance.byId('$reviewId')!.aiScore, 93);
    await scrollTo(tester, find.text('72'));
    expect(find.text('93'), findsNothing);

    await tapVisible(tester, find.text('提交点评'));
    await pumpUntil(tester, find.text('学生已重新录音，已换成新录音，请重新点评'));
    expect(find.text('听录音点评'), findsOneWidget);
    expect(find.text('提交点评'), findsOneWidget);
    expect(find.text('给旧录音的点评'), findsNothing);
    await scrollTo(tester, find.text('93'));
    final review = await apiGet(reviewPath, adminToken);
    expect(review['status'], 'pending');
    expect(review['comment'] ?? '', '');
    expect(await points(), start);

    await tester.enterText(find.byType(TextField).last, '给新录音的点评');
    await tester.pump();
    await tapVisible(tester, find.text('提交点评'));
    await pumpUntil(tester, find.textContaining('已提交对 $nickname 的点评'));
    final done = await apiGet(reviewPath, adminToken);
    expect(done['status'], 'done');
    expect(done['comment'], '给新录音的点评');
    expect(await points(), start + 5);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
